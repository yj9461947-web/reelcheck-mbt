///|
test "two takes with pre-roll backfill only their own missing frames" {
  let a = shot("A", -2, 3, 100, [3, 1, 2])
  let b = shot("B", 51, 52, 106, [])
  let p = @reelcheck.plan_repairs(100, 107, [b, a], 2, 3).unwrap()
  assert_true(p.holds.is_empty())
  assert_eq(p.frames, 5L)
  assert_true(
    p.jobs ==
    [
      {
        id: "A",
        source: { first: -2, last: -1, },
        edit: { first: 100, last: 101, },
      },
      {
        id: "A",
        source: { first: 0, last: 0, },
        edit: { first: 102, last: 102, },
      },
      {
        id: "B",
        source: { first: 51, last: 52, },
        edit: { first: 106, last: 107, },
      },
    ],
  )
  assert_true(
    @reelcheck.plan_repairs(100, 107, [a, b], 2, 2) == Err("job limit exceeded"),
  )
}

///|
test "do not plan a disputed delivery even if some files are missing" {
  let p = @reelcheck.plan_repairs(
    1,
    5,
    [shot("A", 1, 3, 0, [2, 2, 0]), shot("B", 1, 2, 2, [])],
    1,
    1,
  ).unwrap()
  assert_true(
    p.holds ==
    [
      "edit_gap", "edit_overlap", "edit_overrun", "duplicate_source", "source_out_of_range",
    ],
  )
  assert_true(p.jobs.is_empty())
  assert_eq(p.frames, 0L)
  let clean = @reelcheck.plan_repairs(1, 2, [shot("OK", 1, 2, 1, [1, 2])], 1, 1).unwrap()
  assert_true(clean.holds.is_empty() && clean.jobs.is_empty())
}

///|
test "huge spans are bounded before splitting and signed endpoints stay exact" {
  let lo = -2147483648
  let hi = 2147483647
  let all = [shot("T", lo, hi, lo, [])]
  assert_true(
    @reelcheck.plan_repairs(lo, hi, all, 1, 100000) == Err("job limit exceeded"),
  )
  let p = @reelcheck.plan_repairs(lo, hi, all, hi, 3).unwrap()
  assert_eq(p.frames, 4294967296L)
  assert_eq(p.jobs.length(), 3)
  assert_true(p.jobs[0].source == { first: lo, last: -2, })
  assert_true(p.jobs[1].source == { first: -1, last: 2147483645, })
  assert_true(p.jobs[2].source == { first: 2147483646, last: hi, })
  let cross = @reelcheck.plan_repairs(
    hi - 1,
    hi,
    [shot("Y", lo, lo + 1, hi - 1, [])],
    1,
    2,
  ).unwrap()
  assert_eq(cross.jobs[1].edit.last, hi)
  assert_true(@reelcheck.plan_repairs(lo, hi, all, 0, 2) is Err(_))
  assert_true(@reelcheck.plan_repairs(lo, hi, all, 2, 100001) is Err(_))
  assert_true(@reelcheck.plan_repairs(0, -1, all, 1, 1) is Err(_))
}

///|
/// 256 availability masks x 8 batch sizes. Compare each emitted source and
/// edit number to a flat oracle and assert that adjacent chunks are minimal.
test "all eight-frame availability masks conserve exactly the missing slots" {
  for mask in 0..<256 {
    let available : Array[Int32] = []
    let absent : Array[Int32] = []
    for i in 0..<8 {
      if (mask & (1 << i)) != 0 {
        available.push(i - 3)
      } else {
        absent.push(i - 3)
      }
    }
    for size in 1..<9 {
      let p = @reelcheck.plan_repairs(
        80,
        87,
        [shot("M", -3, 4, 80, available)],
        size,
        8,
      ).unwrap()
      let actual : Array[Int32] = []
      let mut previous_end = -99
      let mut previous_size = 0
      for job in p.jobs {
        let n = job.source.last - job.source.first + 1
        assert_true(n >= 1 && n <= size)
        if previous_end + 1 == job.source.first {
          assert_eq(previous_size, size)
        }
        previous_size = n
        previous_end = job.source.last
        assert_eq(job.edit.first, job.source.first + 83)
        assert_eq(job.edit.last, job.source.last + 83)
        for i in 0..<n {
          actual.push(job.source.first + i)
        }
      }
      assert_eq(p.frames, absent.length().to_int64())
      assert_true(actual == absent)
    }
  }
}
