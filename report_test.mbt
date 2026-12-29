///|
fn status_for(text : String) -> Int32 raise {
  let v = @json.parse(@reelcheck.report_plan(text))
  match v {
    { "status": Number(n, ..), .. } => n.to_int()
    _ => -1
  }
}

///|
test "unknown, duplicate, absent and incorrectly typed fields are invalid" {
  for
    invalid in [
      "not a manifest", "{\"first\":1,\"first\":1,\"last\":3,\"shots\":[]}", "{\"first\":0,\"last\":3,\"shots\":[],\"fps\":24}",
      "{\"first\":0,\"last\":3}", "{\"first\":0.25,\"last\":3,\"shots\":[]}", "{\"first\":2147483648,\"last\":3,\"shots\":[]}",
      "{\"first\":0,\"last\":3,\"shots\":null}", "{\"first\":1,\"last\":3,\"shots\":[{}]}",
    ] {
    assert_eq(status_for(invalid), 2)
  }
}

///|
test "one plan can be clean, incomplete or structurally invalid" {
  let pre = "{\"first\":1,\"last\":3,\"shots\":[{\"id\":\"A\",\"local_first\":1,\"local_last\":3,\"edit_in\":1,\"frames\":"
  let end = "}]}"
  assert_eq(status_for(pre + "[2,3,1]" + end), 0)
  assert_eq(status_for(pre + "[2,2,1]" + end), 1)
  assert_eq(status_for(pre + "[1,2,3.5]" + end), 2)
}
