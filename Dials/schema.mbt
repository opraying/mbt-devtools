///|
/// Portable dial schema helpers: label formatting, range/step inference,
/// hex color detection, gradient-stop encoding, wire kind mapping, and slider clamping.

///|
pub const DEFAULT_MAX_COLOR_STOPS : Int32 = 8

///|
fn is_ascii_upper(ch : Char) -> Bool {
  ch >= 'A' && ch <= 'Z'
}

///|
fn to_ascii_upper(ch : Char) -> Char {
  if ch >= 'a' && ch <= 'z' {
    (ch.to_int() - 32).unsafe_to_char()
  } else {
    ch
  }
}

///|
fn is_hex_digit(ch : Char) -> Bool {
  (ch >= '0' && ch <= '9') ||
  (ch >= 'A' && ch <= 'F') ||
  (ch >= 'a' && ch <= 'f')
}

///|
/// Convert `camelCase` dial key to spaced title-case label (parity with `formatLabel`).
pub fn format_label(key : String) -> String {
  let buf = StringBuilder()
  let mut idx = 0
  for ch in key {
    if is_ascii_upper(ch) {
      buf.write_char(' ')
      buf.write_char(ch)
    } else if idx == 0 {
      buf.write_char(to_ascii_upper(ch))
    } else {
      buf.write_char(ch)
    }
    idx += 1
  }
  buf.to_string().trim().to_owned()
}

///|
pub fn infer_step(min : Double, max : Double) -> Double {
  let range = max - min
  if range <= 1.0 {
    0.01
  } else if range <= 10.0 {
    0.1
  } else if range <= 100.0 {
    1.0
  } else {
    10.0
  }
}

///|
pub fn infer_range(value : Double) -> (Double, Double, Double) {
  if value >= 0.0 && value <= 1.0 {
    (0.0, 1.0, 0.01)
  } else if value >= 0.0 && value <= 10.0 {
    let max = if value * 3.0 != 0.0 { value * 3.0 } else { 10.0 }
    (0.0, max, 0.1)
  } else if value >= 0.0 && value <= 100.0 {
    let max = if value * 3.0 != 0.0 { value * 3.0 } else { 100.0 }
    (0.0, max, 1.0)
  } else if value >= 0.0 {
    let max = if value * 3.0 != 0.0 { value * 3.0 } else { 1000.0 }
    (0.0, max, 10.0)
  } else {
    (value * 3.0, -value * 3.0, 1.0)
  }
}

///|
pub fn is_hex_color(value : String) -> Bool {
  let len = value.length()
  if len != 4 && len != 7 && len != 9 {
    return false
  }
  let mut first = true
  for ch in value {
    if first {
      if ch != '#' {
        return false
      }
      first = false
    } else if !is_hex_digit(ch) {
      return false
    }
  }
  true
}

///|
pub fn parent_path(path : String) -> String? {
  let chars : Array[Char] = path.to_array()
  let mut i = chars.length() - 1
  while i >= 0 {
    if chars[i] == '.' {
      let buf = StringBuilder()
      for j in 0..<i {
        buf.write_char(chars[j])
      }
      return Some(buf.to_string())
    }
    i -= 1
  }
  None
}

///|
pub fn wire_kind(kind : String) -> String {
  match kind {
    "selection" | "shape3d" => "select"
    "spring" => "folder"
    "gradientStops" | "list" => "text"
    _ => kind
  }
}

///|
pub fn clamp_dial_number(
  value : Double,
  min_opt : Double?,
  max_opt : Double?,
  step_opt : Double?,
) -> Double? {
  if value.is_nan() || value.is_inf() {
    return None
  }
  let mut clamped = value
  match min_opt {
    Some(mn) if clamped < mn => clamped = mn
    _ => ()
  }
  match max_opt {
    Some(mx) if clamped > mx => clamped = mx
    _ => ()
  }
  match step_opt {
    Some(step) if step > 0.0 && !step.is_nan() && !step.is_inf() => {
      let origin = match min_opt {
        Some(mn) if !mn.is_nan() && !mn.is_inf() => mn
        _ => 0.0
      }
      Some(origin + ((clamped - origin) / step).round() * step)
    }
    _ => Some(clamped)
  }
}

///|
#derive(Eq, Debug)
pub(all) struct DialColorStop {
  color : String
  position : Double
}

///|
pub fn encode_gradient_stops(stops : Array[DialColorStop]?) -> String {
  match stops {
    None => "null"
    Some(list) if list.length() == 0 => "null"
    Some(list) => {
      let arr = list.map(fn(s) {
        Json::object(
          Map([
            ("color", Json::string(s.color)),
            ("position", Json::number(s.position)),
          ]),
        )
      })
      Json::array(arr).stringify()
    }
  }
}

