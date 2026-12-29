///|
/// An inclusive run of missing frame numbers, in ascending order.
#derive(Eq, Debug, ToJson)
pub(all) struct Gap {
  first : Int32
  last : Int32
}

///|
/// A repeated frame number and its total occurrences in the input.
#derive(Eq, Debug, ToJson)
pub(all) struct Copies {
  frame : Int32
  count : Int32
}

///|
/// Values outside the requested span are retained, including repeated values.
/// The repeated list concerns expected frames only. All arrays are sorted.
#derive(Eq, Debug, ToJson)
pub(all) struct Coverage {
  expected : Int64
  present : Int64
  missing : Array[Gap]
  repeated : Array[Copies]
  outside : Array[Int32]
}

///|
/// Reject errors explicitly. Having all frame numbers does not imply a clean delivery.
pub fn Coverage::is_clean(self : Coverage) -> Bool {
  self.missing.is_empty() && self.repeated.is_empty() && self.outside.is_empty()
}

///|
/// Count frames without allocating an entry for each expected number.
/// Inputs are signed to admit pre-roll. Sorting a copy preserves the caller's order.
pub fn audit_frames(
  first : Int32,
  last : Int32,
  frames : Array[Int32],
) -> Result[Coverage, String] {
  if first > last {
    return Err("reversed frame span")
  }
  let sorted = frames.copy()
  sorted.sort()
  let missing : Array[Gap] = []
  let repeated : Array[Copies] = []
  let outside : Array[Int32] = []
  let mut cursor = first.to_int64()
  let mut present = 0L
  let mut i = 0
  while i < sorted.length() {
    let x = sorted[i]
    if x < first || x > last {
      outside.push(x)
      i += 1
      continue
    }
    let begin = i
    while i < sorted.length() && sorted[i] == x {
      i += 1
    }
    if i - begin > 1 {
      repeated.push({ frame: x, count: i - begin, })
    }
    if x.to_int64() > cursor {
      missing.push({ first: cursor.to_int(), last: x - 1, })
    }
    present += 1L
    cursor = x.to_int64() + 1L
  }
  if cursor <= last.to_int64() {
    missing.push({ first: cursor.to_int(), last, })
  }
  Ok({
    expected: last.to_int64() - first.to_int64() + 1L,
    present,
    missing,
    repeated,
    outside,
  })
}

///|
/// Stable compact rendering for hands-on reports.
pub fn Coverage::ranges(self : Coverage) -> String {
  self.missing
  .map(fn(g) {
    if g.first == g.last {
      g.first.to_string()
    } else {
      "\{g.first}..\{g.last}"
    }
  })
  .join(",")
}
