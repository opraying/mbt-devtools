///|
/// CSS color parsing and formatting for color dials. Accepted inputs: hex
/// (3/4/6/8 digits), \`rgb()\`/\`rgba()\`, \`hsl()\`/\`hsla()\`, \`oklch()\`,
/// \`color(display-p3 ...)\` and \`transparent\`. Everything resolves to sRGB
/// components clamped to 0..1 (out-of-gamut colors are clipped).

///|
#derive(Eq, Debug)
pub(all) enum DialColorFormat {
  Hex
  Rgb
  Hsl
  Oklch
  P3
}

///|
pub fn DialColorFormat::id(self : DialColorFormat) -> String {
  match self {
    Hex => "hex"
    Rgb => "rgb"
    Hsl => "hsl"
    Oklch => "oklch"
    P3 => "p3"
  }
}

///|
pub fn DialColorFormat::label(self : DialColorFormat) -> String {
  match self {
    Hex => "Hex"
    Rgb => "RGB"
    Hsl => "HSL"
    Oklch => "OKLCH"
    P3 => "P3"
  }
}

///|
pub fn DialColorFormat::from_id(id : String) -> DialColorFormat? {
  match id.to_lower() {
    "hex" => Some(Hex)
    "rgb" | "rgba" => Some(Rgb)
    "hsl" | "hsla" => Some(Hsl)
    "oklch" => Some(Oklch)
    "p3" | "display-p3" => Some(P3)
    _ => None
  }
}

///|
pub fn color_formats() -> Array[DialColorFormat] {
  [Hex, Rgb, Hsl, Oklch, P3]
}

///|
/// Notation used by \`value\` (hex when unrecognized).
pub fn detect_color_format(value : String) -> DialColorFormat {
  let v = value.trim().to_owned().to_lower()
  if v.has_prefix("rgb") {
    Rgb
  } else if v.has_prefix("hsl") {
    Hsl
  } else if v.has_prefix("oklch") {
    Oklch
  } else if v.has_prefix("color(") {
    P3
  } else {
    Hex
  }
}

///|
fn clamp01(v : Double) -> Double {
  if v.is_nan() {
    0.0
  } else if v < 0.0 {
    0.0
  } else if v > 1.0 {
    1.0
  } else {
    v
  }
}

///|
/// Split the inside of \`name(...)\` into component tokens plus an optional
/// alpha token (after \`/\`, or the 4th comma-separated component).
fn css_func_args(value : String) -> (Array[String], String?)? {
  let v = value.trim().to_owned().to_lower()
  guard v.find("(") is Some(open) else { return None }
  guard v.has_suffix(")") else { return None }
  let inner = v.clamped_view(start=open + 1, end=v.length() - 1).to_owned()
  let comps : Array[String] = []
  let mut alpha : String? = None
  let mut after_slash = false
  let mut saw_comma = false
  let buf = StringBuilder()
  let flush = fn() {
    let t = buf.to_string()
    buf.reset()
    if t != "" {
      if after_slash {
        alpha = Some(t)
      } else {
        comps.push(t)
      }
    }
  }
  for ch in inner {
    match ch {
      ' ' | '\t' | '\n' => flush()
      ',' => {
        flush()
        saw_comma = true
      }
      '/' => {
        flush()
        after_slash = true
      }
      c => buf.write_char(c)
    }
  }
  flush()
  if alpha is None && saw_comma && comps.length() == 4 {
    alpha = comps.pop()
  }
  Some((comps, alpha))
}

///|
/// Parse a CSS number token. Percentages scale by \`percent\` (100% = percent);
/// angles (\`deg\`, \`turn\`, \`rad\`, \`grad\`) resolve to degrees.
fn css_number(tok : String, percent~ : Double = 1.0) -> Double? {
  let t = tok.trim().to_owned().to_lower()
  let (body, scale) = if t.has_suffix("%") {
    (t.clamped_view(end=t.length() - 1).to_owned(), percent / 100.0)
  } else if t.has_suffix("deg") {
    (t.clamped_view(end=t.length() - 3).to_owned(), 1.0)
  } else if t.has_suffix("grad") {
    (t.clamped_view(end=t.length() - 4).to_owned(), 0.9)
  } else if t.has_suffix("rad") {
    (t.clamped_view(end=t.length() - 3).to_owned(), 180.0 / @math.PI)
  } else if t.has_suffix("turn") {
    (t.clamped_view(end=t.length() - 4).to_owned(), 360.0)
  } else if t == "none" {
    ("0", 1.0)
  } else {
    (t, 1.0)
  }
  let n = @string.parse_double(body) catch { _ => return None }
  if n.is_nan() || n.is_inf() {
    None
  } else {
    Some(n * scale)
  }
}

