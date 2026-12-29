#!/usr/bin/env node
// Node owns local I/O. All timeline and PNG decisions are made by MoonBit.
import { openSync, closeSync, readSync, lstatSync, fstatSync, constants,
  opendirSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

const usage = [
  "ReelCheck 0.3 | offline preflight",
  "  moon build --target js",
  "  node reelcheck.mjs demo",
  "  node reelcheck.mjs plan handoff.json",
  "  node reelcheck.mjs frames DIR FIRST LAST WIDTH HEIGHT DEPTH COLOR [INTERLACE]",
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

function runPlan(api, filename) {
  let text
  try {
    const bytes = readPrefix(filename, maxPlan + 1)
    if (bytes.length > maxPlan) return invalid('manifest_too_large')
    text = new TextDecoder('utf-8', { fatal: true }).decode(bytes)
  } catch {
    return invalid('unreadable_manifest')
  }
  return JSON.parse(api.report_plan(text))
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

function runFrames(api, args) {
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
  const frames = []
  const failures = []
  for (const file of files) {
    const match = /^(?:.+[._])?(-?\d{1,10})\.png$/i.exec(file)
    const id = match ? number(match[1]) : null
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
    scope: 'numbered_files_and_ihdr_only', expected, png_entries: files.length,
    inspected: frames.length, coverage: coverageReport.timeline.shots[0].coverage,
    failures
  }
}

async function main(argv) {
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
  if (mode === 'frames') return runFrames(api, args)
  return invalid('usage')
}

try {
  const report = await main(process.argv.slice(2))
  if (report) {
    process.exitCode = report.status
    console.log(JSON.stringify(report, null, 2))
  }
} catch {
  console.log(JSON.stringify(invalid('unexpected_error')))
  process.exitCode = 2
}
