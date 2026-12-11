///|
/// Tape contact tuple ↔ float contact word.

///|
/// `[id, x, y]` or `[id, x, y, 1]` (cancel).
pub fn tape_contact(word : Double) -> Array[Double] {
  let c = decode_contact(word)
  if c.cancel {
    [c.id.to_double(), c.x, c.y, 1.0]
  } else {
    [c.id.to_double(), c.x, c.y]
  }
}

///|
pub fn contact_word(contact : Array[Double]) -> Double {
  let cancel = contact.length() > 3 && contact[3] == 1.0
  pack_touch_float(contact[0], contact[1], contact[2], cancel)
}