///|
fn css_alpha(tok : String?) -> Double? {
  match tok {
    None => Some(1.0)
    Some(t) =>
      match css_number(t, percent=1.0) {
        Some(a) => Some(clamp01(a))
        None => None
      }
  }
}

///|
fn srgb_to_linear(c : Double) -> Double {
  let a = c.abs()
  let v = if a <= 0.04045 {
    a / 12.92
  } else {
    @math.pow((a + 0.055) / 1.055, 2.4)
  }
  if c < 0.0 {
    -v
  } else {
    v
  }
}

///|
fn linear_to_srgb(c : Double) -> Double {
  let a = c.abs()
  let v = if a <= 0.0031308 {
    a * 12.92
  } else {
    1.055 * @math.pow(a, 1.0 / 2.4) - 0.055
  }
  if c < 0.0 {
    -v
  } else {
    v
  }
}

///|
fn cbrt(x : Double) -> Double {
  if x < 0.0 {
    -@math.pow(-x, 1.0 / 3.0)
  } else {
    @math.pow(x, 1.0 / 3.0)
  }
}

///|
fn hue_to_rgb(p : Double, q : Double, t0 : Double) -> Double {
  let mut t = t0
  if t < 0.0 {
    t += 1.0
  }
  if t > 1.0 {
    t -= 1.0
  }
  if t < 1.0 / 6.0 {
    p + (q - p) * 6.0 * t
  } else if t < 0.5 {
    q
  } else if t < 2.0 / 3.0 {
    p + (q - p) * (2.0 / 3.0 - t) * 6.0
  } else {
    p
  }
}

///|
/// HSL (h in degrees, s/l in 0..1) to sRGB.
pub fn hsl_to_rgb(
  h : Double,
  s : Double,
  l : Double,
) -> (Double, Double, Double) {
  let hh = (h % 360.0 + 360.0) % 360.0 / 360.0
  let ss = clamp01(s)
  let ll = clamp01(l)
  if ss == 0.0 {
    return (ll, ll, ll)
  }
  let q = if ll < 0.5 { ll * (1.0 + ss) } else { ll + ss - ll * ss }
  let p = 2.0 * ll - q
  (
    hue_to_rgb(p, q, hh + 1.0 / 3.0),
    hue_to_rgb(p, q, hh),
    hue_to_rgb(p, q, hh - 1.0 / 3.0),
  )
}

///|
/// sRGB to HSL (h in degrees, s/l in 0..1).
pub fn rgb_to_hsl(
  r : Double,
  g : Double,
  b : Double,
) -> (Double, Double, Double) {
  let mx = r.max(g).max(b)
  let mn = r.min(g).min(b)
  let l = (mx + mn) / 2.0
  if mx == mn {
    return (0.0, 0.0, l)
  }
  let d = mx - mn
  let s = if l > 0.5 { d / (2.0 - mx - mn) } else { d / (mx + mn) }
  let h = if mx == r {
    (g - b) / d + (if g < b { 6.0 } else { 0.0 })
  } else if mx == g {
    (b - r) / d + 2.0
  } else {
    (r - g) / d + 4.0
  }
  (h * 60.0, s, l)
}

///|
/// OKLCH (L 0..1, chroma, hue degrees) to clipped sRGB.
pub fn oklch_to_rgb(
  l : Double,
  c : Double,
  h : Double,
) -> (Double, Double, Double) {
  let hr = h * @math.PI / 180.0
  let a = c * @math.cos(hr)
  let b = c * @math.sin(hr)
  let l_ = l + 0.3963377774 * a + 0.2158037573 * b
  let m_ = l - 0.1055613458 * a - 0.0638541728 * b
  let s_ = l - 0.0894841775 * a - 1.2914855480 * b
  let ll = l_ * l_ * l_
  let mm = m_ * m_ * m_
  let ss = s_ * s_ * s_
  let r = 4.0767416621 * ll - 3.3077115913 * mm + 0.2309699292 * ss
  let g = -1.2684380046 * ll + 2.6097574011 * mm - 0.3413193965 * ss
  let bl = -0.0041960863 * ll - 0.7034186147 * mm + 1.7076147010 * ss
  (
    clamp01(linear_to_srgb(r)),
    clamp01(linear_to_srgb(g)),
    clamp01(linear_to_srgb(bl)),
  )
}

