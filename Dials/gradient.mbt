///|
/// CSS gradient model for color dials that allow fills: \`linear-gradient\`,
/// \`radial-gradient\` and \`conic-gradient\` with color stops at 0..1.

///|
#derive(Eq, Debug)
pub(all) enum DialGradientKind {
  Linear
  Radial
  Conic
}

///|
pub fn DialGradientKind::id(self : DialGradientKind) -> String {
  match self {
    Linear => "linear"
    Radial => "radial"
    Conic => "conic"
  }
}

///|
pub fn DialGradientKind::from_id(id : String) -> DialGradientKind? {
  match id {
    "linear" => Some(Linear)
    "radial" => Some(Radial)
    "conic" | "angular" => Some(Conic)
    _ => None
  }
}

///|
#derive(Eq, Debug)
pub(all) struct DialGradientStop {
  color : String
  position : Double
}

///|
/// \`angle\` is in degrees (linear direction / conic start); \`cx\`/\`cy\` is the
/// radial/conic center in 0..1.
#derive(Eq, Debug)
pub(all) struct DialGradient {
  kind : DialGradientKind
  angle : Double
  cx : Double
  cy : Double
  stops : Array[DialGradientStop]
}

///|
pub fn is_css_gradient(value : String) -> Bool {
  parse_css_gradient(value) is Some(_)
}

///|
/// Split on commas that are not inside parentheses.
fn split_top_level(s : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  let mut depth = 0
  for ch in s {
    match ch {
      '(' => {
        depth += 1
        buf.write_char(ch)
      }
      ')' => {
        depth -= 1
        buf.write_char(ch)
      }
      ',' if depth == 0 => {
        out.push(buf.to_string().trim().to_owned())
        buf.reset()
      }
      _ => buf.write_char(ch)
    }
  }
  let last = buf.to_string().trim().to_owned()
  if last != "" {
    out.push(last)
  }
  out
}

///|
/// Split on whitespace that is not inside parentheses.
fn split_words(s : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  let mut depth = 0
  for ch in s {
    match ch {
      '(' => {
        depth += 1
        buf.write_char(ch)
      }
      ')' => {
        depth -= 1
        buf.write_char(ch)
      }
      ' ' | '\t' | '\n' if depth == 0 => {
        let t = buf.to_string()
        if t != "" {
          out.push(t)
        }
        buf.reset()
      }
      _ => buf.write_char(ch)
    }
  }
  let t = buf.to_string()
  if t != "" {
    out.push(t)
  }
  out
}

///|
fn keyword_pos(w : String, horizontal : Bool) -> Double? {
  match w {
    "left" if horizontal => Some(0.0)
    "right" if horizontal => Some(1.0)
    "top" if !horizontal => Some(0.0)
    "bottom" if !horizontal => Some(1.0)
    "center" => Some(0.5)
    _ => if w.has_suffix("%") { css_number(w, percent=1.0) } else { None }
  }
}

///|
/// \`at X Y\` center from the words following \`at\`.
fn parse_center(words : ArrayView[String]) -> (Double, Double) {
  match words.length() {
    0 => (0.5, 0.5)
    1 =>
      match words[0] {
        "top" | "bottom" => (0.5, keyword_pos(words[0], false).unwrap_or(0.5))
        w => (keyword_pos(w, true).unwrap_or(0.5), 0.5)
      }
    _ => {
      let (a, b) = (words[0], words[1])
      if a == "top" || a == "bottom" {
        (
          keyword_pos(b, true).unwrap_or(0.5),
          keyword_pos(a, false).unwrap_or(0.5),
        )
      } else {
        (
          keyword_pos(a, true).unwrap_or(0.5),
          keyword_pos(b, false).unwrap_or(0.5),
        )
      }
    }
  }
}

///|
fn direction_angle(words : ArrayView[String]) -> Double? {
  let has = fn(k : String) { words.iter().any(fn(w) { w == k }) }
  let top = has("top")
  let bottom = has("bottom")
  let left = has("left")
  let right = has("right")
  match (top, bottom, left, right) {
    (true, false, false, false) => Some(0.0)
    (true, false, false, true) => Some(45.0)
    (false, false, false, true) => Some(90.0)
    (false, true, false, true) => Some(135.0)
    (false, true, false, false) => Some(180.0)
    (false, true, true, false) => Some(225.0)
    (false, false, true, false) => Some(270.0)
    (true, false, true, false) => Some(315.0)
    _ => None
  }
}

///|
/// Parse a color stop \`color [pos]\`; \`pos\` is % (or deg for conic).
fn parse_stop(raw : String, conic : Bool) -> (String, Double?)? {
  let words = split_words(raw)
  if words.length() == 0 {
    return None
  }
  let color = words[0]
  if !is_css_color(color) {
    return None
  }
  let pos = if words.length() >= 2 {
    let w = words[1]
    if w.has_suffix("%") {
      css_number(w, percent=1.0)
    } else if conic {
      match css_number(w) {
        Some(d) => Some(d / 360.0)
        None => None
      }
    } else {
      None
    }
  } else {
    None
  }
  Some((color, pos))
}

///|
/// Fill missing stop positions: first 0, last 1, gaps evenly spaced.
fn resolve_positions(raw : Array[(String, Double?)]) -> Array[DialGradientStop] {
  let n = raw.length()
  let pos : Array[Double?] = raw.map(fn(s) { s.1 })
  if n > 0 && pos[0] is None {
    pos[0] = Some(0.0)
  }
  if n > 1 && pos[n - 1] is None {
    pos[n - 1] = Some(1.0)
  }
  let mut i = 0
  while i < n {
    if pos[i] is None {
      let start = i - 1
      let mut end = i
      while end < n && pos[end] is None {
        end += 1
      }
      let a = pos[start].unwrap_or(0.0)
      let b = pos[end].unwrap_or(1.0)
      let span = (end - start).to_double()
      for k in (start + 1)..<end {
        pos[k] = Some(a + (b - a) * (k - start).to_double() / span)
      }
      i = end
    } else {
      i += 1
    }
  }
  let out : Array[DialGradientStop] = []
  for k in 0..<n {
    let p = pos[k].unwrap_or(0.0)
    out.push({ color: raw[k].0, position: clamp01(p), })
  }
  out
}

