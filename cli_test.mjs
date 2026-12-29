import test from 'node:test'
import assert from 'node:assert/strict'
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync,
  statSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { spawnSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import { crc32, deflateSync } from 'node:zlib'
import { report_plan } from './_build/js/debug/build/bridge/bridge.js'

const cli = fileURLToPath(new URL('./reelcheck.mjs', import.meta.url))
function run(status, ...args) {
  const call = spawnSync(process.execPath, [cli, ...args], {
    encoding: 'utf8', timeout: 10000, cwd: tmpdir()
  })
  assert.equal(call.error, undefined)
  assert.equal(call.stderr, '')
  assert.equal(call.status, status, call.stdout)
  const data = JSON.parse(call.stdout)
  assert.equal(data.status, status)
  return data
}
function sandbox(t) {
  const dir = mkdtempSync(join(tmpdir(), 'reelcheck-'))
  t.after(() => rmSync(dir, { recursive: true, force: true }))
  return dir
}

// Synthetic 2 x 1 RGB, built independently with Node's zlib. No external assets.
function chunk(name, body) {
  const buf = Buffer.alloc(body.length + 12)
  buf.writeUInt32BE(body.length, 0)
  buf.write(name, 4, 'ascii')
  body.copy(buf, 8)
  buf.writeUInt32BE(crc32(buf.subarray(4, -4)), buf.length - 4)
  return buf
}
function sample(depth = 16) {
  const header = Buffer.alloc(13)
  header.writeUInt32BE(2, 0)
  header.writeUInt32BE(1, 4)
  header[8] = depth
  header[9] = 2
  const pixels = Buffer.alloc(1 + 6 * depth / 8)
  pixels[1] = 222
  return Buffer.concat([Buffer.from('89504e470d0a1a0a', 'hex'), chunk('IHDR', header),
    chunk('IDAT', deflateSync(pixels)), chunk('IEND', Buffer.alloc(0))])
}
const frameArgs = (dir, lo = 1, hi = 3) =>
  ['frames', dir, String(lo), String(hi), '2', '1', '16', '2']
const snapshot = dir => readdirSync(dir).sort().map(n => [
  n, statSync(join(dir, n)).mtimeMs, readFileSync(join(dir, n)).toString('hex')
])

test('packaged example works independently of the working directory', () => {
  const r = run(1, 'demo')
  assert.deepEqual(r.timeline.gaps, [{ first: 105, last: 105 }])
  assert.deepEqual(r.timeline.overlaps, [{ a: 'A', b: 'B', edit: { first: 102, last: 102 } }])
  assert.equal(r.timeline.repairs.length, 0)
})

test('one edit fixes the cut, one missing frame yields one repair', t => {
  const file = join(sandbox(t), '清单.json')
  const p = JSON.parse(readFileSync(new URL('./handoff.json', import.meta.url), 'utf8'))
  p.shots[1].edit_in++
  writeFileSync(file, '\ufeff' + JSON.stringify(p))
  const ok = run(0, 'plan', file)
  assert.equal(ok.timeline.shots[1].coverage.present, '3')
  p.shots[1].frames = [1,3]
  writeFileSync(file, JSON.stringify(p))
  const bad = run(1, 'plan', file)
  assert.deepEqual(bad.timeline.repairs, [
    { id: 'B', source: { first: 2, last: 2 }, edit: { first: 104, last: 104 } }
  ])
  assert.deepEqual(bad.timeline.gaps, [])
})

test('one pass reports duplicate, missing, stray, short and 8-bit inputs without editing', t => {
  const dir = sandbox(t)
  const add = (name, data) => writeFileSync(join(dir, name), data)
  add('雪_0001.png', sample())
  add('take.001.PNG', sample(8))
  add('take.003.png', sample().subarray(0, 24))
  add('take.010.png', Buffer.alloc(0))
  add('notes.txt', 'ignored')
  const original = snapshot(dir)
  const report = run(1, ...frameArgs(dir))
  assert.deepEqual(report.coverage.repeated, [{ frame: 1, count: 2 }])
  assert.deepEqual(report.coverage.missing, [{ first: 2, last: 2 }])
  assert.deepEqual(report.coverage.outside, [10])
  assert.deepEqual(report.failures.map(x => x.error ?? x.different.join(',')),
    ['depth', 'truncated_ihdr', 'truncated_signature'])
  assert.equal(report.inspected, 4)
  assert.deepEqual(run(1, ...frameArgs(dir)), report)
  assert.deepEqual(snapshot(dir), original)
  assert.ok(!JSON.stringify(report).includes(dir))
  // Only the test corrects the files. The tool never writes to the input.
  for (const name of ['take.001.PNG', 'take.010.png']) rmSync(join(dir, name))
  add('take.002.png', sample())
  add('take.003.png', sample())
  const fixed = run(0, ...frameArgs(dir))
  assert.deepEqual(fixed.failures, [])
  assert.equal(fixed.coverage.present, '3')
})

test('negative frame IDs, malformed names and nested entries are unambiguous', t => {
  const dir = sandbox(t)
  for (const f of ['cut_-02.png', '-1.png', '0.png']) writeFileSync(join(dir, f), sample())
  assert.equal(run(0, ...frameArgs(dir, -2, 0)).inspected, 3)
  mkdirSync(join(dir, '1.png'))
  writeFileSync(join(dir, '1.png', '1.png'), sample())
  writeFileSync(join(dir, 'decor.png'), sample())
  const errors = run(1, ...frameArgs(dir, -2, 1))
  assert.equal(errors.failures.length, 2)
  assert.deepEqual(errors.coverage.missing, [{ first: 1, last: 1 }])
  assert.equal(errors.inspected, 3)
})

test('invalid manifest, sizes, depth and directory fail distinctly', t => {
  const dir = sandbox(t)
  const file = join(dir, 'bad.json')
  for (const raw of ['{"first":1,"first":0,"last":5,"shots":[]}', Buffer.from([0xff]),
    Buffer.alloc(4 * 1024 * 1024 + 1)]) {
    writeFileSync(file, raw)
    run(2, 'plan', file)
  }
  run(2, ...frameArgs(file))
  run(2, ...frameArgs(dir, 2, 1))
  run(2, ...frameArgs(dir, -2147483649, 0))
  run(2, ...frameArgs(dir), '2')
  run(2, 'frames', dir, '1', '2', '2', '1', '16', '3')
  run(2, 'frames', dir)
  run(2, 'unknown')
})

test('headers are not confused with full PNG decoding', t => {
  const dir = sandbox(t)
  writeFileSync(join(dir, '1.png'), sample().subarray(0, 33))
  const r = run(0, ...frameArgs(dir, 1, 1))
  assert.equal(r.scope, 'numbered_files_and_ihdr_only')
  const wrong = run(1, 'frames', dir, '1', '1', '4', '2', '8', '6', '1')
  assert.deepEqual(wrong.failures[0].different, ['width', 'height', 'depth', 'color', 'interlaced'])
})

test('bounded adapter rejects pathological reports before generating every pair', () => {
  const base = { id: 'a', local_first: 1, local_last: 1, edit_in: 1, frames: [1] }
  const check = shots => JSON.parse(report_plan(JSON.stringify({ first: 1, last: 1, shots })))
  assert.equal(check(Array.from({ length: 257 }, (_, n) => ({...base, id:String(n)}))).error,
    'too_many_shots')
  assert.equal(check([{...base, id:'x'.repeat(129)}]).error, 'long_shot_id')
  assert.equal(check([{...base, frames:Array(200001).fill(1)}]).error, 'too_many_frames')
  assert.equal(check([{...base, unrecognized:true}]).error, 'invalid_shot_fields')
  assert.equal(check([{...base, id:'雪'}]).status, 0)
})

test('bounded worklist covers holes in local and edit coordinates only after approval of numbering', t => {
  const dir = sandbox(t)
  const example = fileURLToPath(new URL('./pickup.json', import.meta.url))
  const sample = JSON.parse(readFileSync(example, 'utf8'))
  const report = run(1, 'plan', example)
  assert.deepEqual(report.worklist, {
    holds: [], frames: '5', jobs: [
      {id: 'A', source: {first:-2,last:-1},edit:{first:100,last:101}},
      {id: 'A', source: {first: 0,last:0},edit:{first:102,last:102}},
      {id: 'B', source: {first:51,last:52},edit:{first:106,last:107}}
    ]
  })
  const file = join(dir,'input.json')
  for (const config of [null, {batch_size: 2}, {batch_size: 0,max_jobs: 3},
    {batch_size: '2',max_jobs: 3}, {batch_size: 2,max_jobs: 2},
    {batch_size: 2,max_jobs: 3,unknown: 0}]) {
    writeFileSync(file, JSON.stringify({...sample,worklist: config}))
    run(2,'plan',file)
  }
  sample.shots[0].frames.push(2)
  writeFileSync(file, JSON.stringify(sample))
  const held = run(1, 'plan', file)
  assert.deepEqual(held.worklist,{holds:['duplicate_source'],frames:'0',jobs:[]})
  sample.shots[0].frames = [-2,-1,0,1,2,3]
  sample.shots[1].frames = [51,52]
  writeFileSync(file, JSON.stringify(sample))
  assert.deepEqual(run(0,'plan',file).worklist,{holds:[],frames:'0',jobs:[]})
})
