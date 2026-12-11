///|
/// Memory `NodeFrames` — no hits, no boxes (Elements RPC smoke / headless).

///|
pub(all) struct MemoryNodeFrames {
  _pad : Int32
}

///|
pub fn MemoryNodeFrames::new() -> MemoryNodeFrames {
  { _pad: 0, }
}

///|
pub impl NodeFrames for MemoryNodeFrames with fn frame_of(_, _) {
  None
}

///|
pub impl NodeFrames for MemoryNodeFrames with fn hit_test(_, _, _) {
  0
}
