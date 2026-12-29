///|
/// Strict top-level shape for the JSON adapter. The public structural types
/// and the two native validation functions are also usable without this adapter.
#derive(FromJson)
priv struct Plan {
  first : Int32
  last : Int32
  shots : Array[Shot]
}

///|
#derive(FromJson)
priv struct BatchConfig {
  batch_size : Int32
  max_jobs : Int32
}

///|
fn invalid(reason : String) -> String {
  let doc : Json = { "status": 2, "error": @json.to_json(reason) }
  doc.stringify()
}

///|
fn shape(input : Json, names : Array[String]) -> Bool {
  match input {
    Object(map) =>
      map.length() == names.length() &&
      names.iter().all(fn(k) { map.contains(k) })
    _ => false
  }
}

///|
/// Standalone contract for a local JSON manifest. No filenames or user paths.
pub fn report_plan(text : String) -> String {
  let doc = @json.parse(text, reject_duplicate_keys=true) catch {
    _ => return invalid("invalid_json")
  }
  let config : BatchConfig? = if shape(doc, [
      "first", "last", "shots", "worklist",
    ]) {
    guard doc is { "worklist": cfg, .. } &&
      shape(cfg, ["batch_size", "max_jobs"]) else {
      return invalid("invalid_worklist_fields")
    }
    let spec : BatchConfig = @json.from_json(cfg) catch {
      _ => return invalid("invalid_worklist_types")
    }
    Some(spec)
  } else if shape(doc, ["first", "last", "shots"]) {
    None
  } else {
    return invalid("invalid_plan_fields")
  }
  if doc is { "shots": Array(entries), .. } {
    for entry in entries {
      if !shape(entry, ["id", "local_first", "local_last", "edit_in", "frames"]) {
        return invalid("invalid_shot_fields")
      }
    }
  }
  let plan : Plan = @json.from_json(doc) catch {
    _ => return invalid("invalid_plan_types")
  }
  // Avoid presenting a huge, potentially quadratic report over the CLI.
  if plan.shots.length() > 256 {
    return invalid("too_many_shots")
  }
  let mut rows = 0L
  for item in plan.shots {
    if item.id.length() > 128 {
      return invalid("long_shot_id")
    }
    rows += item.frames.length().to_int64()
  }
  if rows > 200000L {
    return invalid("too_many_frames")
  }
  match audit_timeline(plan.first, plan.last, plan.shots) {
    Err(why) => invalid(why)
    Ok(timeline) => {
      let status = if timeline.is_clean() { 0 } else { 1 }
      let base : Json = {
        "status": @json.to_json(status),
        "scope": "numbers_and_edit",
        "timeline": @json.to_json(timeline),
      }
      if config is Some(spec) && base is Object(fields) {
        match split_missing(timeline, spec.batch_size, spec.max_jobs) {
          Err(why) => return invalid(why)
          Ok(jobs) => fields["worklist"] = @json.to_json(jobs)
        }
      }
      base.stringify()
    }
  }
}

///|
/// Bridge for a Uint8Array (on JS) or Bytes (on other targets).
/// Interlace 0 is progressive and 1 is Adam7. The contract is exact.
pub fn report_prefix(
  bytes : Bytes,
  width : Int32,
  height : Int32,
  depth : Int32,
  color : Int32,
  interlace : Int32,
) -> String {
  if width <= 0 ||
    height <= 0 ||
    !valid_depth(color, depth) ||
    (interlace != 0 && interlace != 1) {
    return invalid("invalid_png_contract")
  }
  let expected : PngHeader = {
    width,
    height,
    depth,
    color,
    interlaced: interlace == 1,
  }
  let result : Json = match inspect_png(bytes) {
    Err(why) => { "status": 1, "error": @json.to_json(why) }
    Ok(got) => {
      let diff = got.differences(expected)
      let status = if diff.is_empty() { 0 } else { 1 }
      {
        "status": @json.to_json(status),
        "observed": @json.to_json(got),
        "different": @json.to_json(diff),
      }
    }
  }
  result.stringify()
}