///|
/// sRGB to OKLCH (L 0..1, chroma, hue degrees).
pub fn rgb_to_oklch(
  r : Double,
  g : Double,
  b : Double,
) -> (Double, Double, Double) {
  let lr = srgb_to_linear(r)
  let lg = srgb_to_linear(g)
  let lb = srgb_to_linear(b)
  let l = cbrt(0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb)
  let m = cbrt(0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb)
  let s = cbrt(0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb)
  let ok_l = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
  let ok_a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
  let ok_b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
  let c = (ok_a * ok_a + ok_b * ok_b).sqrt()
  let h = if c < 0.0001 {
    0.0
  } else {
    let deg = @math.atan2(ok_b, ok_a) * 180.0 / @math.PI
    if deg < 0.0 {
      deg + 360.0
    } else {
      deg
    }
  }
  (ok_l, c, h)
}

///|
/// Display-P3 components (0..1, gamma-encoded) to clipped sRGB.
pub fn p3_to_rgb(
  r : Double,
  g : Double,
  b : Double,
) -> (Double, Double, Double) {
  let lr = srgb_to_linear(r)
  let lg = srgb_to_linear(g)
  let lb = srgb_to_linear(b)
  let sr = 1.2249401 * lr - 0.2249404 * lg
  let sg = -0.0420569 * lr + 1.0420571 * lg
  let sb = -0.0196376 * lr - 0.0786361 * lg + 1.0982735 * lb
  (
    clamp01(linear_to_srgb(sr)),
    clamp01(linear_to_srgb(sg)),
    clamp01(linear_to_srgb(sb)),
  )
}

///|
/// sRGB to Display-P3 components (0..1, gamma-encoded).
pub fn rgb_to_p3(
  r : Double,
  g : Double,
  b : Double,
) -> (Double, Double, Double) {
  let lr = srgb_to_linear(r)
  let lg = srgb_to_linear(g)
  let lb = srgb_to_linear(b)
  let pr = 0.8224621 * lr + 0.1775380 * lg
  let pg = 0.0331941 * lr + 0.9668058 * lg
  let pb = 0.0170827 * lr + 0.0723974 * lg + 0.9105199 * lb
  (linear_to_srgb(pr), linear_to_srgb(pg), linear_to_srgb(pb))
}

///|
/// Parse any supported CSS color into normalized sRGB \`(r, g, b, a)\`.
pub fn parse_css_color(value : String) -> (Double, Double, Double, Double)? {
  let v = value.trim().to_owned().to_lower()
  if v == "transparent" {
    return Some((0.0, 0.0, 0.0, 0.0))
  }
  if v.has_prefix("#") {
    return parse_hex_color(v)
  }
  guard css_func_args(v) is Some((comps, alpha_tok)) else { return None }
  guard css_alpha(alpha_tok) is Some(a) else { return None }
  if v.has_prefix("rgb") {
    guard comps.length() == 3 else { return None }
    let ch = fn(t : String) -> Double? {
      match css_number(t, percent=255.0) {
        Some(n) => Some(clamp01(n / 255.0))
        None => None
      }
    }
    match (ch(comps[0]), ch(comps[1]), ch(comps[2])) {
      (Some(r), Some(g), Some(b)) => Some((r, g, b, a))
      _ => None
    }
  } else if v.has_prefix("hsl") {
    guard comps.length() == 3 else { return None }
    match
      (
        css_number(comps[0]),
        css_number(comps[1], percent=1.0),
        css_number(comps[2], percent=1.0),
      ) {
      (Some(h), Some(s), Some(l)) => {
        // bare numbers for s/l are treated as percentages (CSS level 4)
        let s1 = if comps[1].has_suffix("%") { s } else { s / 100.0 }
        let l1 = if comps[2].has_suffix("%") { l } else { l / 100.0 }
        let (r, g, b) = hsl_to_rgb(h, s1, l1)
        Some((r, g, b, a))
      }
      _ => None
    }
  } else if v.has_prefix("oklch") {
    guard comps.length() == 3 else { return None }
    match
      (
        css_number(comps[0], percent=1.0),
        css_number(comps[1], percent=0.4),
        css_number(comps[2]),
      ) {
      (Some(l), Some(c), Some(h)) => {
        let (r, g, b) = oklch_to_rgb(l, c, h)
        Some((r, g, b, a))
      }
      _ => None
    }
  } else if v.has_prefix("color(") {
    guard comps.length() == 4 && comps[0] == "display-p3" else { return None }
    match
      (
        css_number(comps[1], percent=1.0),
        css_number(comps[2], percent=1.0),
        css_number(comps[3], percent=1.0),
      ) {
      (Some(r), Some(g), Some(b)) => {
        let (sr, sg, sb) = p3_to_rgb(r, g, b)
        Some((sr, sg, sb, a))
      }
      _ => None
    }
  } else {
    None
  }
}

