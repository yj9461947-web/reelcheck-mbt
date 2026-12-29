#!/usr/bin/env node
// Node owns local I/O. All timeline and PNG decisions are made by MoonBit.
import { html } from './sheet.mjs'
import { openSync, closeSync, readSync, lstatSync, fstatSync, constants,
  opendirSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

const usage = [
  "ReelCheck 0.6 | offline preflight",
  "  moon build --target js",
  "  node reelcheck.mjs demo",
  "  node reelcheck.mjs plan handoff.json",
  "  node reelcheck.mjs frames DIR FIRST LAST WIDTH HEIGHT DEPTH COLOR [INTERLACE]",
  "  node reelcheck.mjs batch ROOT roster.json WIDTH HEIGHT DEPTH COLOR [INTERLACE]",
  "  node reelcheck.mjs --html demo > handoff.html",
  "  node reelcheck.mjs --html --prefix P frames DIR 1 24 640 360 16 2",
  "Use --prefix TEXT on frames or batch for exactly TEXT + signed digits + .png.",
  "Prefix demo, plan, frames or batch with --html for an offline report.",
  "Use a dedicated folder. Examples: 1.png, take_0001.png, shot.-0001.png.",
  "COLOR: 0 gray, 2 RGB, 3 indexed, 4 gray + alpha, 6 RGBA. INTERLACE defaults to 0.",
  "Only the first 33 bytes of each PNG are checked. No pixel decoding.",
  "Exit: 0 clean, 1 defects, 2 invalid request or unreadable input."
].join('\n')
const invalid = error => ({ status: 2, error })
const maxPlan = 4 * 1024 * 1024
const maxDirectoryEntries = 20000

// Bounded read from one regular file. Do not follow a final symbolic link.
// Pick trusted, idle directories. This is not a sandbox against concurrent writers.
function readPrefix(file, limit) {
  const info = lstatSync(file)
  if (!info.isFile()) throw new Error('not_regular')
  const fd = openSync(file, constants.O_RDONLY | (constants.O_NOFOLLOW ?? 0) |
    (constants.O_NONBLOCK ?? 0))
  try {
    const stat = fstatSync(fd)
    if (!stat.isFile() || info.ino !== stat.ino || info.dev !== stat.dev)
      throw new Error('file_changed')
    const data = Buffer.alloc(Math.min(stat.size, limit))
    let pos = 0
    while (pos < data.length) {
      const n = readSync(fd, data, pos, data.length - pos, pos)
      if (!n) break
      pos += n
    }
    return data.subarray(0, pos)
  } finally {
    closeSync(fd)
  }
}

function number(text) {
  if (!/^-?\d{1,10}$/.test(text)) return null
  const n = Number(text)
  return n >= -2147483648 && n <= 2147483647 ? n : null
}

function loadPlan(filename) {
  let text
  try {
    const bytes = readPrefix(filename, maxPlan + 1)
    if (bytes.length > maxPlan) return invalid('manifest_too_large')
    text = new TextDecoder('utf-8', { fatal: true }).decode(bytes)
  } catch {
    return invalid('unreadable_manifest')
  }
  return text
}

function runPlan(api, filename) {
  const text = loadPlan(filename)
  return typeof text === 'string' ? JSON.parse(api.report_plan(text)) : text
}

function listPng(root) {
  if (!lstatSync(root).isDirectory()) return invalid('not_directory')
  const entries = []
  const dir = opendirSync(root)
  try {
    let item
    let count = 0
    while ((item = dir.readSync())) {
      if (++count > maxDirectoryEntries) return invalid('too_many_entries')
      if (/\.png$/i.test(item.name)) entries.push(item.name)
    }
  } finally {
    dir.closeSync()
  }
  return entries.sort()
}

// An explicit prefix changes the accepted grammar, never the set of listed PNGs.
// Prefixes are literal and case-sensitive. The extension stays case-insensitive.
function frameNumber(name, prefix) {
  let token
  if (prefix == null) {
    token = /^(?:.+[._])?(-?\d{1,10})\.png$/i.exec(name)?.[1]
  } else if (name.startsWith(prefix)) {
    token = /^(-?\d{1,10})\.png$/i.exec(name.slice(prefix.length))?.[1]
  }
  return token == null ? null : number(token)
}

function runFrames(api, args, prefix, received = null, allowance = Infinity) {
  if (args.length !== 7 && args.length !== 8) return invalid('usage')
  const [dir, ...spec] = args
  const ns = spec.map(number)
  if (ns.includes(null)) return invalid('bad_integer')
  const [first, last, width, height, depth, color, interlace = 0] = ns
  if (first > last) return invalid('reversed_range')
  const expected = { width, height, depth, color, interlaced: interlace === 1 }
  const probe = bytes => JSON.parse(api.report_prefix(bytes, width, height, depth, color, interlace))
  const contract = probe(new Uint8Array(0))
  if (contract.status === 2) return contract
  let files
  try {
    files = listPng(dir)
  } catch {
    return invalid('unreadable_directory')
  }
  if (!Array.isArray(files)) return files
  if (files.length > allowance) return invalid('batch_too_large')
  const frames = received ?? []
  const failures = []
  for (const file of files) {
    const id = frameNumber(file, prefix)
    if (id === null) {
      failures.push({ file, error: 'unrecognized_frame_name' })
      continue
    }
    let bytes
    try {
      bytes = readPrefix(join(dir, file), 33)
    } catch {
      failures.push({ file, error: 'unreadable_or_nonregular_png' })
      continue
    }
    // Coverage counts readable numbered inputs. A present file can have a bad header.
    frames.push(id)
    const result = probe(bytes)
    if (result.status !== 0) failures.push({ file, frame: id, ...result })
  }
  const plan = { first, last, shots: [
    { id: 'sequence', local_first: first, local_last: last, edit_in: first, frames }
  ] }
  const coverageReport = JSON.parse(api.report_plan(JSON.stringify(plan)))
  if (coverageReport.status === 2) return coverageReport
  return {
    status: failures.length || coverageReport.status !== 0 ? 1 : 0,
    scope: 'numbered_files_and_ihdr_only', expected, prefix, png_entries: files.length,
    inspected: frames.length, coverage: coverageReport.timeline.shots[0].coverage,
    failures
  }
}


// A batch roster specifies local numbering and edit positions, never filesystem
// paths. Only exact, enumerated, immediate children of the supplied root qualify.
function folderNames(root) {
  if (!lstatSync(root).isDirectory()) return invalid('not_directory')
  const dir = opendirSync(root)
  const names = new Set()
  try {
    let entry, total = 0
    while ((entry = dir.readSync())) {
      if (++total > maxDirectoryEntries) return invalid('too_many_entries')
      if (entry.isDirectory() && !entry.isSymbolicLink()) names.add(entry.name)
    }
  } finally {
    dir.closeSync()
  }
  return names
}

function batch(api, args, prefix) {
  if (args.length !== 6 && args.length !== 7) return invalid('usage')
  const [root, manifest, ...spec] = args
  const source = loadPlan(manifest)
  if (typeof source !== 'string') return source
  // MoonBit rejects duplicate keys, malformed field sets, reserved ranges and
  // broken timelines before JavaScript resolves any name to a directory.
  const base = JSON.parse(api.report_plan(source))
  if (base.status === 2) return base
  const plan = JSON.parse(source)
  if (!plan.shots.length || Object.hasOwn(plan, 'worklist'))
    return invalid('roster_requires_shots_without_worklist')
  const seen = new Set()
  for (const {id, frames} of plan.shots) {
    if (frames.length) return invalid('roster_contains_frame_numbers')
    if (!/^[a-zA-Z0-9][a-zA-Z0-9_-]{0,47}$/.test(id) ||
        /^(con|prn|aux|nul|com[0-9]|lpt[0-9])$/i.test(id)) return invalid('unsafe_shot_name')
    if (seen.has(id.toLowerCase())) return invalid('ambiguous_shot_name')
    seen.add(id.toLowerCase())
  }
  let dirs
  try {
    dirs = folderNames(root)
  } catch {
    return invalid('unreadable_directory')
  }
  if (!(dirs instanceof Set)) return dirs
  for (const item of plan.shots) {
    if (!dirs.has(item.id)) return {...invalid('missing_or_linked_shot'), id:item.id}
  }
  let status = 0, count = 0, total = 0, expected
  const manifestOrder = new Map()
  for (const row of plan.shots) {
    const {id,local_first,local_last} = row
    const result = runFrames(api, [join(root,id), String(local_first),
      String(local_last), ...spec], prefix, row.frames, 60000 - count)
    if (result.status === 2) return {...result,id}
    count += result.png_entries
    total += result.inspected
    status = Math.max(status, result.status)
    expected = result.expected
    manifestOrder.set(id, {id,png_entries:result.png_entries,
      inspected:result.inspected,failures:result.failures})
  }
  const audited = JSON.parse(api.report_plan(JSON.stringify(plan)))
  if (audited.status === 2) return audited
  return {
    status:Math.max(status,audited.status),
    scope:'shot_folders_and_edit_and_ihdr_only',
    expected, prefix, png_entries:count, inspected:total, timeline:audited.timeline,
    folders:audited.timeline.shots.map(s=>manifestOrder.get(s.id))
  }
}

async function main(argv) {
  let prefix
  if (argv[0] === '--prefix') {
    prefix = argv[1]
    if (!prefix || !/^[A-Za-z][A-Za-z0-9_-]{0,31}$/.test(prefix))
      return invalid('invalid_prefix')
    argv = argv.slice(2)
    if (!['frames', 'batch'].includes(argv[0])) return invalid('prefix_requires_folder_mode')
  }
  const [mode, ...args] = argv
  if (mode === '--help' || mode === '-h') {
    console.log(usage)
    return
  }
  let api
  try {
    api = await import('./_build/js/debug/build/bridge/bridge.js')
  } catch {
    return { ...invalid('build_required'), command: 'moon build --target js' }
  }
  if (mode === 'demo' && !args.length) {
    const path = fileURLToPath(new URL('./handoff.json', import.meta.url))
    return runPlan(api, path)
  }
  if (mode === 'plan' && args.length === 1) return runPlan(api, args[0])
  if (mode === 'batch') return batch(api, args, prefix)
  if (mode === 'frames') return runFrames(api, args, prefix)
  return invalid('usage')
}

const args = process.argv.slice(2)
const asHtml = args[0] === '--html'
if (asHtml) args.shift()
function send(report) {
  process.exitCode = report.status
  console.log(asHtml ? html(report) : JSON.stringify(report, null, 2))
}
try {
  const report = await main(args)
  if (report) send(report)
} catch {
  send(invalid('unexpected_error'))
}
