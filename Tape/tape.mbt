///|
/// Validated tape document (`Tape`).

///|
pub(all) struct Tape {
  app : String?
  frames : Int32
  touch : Array[(Int32, Array[Array[Double]])]?
  touch_surfaces : Array[(Int32, Array[Int32])]?
  /// `[frame, [[id, kind, value|text], …]]` — value is Number or String tag.
  widgets : Array[(Int32, Array[WidgetRow])]?
  catch_up : Array[(Int32, Int32)]?
  net : Array[(Int32, String)]?
  /// Raw io event arrays kept as Json for now (expand later).
  io : Array[(Int32, Json)]?
  host : Array[(Int32, Array[Json])]?
  env : Json?
  start_frame : Int32?
  origin : Json?
  bodies : Array[(Int32, String)]?
  io_bytes : Array[(Int32, String)]?
}

///|
#derive(Eq, Debug)
pub(all) enum WidgetValue {
  Num(Double)
  Text(String)
}

///|
pub(all) struct WidgetRow {
  id : Int32
  kind : Int32
  value : WidgetValue
}

///|
/// Expand helpers take the sparse subset.
pub fn Tape::tracks(self : Tape) -> TapeTracks {
  {
    frames: self.frames,
    touch: self.touch,
    touch_surfaces: self.touch_surfaces,
  }
}