///|
pub fn is_css_color(value : String) -> Bool {
  parse_css_color(value) is Some(_)
}

///|
/// Compact decimal rendering: at most \`digits\` fractional digits, trailing
/// zeros trimmed.
pub fn fmt_decimal(v : Double, digits : Int32) -> String {
  let mut scale = 1.0
  for _ in 0..<digits {
    scale = scale * 10.0
  }
  let r = (v * scale).round() / scale
  let neg = r < 0.0
  let whole = r.abs().floor()
  let frac_n = ((r.abs() - whole) * scale).round().to_int64()
  let head = whole.to_int64().to_string()
  let sign = if neg && (whole > 0.0 || frac_n > 0L) { "-" } else { "" }
  if frac_n == 0L || digits == 0 {
    return sign + head
  }
  let mut frac = frac_n.to_string()
  while frac.length() < digits {
    frac = "0" + frac
  }
  while frac.has_suffix("0") {
    frac = frac.clamped_view(end=frac.length() - 1).to_owned()
  }
  sign + head + "." + frac
}

///|
fn alpha_suffix(a : Double) -> String {
  if a >= 0.9995 {
    ""
  } else {
    " / " + fmt_decimal(a, 3)
  }
}

///|
/// Render normalized sRGB \`(r, g, b, a)\` in \`format\`.
pub fn format_css_color(
  r : Double,
  g : Double,
  b : Double,
  a : Double,
  format : DialColorFormat,
) -> String {
  match format {
    Hex =>
      if a >= 0.9995 {
        format_hex_color(r, g, b)
      } else {
        format_hex_color(r, g, b, a~)
      }
    Rgb => {
      let c = fn(v : Double) {
        (clamp01(v) * 255.0).round().to_int().to_string()
      }
      "rgb(\{c(r)} \{c(g)} \{c(b)}\{alpha_suffix(a)})"
    }
    Hsl => {
      let (h, s, l) = rgb_to_hsl(clamp01(r), clamp01(g), clamp01(b))
      "hsl(\{fmt_decimal(h, 1)} \{fmt_decimal(s * 100.0, 1)}% \{fmt_decimal(l * 100.0, 1)}%\{alpha_suffix(a)})"
    }
    Oklch => {
      let (l, c, h) = rgb_to_oklch(clamp01(r), clamp01(g), clamp01(b))
      "oklch(\{fmt_decimal(l, 3)} \{fmt_decimal(c, 3)} \{fmt_decimal(h, 1)}\{alpha_suffix(a)})"
    }
    P3 => {
      let (pr, pg, pb) = rgb_to_p3(clamp01(r), clamp01(g), clamp01(b))
      "color(display-p3 \{fmt_decimal(pr, 4)} \{fmt_decimal(pg, 4)} \{fmt_decimal(pb, 4)}\{alpha_suffix(a)})"
    }
  }
}

///|
/// Re-express a CSS color in another notation (\`None\` when unparseable).
pub fn convert_css_color(value : String, format : DialColorFormat) -> String? {
  match parse_css_color(value) {
    Some((r, g, b, a)) => Some(format_css_color(r, g, b, a, format))
    None => None
  }
}