///|
/// Parse a CSS gradient string.
pub fn parse_css_gradient(value : String) -> DialGradient? {
  let v = value.trim().to_owned().to_lower()
  let (kind, prefix) = if v.has_prefix("linear-gradient(") {
    (Linear, "linear-gradient(")
  } else if v.has_prefix("radial-gradient(") {
    (Radial, "radial-gradient(")
  } else if v.has_prefix("conic-gradient(") {
    (Conic, "conic-gradient(")
  } else {
    return None
  }
  guard v.has_suffix(")") else { return None }
  let inner = v
    .clamped_view(start=prefix.length(), end=v.length() - 1)
    .to_owned()
  let parts = split_top_level(inner)
  if parts.length() == 0 {
    return None
  }
  let mut angle = match kind {
    Linear => 180.0
    _ => 0.0
  }
  let mut cx = 0.5
  let mut cy = 0.5
  let mut first_stop = 0
  let head = split_words(parts[0])
  let head_is_stop = head.length() > 0 && is_css_color(head[0])
  if !head_is_stop {
    first_stop = 1
    match kind {
      Linear =>
        if head.length() > 0 && head[0] == "to" {
          match direction_angle(head[1:]) {
            Some(a) => angle = a
            None => return None
          }
        } else {
          match css_number(head.get(0).unwrap_or("")) {
            Some(a) => angle = a
            None => return None
          }
        }
      Radial =>
        for i, w in head {
          if w == "at" {
            let (x, y) = parse_center(head[i + 1:])
            cx = x
            cy = y
            break
          }
        }
      Conic => {
        let mut i = 0
        while i < head.length() {
          if head[i] == "from" && i + 1 < head.length() {
            angle = css_number(head[i + 1]).unwrap_or(0.0)
            i += 2
          } else if head[i] == "at" {
            let (x, y) = parse_center(head[i + 1:])
            cx = x
            cy = y
            break
          } else {
            i += 1
          }
        }
      }
    }
  }
  let raw : Array[(String, Double?)] = []
  for k in first_stop..<parts.length() {
    match parse_stop(parts[k], kind == Conic) {
      Some(s) => raw.push(s)
      None => return None
    }
  }
  if raw.length() < 2 {
    return None
  }
  Some({ kind, angle, cx, cy, stops: resolve_positions(raw), })
}

///|
fn pct(v : Double) -> String {
  fmt_decimal(v * 100.0, 1) + "%"
}

///|
/// Canonical CSS text (stops sorted by position).
pub fn DialGradient::to_css(self : DialGradient) -> String {
  let stops = self.stops.copy()
  stops.sort_by(fn(a, b) { a.position.compare(b.position) })
  let body = stops
    .map(fn(s) { s.color + " " + pct(s.position) })
    .iter()
    .join(", ")
  match self.kind {
    Linear => "linear-gradient(\{fmt_decimal(self.angle, 1)}deg, \{body})"
    Radial =>
      "radial-gradient(circle at \{pct(self.cx)} \{pct(self.cy)}, \{body})"
    Conic =>
      "conic-gradient(from \{fmt_decimal(self.angle, 1)}deg at \{pct(self.cx)} \{pct(self.cy)}, \{body})"
  }
}

///|
/// Interpolated sRGB color at \`t\` (0..1) along the stop ramp.
pub fn DialGradient::sample(
  self : DialGradient,
  t : Double,
) -> (Double, Double, Double, Double) {
  let stops = self.stops.copy()
  stops.sort_by(fn(a, b) { a.position.compare(b.position) })
  let rgba = fn(s : DialGradientStop) {
    parse_css_color(s.color).unwrap_or((0.0, 0.0, 0.0, 1.0))
  }
  if stops.length() == 0 {
    return (0.0, 0.0, 0.0, 0.0)
  }
  if t <= stops[0].position {
    return rgba(stops[0])
  }
  for i in 1..<stops.length() {
    let a = stops[i - 1]
    let b = stops[i]
    if t <= b.position {
      let span = b.position - a.position
      let f = if span <= 0.0 { 1.0 } else { (t - a.position) / span }
      let (ar, ag, ab, aa) = rgba(a)
      let (br, bg, bb, ba) = rgba(b)
      return (
        ar + (br - ar) * f,
        ag + (bg - ag) * f,
        ab + (bb - ab) * f,
        aa + (ba - aa) * f,
      )
    }
  }
  rgba(stops[stops.length() - 1])
}

///|
/// Solid color to a two-stop fade to transparent (the picker's default when a
/// solid fill switches to a gradient).
pub fn gradient_from_color(
  color : String,
  kind~ : DialGradientKind = Linear,
) -> DialGradient {
  let (r, g, b, _) = parse_css_color(color).unwrap_or((0.0, 0.0, 0.0, 1.0))
  {
    kind,
    angle: match kind {
      Linear => 180.0
      _ => 0.0
    },
    cx: 0.5,
    cy: 0.5,
    stops: [
      { color: format_css_color(r, g, b, 1.0, Hex), position: 0.0, },
      { color: format_css_color(r, g, b, 0.0, Hex), position: 1.0, },
    ],
  }
}
