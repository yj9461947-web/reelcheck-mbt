///|
/// Integer-rate, non-drop timing for frame addresses in an edit.
/// The caller supplies the edit-frame number displayed at 00:00:00:00.
/// Hours have a minimum width of two digits and never wrap at midnight.
fn rate_ok(fps : Int32) -> Bool {
  fps == 24 || fps == 25 || fps == 30 || fps == 48 || fps == 50 || fps == 60
}

///|
fn tc_field(n : Int64) -> String {
  if n < 10L {
    "0\{n}"
  } else {
    "\{n}"
  }
}

///|
/// Return a signed elapsed code. A leading minus applies to all four fields.
/// Widen before subtracting so opposite ends of Int32 remain representable.
pub fn relative_timecode(
  frame : Int32,
  origin : Int32,
  fps : Int32,
) -> Result[String, String] {
  if !rate_ok(fps) {
    return Err("unsupported frame rate")
  }
  let diff = frame.to_int64() - origin.to_int64()
  let sign = if diff < 0L { "-" } else { "" }
  let distance = if diff < 0L { -diff } else { diff }
  let total = distance / fps.to_int64()
  let h = tc_field(total / 3600L)
  let m = tc_field(total / 60L % 60L)
  let s = tc_field(total % 60L)
  let f = tc_field(distance % fps.to_int64())
  Ok("\{sign}\{h}:\{m}:\{s}:\{f}")
}

///|
/// Read at most five ASCII digits, without locale or floating-point conversions.
fn tc_digits(text : String, start : Int32, count : Int32) -> Int64 {
  let mut value = 0L
  for i in start..<(start + count) {
    let digit = text[i].to_int() - 48
    if digit < 0 || digit > 9 {
      return -1L
    }
    value = value * 10L + digit.to_int64()
  }
  value
}

///|
/// Strict inverse of relative_timecode. Reject ambiguous or non-canonical input:
/// negative zero, padded hours beyond two digits, drop-frame punctuation,
/// non-ASCII signs or digits, and frame addresses outside the signed domain.
pub fn frame_at_timecode(
  text : String,
  origin : Int32,
  fps : Int32,
) -> Result[Int32, String] {
  if !rate_ok(fps) {
    return Err("unsupported frame rate")
  }
  let n = text.length()
  if n < 11 || n > 15 {
    return Err("invalid timecode")
  }
  let neg = text[0].to_int() == 45
  let start = if neg { 1 } else { 0 }
  let p = n - 9
  let width = p - start
  if width < 2 ||
    width > 5 ||
    (width > 2 && text[start].to_int() == 48) ||
    text[p].to_int() != 58 ||
    text[p + 3].to_int() != 58 ||
    text[p + 6].to_int() != 58 {
    return Err("invalid timecode")
  }
  let h = tc_digits(text, start, width)
  let m = tc_digits(text, p + 1, 2)
  let s = tc_digits(text, p + 4, 2)
  let f = tc_digits(text, p + 7, 2)
  if h < 0L ||
    m < 0L ||
    m >= 60L ||
    s < 0L ||
    s >= 60L ||
    f < 0L ||
    f >= fps.to_int64() {
    return Err("invalid timecode")
  }
  let count = ((h * 60L + m) * 60L + s) * fps.to_int64() + f
  if neg && count == 0L {
    return Err("negative zero")
  }
  let answer = origin.to_int64() + (if neg { -count } else { count })
  if answer < -2147483648L || answer > 2147483647L {
    return Err("frame out of range")
  }
  Ok(answer.to_int())
}
