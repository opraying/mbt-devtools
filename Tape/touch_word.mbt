///|
/// Portable touch contact bit/float word packing/unpacking for deterministic tapes.

///|
/// One decoded contact word.
#derive(Eq, Debug)
pub(all) struct TouchContact {
  id : Int32
  x : Double
  y : Double
  cancel : Bool
}

///|
const LEGACY_COORD_BITS : Int32 = 9

///|
const WIDE_COORD_BITS : Int32 = 10

///|
const CANCEL_MARKER : Int32 = 0x40000000

///|
/// Float contact word: marker bit 52, cancel bit 50, id (8 bits from 42),
/// y and x (21 bits each) in 1/128 px.
const FLOAT_MARKER : Double = 4503599627370496.0 // 2 ** 52

///|
const FLOAT_FIX : Double = 128.0

///|
const FLOAT_COORD : Double = 2097152.0 // 2 ** 21

///|
let float_max : Double = (FLOAT_COORD - 1.0) / FLOAT_FIX

///|
fn touch_mask(bits : Int32) -> Int32 {
  (1 << bits) - 1
}

///|
fn touch_trunc_i32(x : Double) -> Int32 {
  x.to_int()
}

///|
fn touch_word_i32(x : Double) -> Int32 {
  x.to_uint().reinterpret_as_int()
}

///|
fn touch_num_mod(a : Double, b : Double) -> Double {
  a - (a / b).floor() * b
}

///|
fn touch_clamp_coord(v : Double) -> Double {
  if v > 0.0 {
    if v < float_max {
      v
    } else {
      float_max
    }
  } else {
    0.0
  }
}

///|
/// Decode a float, wide (bit 31), or legacy packed touch contact word.
pub fn decode_contact(value : Double) -> TouchContact {
  if value >= FLOAT_MARKER {
    let mut n = value - FLOAT_MARKER
    let x = touch_num_mod(n, FLOAT_COORD) / FLOAT_FIX
    n = (n / FLOAT_COORD).floor()
    let y = touch_num_mod(n, FLOAT_COORD) / FLOAT_FIX
    n = (n / FLOAT_COORD).floor()
    return {
      id: touch_trunc_i32(touch_num_mod(n, 256.0)),
      x,
      y,
      cancel: touch_num_mod((n / 256.0).floor(), 2.0) == 1.0,
    }
  }
  let word = touch_word_i32(value)
  let wide = word < 0
  let bits = if wide { WIDE_COORD_BITS } else { LEGACY_COORD_BITS }
  let unsigned = word.reinterpret_as_uint()
  {
    id: (unsigned >> (bits * 2)).reinterpret_as_int() & 0xff,
    x: (word & touch_mask(bits)).to_double(),
    y: ((unsigned >> bits).reinterpret_as_int() & touch_mask(bits)).to_double(),
    cancel: (word & CANCEL_MARKER) != 0,
  }
}

///|
/// Encode a fractional logical px contact word (1/128 grid up to 16383 px).
pub fn pack_touch_float(
  id : Double,
  x : Double,
  y : Double,
  cancel : Bool,
) -> Double {
  let head = (if cancel { 256 } else { 0 }) + (touch_trunc_i32(id) & 255)
  FLOAT_MARKER +
  head.to_double() * FLOAT_COORD * FLOAT_COORD +
  (touch_clamp_coord(y) * FLOAT_FIX).round() * FLOAT_COORD +
  (touch_clamp_coord(x) * FLOAT_FIX).round()
}
