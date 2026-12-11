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
