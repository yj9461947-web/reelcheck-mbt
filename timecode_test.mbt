///|
test "one-based frame numbers and a negative handle" {
  assert_eq(@reelcheck.relative_timecode(1, 1, 24).unwrap(), "00:00:00:00")
  assert_eq(@reelcheck.relative_timecode(24, 1, 24).unwrap(), "00:00:00:23")
  assert_eq(@reelcheck.relative_timecode(25, 1, 24).unwrap(), "00:00:01:00")
  assert_eq(@reelcheck.relative_timecode(0, 1, 24).unwrap(), "-00:00:00:01")
  assert_eq(@reelcheck.relative_timecode(720, 1, 24).unwrap(), "00:00:29:23")
  assert_eq(
    @reelcheck.frame_at_timecode("00:01:00:00", 1001, 25).unwrap(),
    2501,
  )
  assert_eq(
    @reelcheck.frame_at_timecode("-00:00:01:01", 1001, 25).unwrap(),
    975,
  )
  assert_eq(
    @reelcheck.relative_timecode(2160001, 1, 25).unwrap(),
    "24:00:00:00",
  )
}

///|
test "relative origins on opposite ends of Int32 and exact rate boundaries" {
  let lo = -2147483648
  let hi = 2147483647
  for fps in [24, 25, 30, 48, 50, 60] {
    for base in [lo, -1, 0, 1, 1001, hi] {
      for f in [lo, -fps, -1, 0, 1, fps - 1, fps, fps + 1, hi] {
        let label = @reelcheck.relative_timecode(f, base, fps).unwrap()
        assert_eq(@reelcheck.frame_at_timecode(label, base, fps).unwrap(), f)
      }
    }
  }
  assert_true(@reelcheck.frame_at_timecode("00:00:00:01", hi, 60) is Err(_))
  assert_true(@reelcheck.frame_at_timecode("-00:00:00:01", lo, 24) is Err(_))
}

///|
test "non-canonical input, unsupported rates and out-of-domain results" {
  for
    label in [
      "", "-", "0:00:00:00", "000:00:00:00", "+00:00:00:00", "-00:00:00:00", "00:60:00:00",
      "00:00:60:00", "00:00:00:24", "00:00:00;00", "99:0x:00:00", "00:00:00:01 ",
      "00:00:00:０１", "00:00:00:0/", "99999:00:00:00", "100000:00:00:00",
    ] {
    assert_true(@reelcheck.frame_at_timecode(label, 0, 24) is Err(_))
  }
  for rate in [0, -24, 23, 29, 59, 120] {
    assert_true(@reelcheck.frame_at_timecode("00:00:00:00", 0, rate) is Err(_))
    assert_true(@reelcheck.relative_timecode(1, 1, rate) is Err(_))
  }
}

///|
test "map a real repair to an edit timecode, never its local frame" {
  let s = shot("insert", 501, 505, 124, [501, 502, 504, 505])
  let plan = @reelcheck.plan_repairs(124, 128, [s], 8, 8).unwrap()
  let r = plan.jobs[0]
  assert_eq(r.source.first, 503)
  assert_eq(
    @reelcheck.relative_timecode(r.edit.first, 100, 25).unwrap(),
    "00:00:01:01",
  )
  assert_eq(
    @reelcheck.frame_at_timecode("00:00:01:01", 100, 25).unwrap(),
    r.edit.first,
  )
}

///|
test "every frame around the first minute at all supported rates" {
  for rate in [24, 25, 30, 48, 50, 60] {
    let base = 1001
    for i in 0..<(rate * 61) {
      let label = @reelcheck.relative_timecode(base + i, base, rate).unwrap()
      assert_eq(
        @reelcheck.frame_at_timecode(label, base, rate).unwrap(),
        base + i,
      )
    }
    assert_eq(
      @reelcheck.relative_timecode(base + 60 * rate, base, rate).unwrap(),
      "00:01:00:00",
    )
  }
}
