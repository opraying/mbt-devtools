///|
/// Elements highlight / pick overlay — product hosts draw on native Views /
/// DOM / GTK. Guest `ElementsGroup.Highlight` and HUD Inspect Element land
/// here. Not syntax highlighting.

///|
#derive(Eq, Debug)
pub(all) struct InspectRect {
  x : Double
  y : Double
  w : Double
  h : Double
}

///|
pub(open) trait InspectOverlay {
  /// Store highlight target + optional resolved frame (`None` clears paint).
  fn set_highlight(Self, node_id : Int32, rect : InspectRect?) -> Unit
  fn last_rect(Self) -> InspectRect?
  fn node_id(Self) -> Int32
  fn clear(Self) -> Unit
  fn set_pick_mode(Self, enabled : Bool) -> Unit
  fn pick_mode(Self) -> Bool
}

///|
/// Memory stand-in (no native chrome). Used by linux/ios/android/web/windows
/// until each paints a platform outline.
pub(all) struct MemoryInspectOverlay {
  mut node_id : Int32
  mut rect : InspectRect?
  mut pick : Bool
}

///|
pub fn MemoryInspectOverlay::new() -> MemoryInspectOverlay {
  { node_id: 0, rect: None, pick: false, }
}

///|
pub impl InspectOverlay for MemoryInspectOverlay with fn set_highlight(
  self,
  node_id,
  rect,
) {
  self.node_id = node_id
  if node_id == 0 {
    self.rect = None
  } else {
    self.rect = rect
  }
}

///|
pub impl InspectOverlay for MemoryInspectOverlay with fn last_rect(self) {
  self.rect
}

///|
pub impl InspectOverlay for MemoryInspectOverlay with fn node_id(self) {
  self.node_id
}

///|
pub impl InspectOverlay for MemoryInspectOverlay with fn clear(self) {
  self.node_id = 0
  self.rect = None
}

///|
pub impl InspectOverlay for MemoryInspectOverlay with fn set_pick_mode(
  self,
  enabled,
) {
  self.pick = enabled
}

///|
pub impl InspectOverlay for MemoryInspectOverlay with fn pick_mode(self) {
  self.pick
}