///|
pub fn decode_gradient_stops(
  raw : String,
) -> Result[Array[DialColorStop]?, Unit] {
  let trimmed = raw.trim().to_owned()
  if trimmed == "" || trimmed == "null" {
    return Ok(None)
  }
  let parsed : Result[Json, @json.ParseError] = Ok(@json.parse(trimmed)) catch {
    err => Err(err)
  }
  match parsed {
    Err(_) => Err(())
    Ok(Array(items)) => {
      let out : Array[DialColorStop] = []
      for item in items {
        match item {
          Object(map) =>
            match (map.get("color"), map.get("position")) {
              (Some(String(c)), Some(Number(pos, ..))) if !pos.is_nan() &&
                !pos.is_inf() => {
                let clamped = if pos < 0.0 {
                  0.0
                } else if pos > 1.0 {
                  1.0
                } else {
                  pos
                }
                out.push({ color: c, position: clamped, })
              }
              _ => ()
            }
          _ => ()
        }
      }
      if out.length() == 0 {
        Ok(None)
      } else {
        Ok(Some(out))
      }
    }
    Ok(_) => Ok(None)
  }
}

///|
/// Number of fractional digits implied by a slider step (`0.05` -> 2, `1` -> 0).
pub fn step_decimals(step : Double) -> Int32 {
  if step.is_nan() || step.is_inf() || step <= 0.0 {
    return 2
  }
  let mut s = step
  let mut d = 0
  while d < 8 &&
        (s - s.round()).abs() > 0.000000001 * (if s > 1.0 { s } else { 1.0 }) {
    s = s * 10.0
    d += 1
  }
  d
}

///|
fn pow10(d : Int32) -> Double {
  let mut p = 1.0
  for _ in 0..<d {
    p = p * 10.0
  }
  p
}

///|
pub fn round_to_decimals(value : Double, decimals : Int32) -> Double {
  if value.is_nan() || value.is_inf() {
    return value
  }
  let p = pow10(decimals)
  (value * p).round() / p
}

///|
/// Fixed-point rendering of a slider value using the step's precision.
pub fn format_dial_number(value : Double, step : Double) -> String {
  if value.is_nan() {
    return "NaN"
  }
  if value.is_inf() {
    return if value > 0.0 { "∞" } else { "-∞" }
  }
  let d = step_decimals(step)
  let neg = value < 0.0
  let scaled = ((if neg { -value } else { value }) * pow10(d))
    .round()
    .to_int64()
  let scale = pow10(d).to_int64()
  let int_part = scaled / scale
  let frac = scaled % scale
  let buf = StringBuilder()
  if neg && scaled != 0L {
    buf.write_char('-')
  }
  buf.write_string(int_part.to_string())
  if d > 0 {
    buf.write_char('.')
    let digits = frac.to_string()
    for _ in 0..<(d - digits.length()) {
      buf.write_char('0')
    }
    buf.write_string(digits)
  }
  buf.to_string()
}

///|
fn hex_nibble(ch : Char) -> Int32 {
  if ch >= '0' && ch <= '9' {
    ch.to_int() - '0'.to_int()
  } else if ch >= 'a' && ch <= 'f' {
    ch.to_int() - 'a'.to_int() + 10
  } else if ch >= 'A' && ch <= 'F' {
    ch.to_int() - 'A'.to_int() + 10
  } else {
    0
  }
}

///|
/// Parse `#rgb`, `#rrggbb`, or `#rrggbbaa` into normalized `(r, g, b, a)` in 0..1.
pub fn parse_hex_color(value : String) -> (Double, Double, Double, Double)? {
  if !is_hex_color(value) {
    return None
  }
  let cs : Array[Char] = value.to_array()
  if cs.length() == 4 {
    let r = hex_nibble(cs[1]) * 17
    let g = hex_nibble(cs[2]) * 17
    let b = hex_nibble(cs[3]) * 17
    return Some(
      (r.to_double() / 255.0, g.to_double() / 255.0, b.to_double() / 255.0, 1.0),
    )
  }
  let byte = fn(i : Int32) -> Double {
    (hex_nibble(cs[i]) * 16 + hex_nibble(cs[i + 1])).to_double() / 255.0
  }
  let a = if cs.length() == 9 { byte(7) } else { 1.0 }
  Some((byte(1), byte(3), byte(5), a))
}

///|
/// Inverse of `parse_hex_color` (alpha is emitted only when below 1).
pub fn format_hex_color(
  r : Double,
  g : Double,
  b : Double,
  a? : Double,
) -> String {
  let digits = "0123456789abcdef".to_array()
  let buf = StringBuilder()
  buf.write_char('#')
  let put = fn(v : Double) {
    let c = if v.is_nan() {
      0.0
    } else if v < 0.0 {
      0.0
    } else if v > 1.0 {
      1.0
    } else {
      v
    }
    let n = (c * 255.0).round().to_int()
    buf.write_char(digits[n / 16])
    buf.write_char(digits[n % 16])
  }
  put(r)
  put(g)
  put(b)
  match a {
    Some(alpha) if alpha < 1.0 => put(alpha)
    _ => ()
  }
  buf.to_string()
}
