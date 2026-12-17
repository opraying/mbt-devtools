///|
/// Bezier paths for path dials, stored as SVG path data. Each node carries an
/// incoming (\`in_*\`) and outgoing (\`out_*\`) control point; straight
/// segments have handles on their endpoints.

///|
#derive(Eq, Debug)
pub(all) struct DialPathNode {
  x : Double
  y : Double
  in_x : Double
  in_y : Double
  out_x : Double
  out_y : Double
}

///|
pub fn DialPathNode::at(x : Double, y : Double) -> DialPathNode {
  { x, y, in_x: x, in_y: y, out_x: x, out_y: y, }
}

///|
#derive(Eq, Debug)
pub(all) struct DialPath {
  nodes : Array[DialPathNode]
  closed : Bool
}

///|
fn path_tokens(d : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  let flush = fn() {
    let t = buf.to_string()
    if t != "" {
      out.push(t)
    }
    buf.reset()
  }
  let mut prev = ' '
  for ch in d {
    if (ch >= 'a' && ch <= 'z' && ch != 'e') ||
      (ch >= 'A' && ch <= 'Z' && ch != 'E') {
      flush()
      out.push(ch.to_string())
    } else if ch == ' ' || ch == ',' || ch == '\n' || ch == '\t' {
      flush()
    } else if ch == '-' && prev != 'e' && prev != 'E' && buf.to_string() != "" {
      flush()
      buf.write_char(ch)
    } else {
      buf.write_char(ch)
    }
    prev = ch
  }
  flush()
  out
}

///|
/// Parse SVG path data using M/L/H/V/C/Z (absolute and relative).
pub fn parse_svg_path(d : String) -> DialPath? {
  let toks = path_tokens(d)
  let nodes : Array[DialPathNode] = []
  let mut closed = false
  let mut i = 0
  let mut cmd = ' '
  let mut need_args = false
  let mut cx = 0.0
  let mut cy = 0.0
  let num = fn(k : Int32) -> Double? {
    if k >= toks.length() {
      return None
    }
    let n = @string.parse_double(toks[k]) catch { _ => return None }
    Some(n)
  }
  while i < toks.length() {
    let t = toks[i]
    let c0 = t.get_char(0).unwrap_or(' ')
    if t.length() == 1 && ((c0 >= 'a' && c0 <= 'z') || (c0 >= 'A' && c0 <= 'Z')) {
      if need_args {
        return None
      }
      match c0 {
        'M' | 'm' | 'L' | 'l' | 'H' | 'h' | 'V' | 'v' | 'C' | 'c' =>
          need_args = true
        'Z' | 'z' => closed = true
        _ => return None
      }
      cmd = c0
      i += 1
      continue
    }
    need_args = false
    let rel = cmd >= 'a' && cmd <= 'z'
    let ox = if rel { cx } else { 0.0 }
    let oy = if rel { cy } else { 0.0 }
    match cmd {
      'M' | 'm' | 'L' | 'l' => {
        guard (num(i), num(i + 1)) is (Some(x), Some(y)) else { return None }
        let px = ox + x
        let py = oy + y
        nodes.push(DialPathNode::at(px, py))
        cx = px
        cy = py
        i += 2
        if cmd == 'M' {
          cmd = 'L'
        } else if cmd == 'm' {
          cmd = 'l'
        }
      }
      'H' | 'h' => {
        guard num(i) is Some(x) else { return None }
        cx = ox + x
        nodes.push(DialPathNode::at(cx, cy))
        i += 1
      }
      'V' | 'v' => {
        guard num(i) is Some(y) else { return None }
        cy = oy + y
        nodes.push(DialPathNode::at(cx, cy))
        i += 1
      }
      'C' | 'c' => {
        guard (
            num(i),
            num(i + 1),
            num(i + 2),
            num(i + 3),
            num(i + 4),
            num(i + 5),
          )
          is (Some(x1), Some(y1), Some(x2), Some(y2), Some(x), Some(y)) else {
          return None
        }
        if nodes.length() == 0 {
          return None
        }
        let last = nodes.length() - 1
        nodes[last] = { ..nodes[last], out_x: ox + x1, out_y: oy + y1, }
        let px = ox + x
        let py = oy + y
        nodes.push({
          x: px,
          y: py,
          in_x: ox + x2,
          in_y: oy + y2,
          out_x: px,
          out_y: py,
        })
        cx = px
        cy = py
        i += 6
      }
      _ => return None
    }
  }
  // A closed path that returns to its start drops the duplicate end node and
  // keeps that node's incoming handle on the first node.
  if closed && nodes.length() > 2 {
    let first = nodes[0]
    let last = nodes[nodes.length() - 1]
    if (first.x - last.x).abs() < 1.0e-9 && (first.y - last.y).abs() < 1.0e-9 {
      ignore(nodes.pop())
      nodes[0] = { ..first, in_x: last.in_x, in_y: last.in_y, }
    }
  }
  if nodes.length() == 0 || need_args {
    None
  } else {
    Some({ nodes, closed, })
  }
}

