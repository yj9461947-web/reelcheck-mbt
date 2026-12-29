///|
fn shot(
  id : String,
  first : Int32,
  last : Int32,
  start : Int32,
  frames : Array[Int32],
) -> @reelcheck.Shot {
  { id, local_first: first, local_last: last, edit_in: start, frames, }
}

///|
test "issue 1: local completeness is not editorial continuity" {
  let a = shot("A", 1, 3, 100, [2, 3, 1])
  let b = shot("B", 1, 3, 102, [3, 1, 2])
  let requests = [b, a]
  let r = @reelcheck.audit_timeline(100, 105, requests).unwrap()
  assert_true(r.shots.iter().all(fn(s) { s.coverage.is_clean() }))
  assert_false(r.is_clean())
  assert_true(r.gaps == [{ first: 105, last: 105, }])
  assert_true(
    r.overlaps == [{ a: "A", b: "B", edit: { first: 102, last: 102, }, }],
  )
  assert_true(r.repairs.is_empty())
  assert_true(requests == [b, a])
  let moved = shot("B", 1, 3, 103, [3, 1, 2])
  assert_true(
    @reelcheck.audit_timeline(100, 105, [moved, a]).unwrap().is_clean(),
  )
  let damaged = shot("B", 1, 3, 103, [1, 3])
  let z = @reelcheck.audit_timeline(100, 105, [a, damaged]).unwrap()
  assert_true(z.gaps.is_empty() && z.overlaps.is_empty())
  assert_true(
    z.repairs ==
    [
      {
        id: "B",
        source: { first: 2, last: 2, },
        edit: { first: 104, last: 104, },
      },
    ],
  )
  assert_false(z.is_clean())
}

///|
test "cross-zero, cropped shots, outliers and duplicates" {
  let r = @reelcheck.audit_timeline(-1, 1, [
    shot("雪", -3, 3, -3, [-3, -2, 1, 1, 2, 3, 4]),
  ]).unwrap()
  assert_true(
    r.overruns ==
    [
      { id: "雪", edit: { first: -3, last: -2, }, },
      { id: "雪", edit: { first: 2, last: 3, }, },
    ],
  )
  assert_true(r.shots[0].coverage.repeated == [{ frame: 1, count: 2, }])
  assert_true(r.shots[0].coverage.outside == [4])
  assert_true(
    r.repairs ==
    [
      {
        id: "雪",
        source: { first: -1, last: 0, },
        edit: { first: -1, last: 0, },
      },
    ],
  )
  assert_true(r.gaps.is_empty())
  let d = @reelcheck.audit_timeline(7, 7, [shot("take", 0, 0, 7, [0, 0])]).unwrap()
  assert_false(d.is_clean())
  assert_true(d.gaps.is_empty() && d.repairs.is_empty())
}

///|
test "one long take cannot lose a non-neighboring nested intersection" {
  let a = shot("A", 0, 20, -10, [])
  let b = shot("B", 1, 2, -9, [])
  let c = shot("C", 0, 2, 4, [])
  let d = shot("D", 0, 0, 4, [])
  let r = @reelcheck.audit_timeline(-10, 10, [d, a, c, b]).unwrap()
  assert_true(r.gaps.is_empty())
  assert_true(
    r.overlaps ==
    [
      { a: "A", b: "B", edit: { first: -9, last: -8, }, },
      { a: "A", b: "C", edit: { first: 4, last: 6, }, },
      { a: "A", b: "D", edit: { first: 4, last: 4, }, },
      { a: "C", b: "D", edit: { first: 4, last: 4, }, },
    ],
  )
  assert_true(r == @reelcheck.audit_timeline(-10, 10, [b, c, a, d]).unwrap())
}

///|
test "no assignments, or assignments entirely before and after the cut" {
  let r = @reelcheck.audit_timeline(-3, 5, []).unwrap()
  assert_true(r.gaps == [{ first: -3, last: 5, }])
  assert_false(r.is_clean())
  let off = @reelcheck.audit_timeline(-3, 5, [
    shot("before", 1, 1, -5, [1]),
    shot("after", 1, 2, 7, [1, 2]),
  ]).unwrap()
  assert_true(off.gaps == r.gaps)
  assert_true(
    off.overruns ==
    [
      { id: "before", edit: { first: -5, last: -5, }, },
      { id: "after", edit: { first: 7, last: 8, }, },
    ],
  )
}

///|
test "reject ambiguous names, invalid spans and a mapped endpoint overflow" {
  let good = shot("X", 0, 1, 0, [])
  assert_true(@reelcheck.audit_timeline(1, 0, []) is Err(_))
  assert_true(@reelcheck.audit_timeline(0, 1, [good, good]) is Err(_))
  for name in ["", " ", " X", "X "] {
    assert_true(
      @reelcheck.audit_timeline(0, 1, [shot(name, 0, 1, 0, [])]) is Err(_),
    )
  }
  assert_true(
    @reelcheck.audit_timeline(0, 1, [shot("X", 1, 0, 0, [])]) is Err(_),
  )
  assert_true(
    @reelcheck.audit_timeline(0, 1, [shot("X", 0, 1, 2147483647, [])]) is Err(_),
  )
}

///|
test "full signed span stays sparse and offsets can exceed i32" {
  let lo = -2147483648
  let hi = 2147483647
  let r = @reelcheck.audit_timeline(lo, hi, [
    shot("A", hi, hi, lo, []),
    shot("B", lo, lo, hi, []),
  ]).unwrap()
  assert_true(r.gaps == [{ first: lo + 1, last: hi - 1, }])
  assert_true(r.repairs[0].edit == { first: lo, last: lo, })
  assert_true(r.repairs[1].edit == { first: hi, last: hi, })
  let full = @reelcheck.audit_timeline(lo, hi, [
    shot("all", lo, hi, lo, [lo, hi]),
  ]).unwrap()
  assert_true(full.gaps.is_empty())
  assert_true(full.repairs[0].source == r.gaps[0])
}

///|
/// 15 possible spans per take. The oracle inspects each of five frame slots
/// directly, independently of the sweep used by audit_timeline.
test "3375 three-take plans match a direct per-slot oracle" {
  let spans : Array[@reelcheck.Gap] = []
  for a in 0..<5 {
    for b in a..<5 {
      spans.push({ first: a - 2, last: b - 2, })
    }
  }
  for x in spans {
    for y in spans {
      for z in spans {
        let plan = [x, y, z]
        let inputs = []
        for i, g in plan {
          inputs.push(shot(i.to_string(), 1, g.last - g.first + 1, g.first, []))
        }
        let r = @reelcheck.audit_timeline(-1, 1, inputs).unwrap()
        for index in 0..<5 {
          let f = index - 2
          let n = plan
            .iter()
            .filter(fn(g) { g.first <= f && f <= g.last })
            .count()
          let holes = r.gaps
            .iter()
            .filter(fn(g) { g.first <= f && f <= g.last })
            .count()
          let hits = r.overlaps
            .iter()
            .filter(fn(o) { o.edit.first <= f && f <= o.edit.last })
            .count()
          let excess = r.overruns
            .iter()
            .filter(fn(o) { o.edit.first <= f && f <= o.edit.last })
            .count()
          let inside = -1 <= f && f <= 1
          assert_eq(holes, if inside && n == 0 { 1 } else { 0 })
          assert_eq(hits, n * (n - 1) / 2)
          assert_eq(excess, if inside { 0 } else { n })
        }
      }
    }
  }
}
