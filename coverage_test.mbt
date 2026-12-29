///|
test "an extra copy hides a missing file if only totals are checked" {
  let input = [2, 3, 7, 4, 3, 1, 6]
  let report = @reelcheck.audit_frames(1, 7, input).unwrap()
  assert_eq(report.ranges(), "5")
  assert_eq(report.expected, 7L)
  assert_eq(report.present, 6L)
  assert_true(report.repeated == [{ frame: 3, count: 2, }])
  assert_false(report.is_clean())
  assert_true(input == [2, 3, 7, 4, 3, 1, 6])
}

///|
test "negative pre-roll with outside frames and gaps on both ends" {
  let r = @reelcheck.audit_frames(-4, 5, [0, 2, -9, 1, 10, 10, -2]).unwrap()
  assert_eq(r.ranges(), "-4..-3,-1,3..5")
  assert_true(r.outside == [-9, 10, 10])
  assert_true(r.repeated.is_empty())
  assert_eq(r.present, 4L)
}

///|
test "all signed frame numbers without a dense bitmap" {
  let r = @reelcheck.audit_frames(-2147483648, 2147483647, [
    -2147483648, 2147483647,
  ]).unwrap()
  assert_eq(r.expected, 4294967296L)
  assert_eq(r.ranges(), "-2147483647..2147483646")
}

///|
test "zero files and one expected frame" {
  let r = @reelcheck.audit_frames(15, 15, []).unwrap()
  assert_eq(r.ranges(), "15")
  assert_eq(r.present, 0L)
}

///|
test "reversed endpoints are rejected" {
  assert_true(@reelcheck.audit_frames(2, 1, []) is Err(_))
}

///|
test "completed out-of-order render" {
  let r = @reelcheck.audit_frames(-1, 2, [1, 2, 0, -1]).unwrap()
  assert_true(r.is_clean())
  assert_eq(r.ranges(), "")
}

///|
/// Compare compressed coverage to a direct oracle for 3^7 multisets.
/// Each of five expected slots and two boundary values may have 0, 1 or 2 copies.
test "2187 small frame multisets preserve multiplicity and report exact gaps" {
  for seed in 0..<2187 {
    let mut digits = seed
    let frames = []
    let mut expected_count = 0L
    let mut outside_count = 0
    let mut duplicates = 0
    for j in 0..<7 {
      let x = 3 - j
      let k = digits % 3
      digits = digits / 3
      for _ in 0..<k {
        frames.push(x)
      }
      if x < -2 || x > 2 {
        outside_count += k
      } else {
        if k > 0 {
          expected_count += 1L
        }
        if k == 2 {
          duplicates += 1
        }
      }
    }
    let c = @reelcheck.audit_frames(-2, 2, frames).unwrap()
    assert_eq(c.present, expected_count)
    assert_eq(c.repeated.length(), duplicates)
    assert_eq(c.outside.length(), outside_count)
    let mut prev = -4
    for g in c.missing {
      assert_true(g.first > prev + 1 && g.first <= g.last && g.last <= 2)
      prev = g.last
    }
    for offset in 0..<5 {
      let x = offset - 2
      let mut absent = false
      for g in c.missing {
        if x >= g.first && x <= g.last {
          absent = true
        }
      }
      assert_eq(absent, !frames.contains(x))
    }
  }
}
