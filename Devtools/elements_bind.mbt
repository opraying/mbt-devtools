///|
/// Bind Elements Highlight / SetPickMode to an inspect overlay + frame source.
/// Set from the product host before SchemaServe handles Elements tags.

///|
pub(open) trait NodeFrames {
  fn frame_of(Self, id : Int32) -> InspectRect?
  fn hit_test(Self, x : Double, y : Double) -> Int32
}

///|
struct ElementsBind {
  mut inspect : &InspectOverlay?
  mut frames : &NodeFrames?
}

///|
let elements_bind : ElementsBind = { inspect: None, frames: None, }

///|
pub fn bind_elements(inspect : &InspectOverlay, frames : &NodeFrames) -> Unit {
  elements_bind.inspect = Some(inspect)
  elements_bind.frames = Some(frames)
}

///|
pub fn unbind_elements() -> Unit {
  elements_bind.inspect = None
  elements_bind.frames = None
}

///|
/// Apply Elements.Highlight semantics. Returns painted rect when known.
pub fn elements_highlight(node_id : Int32) -> InspectRect? {
  match elements_bind.inspect {
    None => None
    Some(insp) => {
      if node_id == 0 {
        insp.clear()
        return None
      }
      let rect = match elements_bind.frames {
        None => None
        Some(f) => f.frame_of(node_id)
      }
      insp.set_highlight(node_id, rect)
      rect
    }
  }
}

///|
pub fn elements_set_pick_mode(enabled : Bool) -> Unit {
  match elements_bind.inspect {
    None => ()
    Some(insp) => insp.set_pick_mode(enabled)
  }
}
