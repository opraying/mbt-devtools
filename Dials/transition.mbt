///|
/// Transition math for spring and easing dials: Motion-style time springs
/// (visual duration + bounce), physics springs (mass/stiffness/damping), and
/// cubic-bezier easing curves.

///|
#derive(Eq, Debug)
pub(all) enum DialTransition {
  Spring(
    mass~ : Double,
    stiffness~ : Double,
    damping~ : Double,
    duration~ : Double,
    bounce~ : Double,
  )
  Easing(
    duration~ : Double,
    x1~ : Double,
    y1~ : Double,
    x2~ : Double,
    y2~ : Double,
  )
}

///|
/// \`(stiffness, damping)\` of a spring that settles in about \`duration\`
/// seconds with \`bounce\` (0 = critically damped, 1 = undamped).
pub fn spring_from_duration(
  duration : Double,
  bounce : Double,
  mass~ : Double = 1.0,
) -> (Double, Double) {
  let d = duration.max(0.01)
  let b = bounce.max(0.0).min(0.99)
  let omega = 2.0 * @math.PI / d
  let stiffness = omega * omega * mass
  let damping = 2.0 * (1.0 - b) * (stiffness * mass).sqrt()
  (stiffness, damping)
}

///|
/// Inverse of \`spring_from_duration\`: \`(duration, bounce)\`.
pub fn spring_duration_from_physics(
  mass : Double,
  stiffness : Double,
  damping : Double,
) -> (Double, Double) {
  let m = mass.max(0.0001)
  let k = stiffness.max(0.0001)
  let duration = 2.0 * @math.PI * (m / k).sqrt()
  let zeta = damping / (2.0 * (k * m).sqrt())
  (duration, (1.0 - zeta).max(0.0).min(1.0))
}

///|
/// Step response of a spring released from 0 toward 1 at time \`t\` seconds.
pub fn spring_position(
  mass : Double,
  stiffness : Double,
  damping : Double,
  t : Double,
) -> Double {
  if t <= 0.0 {
    return 0.0
  }
  let m = mass.max(0.0001)
  let k = stiffness.max(0.0001)
  let w0 = (k / m).sqrt()
  let zeta = damping / (2.0 * (k * m).sqrt())
  if zeta < 1.0 {
    let wd = w0 * (1.0 - zeta * zeta).sqrt()
    let env = @math.exp(-zeta * w0 * t)
    1.0 - env * (@math.cos(wd * t) + zeta * w0 / wd * @math.sin(wd * t))
  } else if zeta == 1.0 {
    1.0 - @math.exp(-w0 * t) * (1.0 + w0 * t)
  } else {
    let s = (zeta * zeta - 1.0).sqrt()
    let r1 = -w0 * (zeta - s)
    let r2 = -w0 * (zeta + s)
    1.0 - (r2 * @math.exp(r1 * t) - r1 * @math.exp(r2 * t)) / (r2 - r1)
  }
}

///|
/// Seconds until the spring stays within \`epsilon\` of its target (capped).
pub fn spring_settle_time(
  mass : Double,
  stiffness : Double,
  damping : Double,
  epsilon~ : Double = 0.001,
  cap~ : Double = 10.0,
) -> Double {
  let dt = 1.0 / 120.0
  let mut t = cap
  let mut last_out = cap
  let mut s = 0.0
  while s < cap {
    if (spring_position(mass, stiffness, damping, s) - 1.0).abs() > epsilon {
      last_out = s
    }
    s += dt
  }
  t = (last_out + dt).min(cap)
  t
}

///|
fn bezier_coord(p1 : Double, p2 : Double, t : Double) -> Double {
  let u = 1.0 - t
  3.0 * u * u * t * p1 + 3.0 * u * t * t * p2 + t * t * t
}

///|
/// \`y\` of the cubic-bezier easing \`(x1, y1, x2, y2)\` at progress \`x\`.
pub fn cubic_bezier_at(
  x1 : Double,
  y1 : Double,
  x2 : Double,
  y2 : Double,
  x : Double,
) -> Double {
  if x <= 0.0 {
    return 0.0
  }
  if x >= 1.0 {
    return 1.0
  }
  // bisection on t for x(t) = x (x is monotonic for x1, x2 in 0..1)
  let mut lo = 0.0
  let mut hi = 1.0
  let mut t = x
  for _ in 0..<40 {
    let xt = bezier_coord(x1, x2, t)
    if (xt - x).abs() < 1.0e-6 {
      break
    }
    if xt < x {
      lo = t
    } else {
      hi = t
    }
    t = (lo + hi) / 2.0
  }
  bezier_coord(y1, y2, t)
}

///|
/// Named cubic-bezier presets offered by the easing editor.
pub fn easing_presets() -> Array[(String, (Double, Double, Double, Double))] {
  [
    ("ease", (0.25, 0.1, 0.25, 1.0)),
    ("ease-in", (0.42, 0.0, 1.0, 1.0)),
    ("ease-out", (0.0, 0.0, 0.58, 1.0)),
    ("ease-in-out", (0.42, 0.0, 0.58, 1.0)),
    ("linear", (0.0, 0.0, 1.0, 1.0)),
    ("back-out", (0.34, 1.56, 0.64, 1.0)),
    ("expo-out", (0.16, 1.0, 0.3, 1.0)),
  ]
}
