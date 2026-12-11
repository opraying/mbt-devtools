///|
/// Expand sparse tape tracks into per-frame arrays.
/// Mirrors the `expandTape*` behavior.

///|
/// Minimal tape shape for expansion (`frames` required; tracks optional).
pub(all) struct TapeTracks {
  frames : Int32
  /// Sparse `[frame, contacts]` where contacts are tape tuples.
  touch : Array[(Int32, Array[Array[Double]])]?
  /// Sparse `[frame, surfaces]`.
  touch_surfaces : Array[(Int32, Array[Int32])]?
}

///|
pub fn tape_tracks_frame_count(tape : TapeTracks) -> Int32 {
  tape.frames
}

///|
/// One contact-word array (float words) or absent per frame.
pub fn expand_tape_touch(tape : TapeTracks) -> Array[Array[Double]?] {
  let total = tape_tracks_frame_count(tape)
  let out : Array[Array[Double]?] = Array::make(total, None)
  match tape.touch {
    None => ()
    Some(samples) =>
      for sample in samples {
        let (frame, contacts) = sample
        if frame >= 0 && frame < total {
          let words : Array[Double] = []
          for c in contacts {
            words.push(contact_word(c))
          }
          out[frame] = Some(words)
        }
      }
  }
  out
}

///|
pub fn expand_tape_touch_surfaces(tape : TapeTracks) -> Array[Array[Int32]?] {
  let total = tape_tracks_frame_count(tape)
  let out : Array[Array[Int32]?] = Array::make(total, None)
  match tape.touch_surfaces {
    None => ()
    Some(samples) =>
      for sample in samples {
        let (frame, surfaces) = sample
        if frame >= 0 && frame < total {
          out[frame] = Some(surfaces)
        }
      }
  }
  out
}
