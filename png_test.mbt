///|
/// Only constants for a signature and a first chunk, never image content.
/// Checksums were generated separately with Python's zlib.crc32.
fn fixture(i : Int32) -> Bytes {
  let cases : Array[Array[Int32]] = [
    [
      137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 5, 0, 0,
      0, 2, 208, 16, 2, 0, 0, 0, 16, 143, 150, 66,
    ],
    [
      137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 1, 64,
      0, 0, 0, 240, 8, 6, 0, 0, 1, 6, 42, 141, 253,
    ],
    [
      137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 0, 0,
      0, 0, 32, 8, 0, 0, 0, 0, 25, 76, 38, 248,
    ],
    [
      137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 8, 0, 128,
      0, 0, 0, 8, 0, 0, 0, 0, 194, 118, 194, 196,
    ],
    [
      137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 2, 0,
      0, 0, 2, 16, 3, 0, 0, 0, 21, 248, 33, 85,
    ],
    [
      137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 2, 0,
      0, 0, 2, 8, 2, 1, 0, 0, 252, 22, 240, 68,
    ],
    [
      137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 2, 0,
      0, 0, 2, 8, 2, 0, 1, 0, 228, 207, 171, 50,
    ],
    [
      137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 2, 0,
      0, 0, 2, 8, 2, 0, 0, 2, 19, 218, 251, 95,
    ],
    [
      137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 127, 255, 255,
      255, 0, 0, 0, 1, 1, 0, 0, 0, 0, 136, 77, 14, 112,
    ],
  ]
  Bytes::makei(33, fn(j) { cases[i][j].to_byte() })
}

///|
test "read a 16-bit RGB header, ignore all later bytes" {
  let h = fixture(0)
  let actual = @reelcheck.inspect_png(h).unwrap()
  assert_true(
    actual ==
    { width: 1280, height: 720, depth: 16, color: 2, interlaced: false, },
  )
  let junk = Bytes::makei(70, fn(i) {
    if i < 33 {
      h[i]
    } else {
      (255).to_byte()
    }
  })
  assert_true(@reelcheck.inspect_png(junk) == Ok(actual))
  assert_true(actual.differences(actual).is_empty())
  let other = @reelcheck.inspect_png(fixture(1)).unwrap()
  assert_true(
    other.differences(actual) ==
    ["width", "height", "depth", "color", "interlaced"],
  )
}

///|
test "all 33 incomplete prefixes fail with a useful reason" {
  let h = fixture(0)
  for i in 0..<33 {
    let input = Bytes::makei(i, fn(j) { h[j] })
    let reason = if i < 8 { "truncated_signature" } else { "truncated_ihdr" }
    assert_true(@reelcheck.inspect_png(input) == Err(reason))
  }
}

///|
test "a flipped bit in every header position is noticed" {
  let h = fixture(0)
  for i in 0..<33 {
    let input = Bytes::makei(33, fn(j) {
      if i == j {
        (h[j].to_int() ^ 1).to_byte()
      } else {
        h[j]
      }
    })
    let error = if i < 8 {
      "bad_signature"
    } else if i < 16 {
      "bad_first_chunk"
    } else {
      "bad_ihdr_crc"
    }
    assert_true(@reelcheck.inspect_png(input) == Err(error))
  }
}

///|
test "reject impossible but checksum-consistent metadata" {
  for i in [2, 3] {
    assert_true(@reelcheck.inspect_png(fixture(i)) == Err("bad_dimensions"))
  }
  assert_true(@reelcheck.inspect_png(fixture(4)) == Err("bad_color_depth"))
  for i in [5, 6, 7] {
    assert_true(
      @reelcheck.inspect_png(fixture(i)) == Err("unsupported_encoding"),
    )
  }
  assert_eq(@reelcheck.inspect_png(fixture(8)).unwrap().width, 2147483647)
}

///|
test "exactly fifteen colour/depth pairs are legal" {
  let allowed = [
    (0, 1),
    (0, 2),
    (0, 4),
    (0, 8),
    (0, 16),
    (2, 8),
    (2, 16),
    (3, 1),
    (3, 2),
    (3, 4),
    (3, 8),
    (4, 8),
    (4, 16),
    (6, 8),
    (6, 16),
  ]
  for color in 0..<256 {
    for depth in 0..<256 {
      assert_eq(
        @reelcheck.valid_depth(color, depth),
        allowed.contains((color, depth)),
      )
    }
  }
}
