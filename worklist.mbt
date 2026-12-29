///|
/// A plan is advisory only. A nonempty holds list suppresses every job so
/// nobody spends render time on a disputed edit or a dirty delivery manifest.
#derive(Eq, Debug, ToJson)
pub(all) struct Worklist {
  holds : Array[String]
  frames : Int64
  jobs : Array[Repair]
}

///|
/// Recheck the original inputs instead of trusting a user-constructed report.
/// Work in inclusive source coordinates. The edit span is a translated copy.
/// No jobs are sent anywhere. Plan allocation is bounded separately from time span.
pub fn plan_repairs(
  first : Int32,
  last : Int32,
  shots : Array[Shot],
  batch_size : Int32,
  max_jobs : Int32,
) -> Result[Worklist, String] {
  let t = match audit_timeline(first, last, shots) {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  split_missing(t, batch_size, max_jobs)
}

///|
/// Private so the JSON adapter can reuse a freshly checked timeline safely.
fn split_missing(
  t : Timeline,
  batch_size : Int32,
  max_jobs : Int32,
) -> Result[Worklist, String] {
  if batch_size < 1 {
    return Err("invalid batch size")
  }
  if max_jobs < 1 || max_jobs > 100000 {
    return Err("invalid job limit")
  }
  let holds : Array[String] = []
  if !t.gaps.is_empty() {
    holds.push("edit_gap")
  }
  if !t.overlaps.is_empty() {
    holds.push("edit_overlap")
  }
  if !t.overruns.is_empty() {
    holds.push("edit_overrun")
  }
  if t.shots.iter().any(fn(s) { !s.coverage.repeated.is_empty() }) {
    holds.push("duplicate_source")
  }
  if t.shots.iter().any(fn(s) { !s.coverage.outside.is_empty() }) {
    holds.push("source_out_of_range")
  }
  if !holds.is_empty() {
    return Ok({ holds, frames: 0L, jobs: [], })
  }
  let size = batch_size.to_int64()
  let mut count = 0L
  let mut frames = 0L
  for gap in t.repairs {
    let n = gap.source.last.to_int64() - gap.source.first.to_int64() + 1L
    frames += n
    count += (n - 1L) / size + 1L
    if count > max_jobs.to_int64() {
      return Err("job limit exceeded")
    }
  }
  let jobs : Array[Repair] = []
  for gap in t.repairs {
    let offset = gap.edit.first.to_int64() - gap.source.first.to_int64()
    let mut a = gap.source.first.to_int64()
    let high = gap.source.last.to_int64()
    while a <= high {
      let stop = a + size - 1L
      let b = if stop > high { high } else { stop }
      jobs.push({
        id: gap.id,
        source: { first: a.to_int(), last: b.to_int(), },
        edit: { first: (a + offset).to_int(), last: (b + offset).to_int(), },
      })
      a = b + 1L
    }
  }
  Ok({ holds, frames, jobs, })
}