///|
/// SVG path data: \`M\` then one cubic \`C\` per segment (\`Z\` when closed).
pub fn DialPath::to_svg(self : DialPath, digits~ : Int32 = 2) -> String {
  if self.nodes.length() == 0 {
    return ""
  }
  let f = fn(v : Double) { fmt_decimal(v, digits) }
  let n0 = self.nodes[0]
  let buf = StringBuilder()
  buf.write_string("M \{f(n0.x)} \{f(n0.y)}")
  let seg = fn(a : DialPathNode, b : DialPathNode) {
    buf.write_string(
      " C \{f(a.out_x)} \{f(a.out_y)} \{f(b.in_x)} \{f(b.in_y)} \{f(b.x)} \{f(b.y)}",
    )
  }
  for i in 1..<self.nodes.length() {
    seg(self.nodes[i - 1], self.nodes[i])
  }
  if self.closed && self.nodes.length() > 1 {
    seg(self.nodes[self.nodes.length() - 1], n0)
    buf.write_string(" Z")
  }
  buf.to_string()
}

///|
fn cubic(a : Double, b : Double, c : Double, d : Double, t : Double) -> Double {
  let u = 1.0 - t
  u * u * u * a + 3.0 * u * u * t * b + 3.0 * u * t * t * c + t * t * t * d
}

///|
pub fn DialPath::segment_count(self : DialPath) -> Int32 {
  let n = self.nodes.length()
  if n < 2 {
    0
  } else if self.closed {
    n
  } else {
    n - 1
  }
}

///|
/// Point at \`t\` (0..1), spread evenly over segments.
pub fn DialPath::point_at(self : DialPath, t : Double) -> (Double, Double) {
  let segs = self.segment_count()
  if segs == 0 {
    return match self.nodes.get(0) {
      Some(n) => (n.x, n.y)
      None => (0.0, 0.0)
    }
  }
  let tt = clamp01(t) * segs.to_double()
  let k = tt.floor().to_int().min(segs - 1)
  let frac = tt - k.to_double()
  let a = self.nodes[k]
  let b = self.nodes[(k + 1) % self.nodes.length()]
  (
    cubic(a.x, a.out_x, b.in_x, b.x, frac),
    cubic(a.y, a.out_y, b.in_y, b.y, frac),
  )
}

///|
/// Polyline approximation (\`per_segment\` samples per segment) for drawing.
pub fn DialPath::flatten(
  self : DialPath,
  per_segment~ : Int32 = 16,
) -> Array[(Double, Double)] {
  let out : Array[(Double, Double)] = []
  let segs = self.segment_count()
  if segs == 0 {
    match self.nodes.get(0) {
      Some(n) => out.push((n.x, n.y))
      None => ()
    }
    return out
  }
  for k in 0..<segs {
    let a = self.nodes[k]
    let b = self.nodes[(k + 1) % self.nodes.length()]
    let start = if k == 0 { 0 } else { 1 }
    for s in start..<=per_segment {
      let t = s.to_double() / per_segment.to_double()
      out.push(
        (
          cubic(a.x, a.out_x, b.in_x, b.x, t),
          cubic(a.y, a.out_y, b.in_y, b.y, t),
        ),
      )
    }
  }
  out
}
