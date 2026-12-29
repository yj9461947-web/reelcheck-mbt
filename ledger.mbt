///|
/// One independent render range. local_first maps directly to edit_in.
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct Shot {
  id : String
  local_first : Int32
  local_last : Int32
  edit_in : Int32
  frames : Array[Int32]
}

///|
/// The scheduled span and the received files answer different questions.
#derive(Eq, Debug, ToJson)
pub(all) struct ShotReport {
  id : String
  edit : Gap
  coverage : Coverage
}

///|
/// Each record represents one unordered pair of shots, even in a three-way collision.
#derive(Eq, Debug, ToJson)
pub(all) struct Overlap {
  a : String
  b : String
  edit : Gap
}

///|
/// A stretch of scheduled frames outside the requested programme.
#derive(Eq, Debug, ToJson)
pub(all) struct Overrun {
  id : String
  edit : Gap
}

///|
/// Rerender only the indicated source range. edit is its position in the cut.
#derive(Eq, Debug, ToJson)
pub(all) struct Repair {
  id : String
  source : Gap
  edit : Gap
}

///|
/// gaps describe missing editorial assignments. repairs describe missing files.
#derive(Eq, Debug, ToJson)
pub(all) struct Timeline {
  shots : Array[ShotReport]
  gaps : Array[Gap]
  overlaps : Array[Overlap]
  overruns : Array[Overrun]
  repairs : Array[Repair]
}

///|
pub fn Timeline::is_clean(self : Timeline) -> Bool {
  self.gaps.is_empty() &&
  self.overlaps.is_empty() &&
  self.overruns.is_empty() &&
  self.shots.iter().all(fn(s) { s.coverage.is_clean() })
}

///|
/// Sort the edit decisions without rearranging the caller's array.
/// Emit all pairwise intersections, including conflicts outside the requested cut.
/// A large empty span costs one entry. Time is output-sensitive in the number
/// of overlapping pairs; a long take cannot hide shorter nested conflicts.
pub fn audit_timeline(
  first : Int32,
  last : Int32,
  shots : Array[Shot],
) -> Result[Timeline, String] {
  if first > last {
    return Err("reversed edit span")
  }
  let seen : Map[String, Bool] = Map([])
  let sorted = shots.copy()
  sorted.sort_by(fn(a, b) {
    if a.edit_in != b.edit_in {
      a.edit_in.compare(b.edit_in)
    } else {
      a.id.compare(b.id)
    }
  })
  let reports : Array[ShotReport] = []
  let gaps : Array[Gap] = []
  let overlaps : Array[Overlap] = []
  let overruns : Array[Overrun] = []
  let repairs : Array[Repair] = []
  let active : Array[ShotReport] = []
  let mut cursor = first.to_int64()
  for s in sorted {
    if s.id.is_blank() || s.id.trim().to_owned() != s.id {
      return Err("shot id must be nonblank and trimmed")
    }
    if seen.contains(s.id) {
      return Err("duplicate shot id: \{s.id}")
    }
    seen[s.id] = true
    if s.local_first > s.local_last {
      return Err("reversed local span: \{s.id}")
    }
    let offset = s.edit_in.to_int64() - s.local_first.to_int64()
    let end64 = s.local_last.to_int64() + offset
    if end64 > 2147483647L {
      return Err("edit frame out of range: \{s.id}")
    }
    let lo = s.edit_in
    let hi = end64.to_int()
    let coverage = match audit_frames(s.local_first, s.local_last, s.frames) {
      Ok(c) => c
      Err(e) => return Err(e)
    }
    let row : ShotReport = {
      id: s.id,
      edit: { first: lo, last: hi, },
      coverage,
    }
    reports.push(row)
    for g in coverage.missing {
      repairs.push({
        id: s.id,
        source: g,
        edit: {
          first: (g.first.to_int64() + offset).to_int(),
          last: (g.last.to_int64() + offset).to_int(),
        },
      })
    }
    active.retain(fn(t) { t.edit.last >= lo })
    for t in active {
      overlaps.push({
        a: t.id,
        b: s.id,
        edit: { first: lo, last: hi.min(t.edit.last), },
      })
    }
    active.push(row)
    if lo < first {
      overruns.push({ id: s.id, edit: { first: lo, last: hi.min(first - 1), }, })
    }
    if hi > last {
      overruns.push({ id: s.id, edit: { first: lo.max(last + 1), last: hi, }, })
    }
    if hi < first || lo > last {
      continue
    }
    if lo.to_int64() > cursor {
      gaps.push({ first: cursor.to_int(), last: lo - 1, })
    }
    cursor = cursor.max(end64 + 1L)
  }
  if cursor <= last.to_int64() {
    gaps.push({ first: cursor.to_int(), last, })
  }
  Ok({ shots: reports, gaps, overlaps, overruns, repairs, })
}
