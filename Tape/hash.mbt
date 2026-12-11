///|
/// FNV-1a 32-bit — framebuffer hash every replay and golden uses.
/// Returns 8 lowercase hex digits (zero-padded).

///|
fn hex_digit(n : Int32) -> Char {
  if n < 10 {
    Char::from_int(0x30 + n)
  } else {
    Char::from_int(0x61 + (n - 10))
  }
}

///|
pub fn fnv1a(bytes : Bytes) -> String {
  let mut h : UInt32 = 0x811c9dc5U
  for i in 0..<bytes.length() {
    h = h ^ bytes[i].to_int().reinterpret_as_uint()
    // imul 0x01000193
    h = (h.reinterpret_as_int() * 0x01000193).reinterpret_as_uint()
  }
  let v = h.reinterpret_as_int()
  // >>> 0 then padStart(8, "0")
  let u = v.reinterpret_as_uint()
  let mut out = ""
  for shift in [28, 24, 20, 16, 12, 8, 4, 0] {
    let nibble = ((u >> shift) & 0xfU).reinterpret_as_int()
    out = out + hex_digit(nibble).to_string()
  }
  out
}
