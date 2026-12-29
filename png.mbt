///|
/// PNG colour types are numeric: 0 grey, 2 RGB, 3 indexed, 4 grey+alpha, 6 RGBA.
/// This struct describes the first chunk only. It makes no claim about the image data.
#derive(Eq, Debug, ToJson)
pub(all) struct PngHeader {
  width : Int32
  height : Int32
  depth : Int32
  color : Int32
  interlaced : Bool
}

///|
fn be32(data : Bytes, i : Int32) -> UInt32 {
  (data[i].to_uint() << 24) |
  (data[i + 1].to_uint() << 16) |
  (data[i + 2].to_uint() << 8) |
  data[i + 3].to_uint()
}

///|
/// The first CRC covers the four-byte chunk type and its thirteen data bytes.
fn first_crc(data : Bytes) -> UInt32 {
  let mut crc = 0xffffffffU
  for i in 12..<29 {
    crc = crc ^ data[i].to_uint()
    for _ in 0..<8 {
      crc = if (crc & 1U) == 1U { (crc >> 1) ^ 0xedb88320U } else { crc >> 1 }
    }
  }
  crc.lnot()
}

///|
pub fn valid_depth(color : Int32, depth : Int32) -> Bool {
  match color {
    0 => depth == 1 || depth == 2 || depth == 4 || depth == 8 || depth == 16
    2 | 4 | 6 => depth == 8 || depth == 16
    3 => depth == 1 || depth == 2 || depth == 4 || depth == 8
    _ => false
  }
}

///|
/// Requires 33 bytes. No slicing, decompression, allocation based on dimensions
/// or inspection of chunks after IHDR. A successful result is header-only.
pub fn inspect_png(data : Bytes) -> Result[PngHeader, String] {
  if data.length() < 8 {
    return Err("truncated_signature")
  }
  if be32(data, 0) != 0x89504e47U || be32(data, 4) != 0x0d0a1a0aU {
    return Err("bad_signature")
  }
  if data.length() < 33 {
    return Err("truncated_ihdr")
  }
  if be32(data, 8) != 13U || be32(data, 12) != 0x49484452U {
    return Err("bad_first_chunk")
  }
  if first_crc(data) != be32(data, 29) {
    return Err("bad_ihdr_crc")
  }
  let width = be32(data, 16).reinterpret_as_int()
  let height = be32(data, 20).reinterpret_as_int()
  if width <= 0 || height <= 0 {
    return Err("bad_dimensions")
  }
  let depth = data[24].to_int()
  let color = data[25].to_int()
  if !valid_depth(color, depth) {
    return Err("bad_color_depth")
  }
  if data[26].to_int() != 0 || data[27].to_int() != 0 || data[28].to_int() > 1 {
    return Err("unsupported_encoding")
  }
  Ok({ width, height, depth, color, interlaced: data[28].to_int() == 1, })
}

///|
/// Report every difference in deterministic field order.
pub fn PngHeader::differences(
  actual : PngHeader,
  expected : PngHeader,
) -> Array[String] {
  let fields = []
  if actual.width != expected.width {
    fields.push("width")
  }
  if actual.height != expected.height {
    fields.push("height")
  }
  if actual.depth != expected.depth {
    fields.push("depth")
  }
  if actual.color != expected.color {
    fields.push("color")
  }
  if actual.interlaced != expected.interlaced {
    fields.push("interlaced")
  }
  fields
}
