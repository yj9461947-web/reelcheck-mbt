///|
#export_name("report_plan")
pub fn report_plan(text : String) -> String {
  @reelcheck.report_plan(text)
}

///|
#export_name("report_prefix")
pub fn report_prefix(
  bytes : Bytes,
  width : Int32,
  height : Int32,
  depth : Int32,
  color : Int32,
  interlace : Int32,
) -> String {
  @reelcheck.report_prefix(bytes, width, height, depth, color, interlace)
}
