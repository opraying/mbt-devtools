///|
/// Shared JSON readers for tape validation.

///|
fn tape_fields() -> Array[String] {
  [
    "app", "frames", "touch", "touchSurfaces", "widgets", "catchUp", "net", "io",
    "host", "env", "startFrame", "origin", "bodies", "ioBytes",
  ]
}

///|
fn env_fields() -> Array[String] {
  [
    "viewport", "appearance", "locale", "traits", "safeArea", "fixture", "host",
    "startTime", "seed", "timeZone", "hourCycle", "navigator",
  ]
}

///|
fn field_ok(fields : Array[String], key : String) -> Bool {
  for f in fields {
    if f == key {
      return true
    }
  }
  false
}

///|
fn is_int(n : Double) -> Bool {
  n.is_finite() &&
  n == n.floor() &&
  n >= -9007199254740991.0 &&
  n <= 9007199254740991.0
}

///|
fn json_int(j : Json) -> Int32? {
  match j {
    Number(n, ..) => if is_int(n) { Some(n.to_int()) } else { None }
    _ => None
  }
}

///|
fn json_finite(j : Json) -> Double? {
  match j {
    Number(n, ..) => if n.is_finite() { Some(n) } else { None }
    _ => None
  }
}

///|
fn json_string(j : Json) -> String? {
  match j {
    String(s) => Some(s)
    _ => None
  }
}

///|
fn two_decimals(n : Double) -> Bool {
  (n * 100.0).round() / 100.0 == n
}

///|
fn on_grid(n : Double) -> Bool {
  n >= 0.0 && n <= touch_max_coord() && (n * TOUCH_FIX).floor() == n * TOUCH_FIX
}
