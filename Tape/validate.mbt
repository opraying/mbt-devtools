///|
/// Fail-closed tape validator (`validateTape`).

///|
fn[T] check_sparse(
  name : String,
  rows : Json,
  total : Int32,
  value : (Json, String) -> Result[T, String],
) -> Result[Array[(Int32, T)], String] {
  guard rows is Array(items) else {
    return Err("tape \{name} must be an array of [frame, value] rows")
  }
  let out : Array[(Int32, T)] = []
  let mut last = -1
  for i in 0..<items.length() {
    guard items[i] is Array(row) && row.length() == 2 else {
      return Err("tape \{name}[\{i}] must be a [frame, value] row")
    }
    guard json_int(row[0]) is Some(frame) else {
      return Err(
        "tape \{name}[\{i}] frame \{row[0].stringify()} is outside 0..\{total - 1}",
      )
    }
    if frame < 0 || frame >= total {
      return Err("tape \{name}[\{i}] frame \{frame} is outside 0..\{total - 1}")
    }
    if frame <= last {
      return Err(
        "tape \{name}[\{i}] frame \{frame} is duplicated or out of order",
      )
    }
    last = frame
    match value(row[1], "tape \{name}[\{i}]") {
      Err(e) => return Err(e)
      Ok(v) => out.push((frame, v))
    }
  }
  Ok(out)
}

///|
fn contact_list(v : Json, at : String) -> Result[Array[Array[Double]], String] {
  guard v is Array(items) && items.length() >= 1 && items.length() <= 16 else {
    return Err("\{at} must be a list of 1..16 contacts")
  }
  let out : Array[Array[Double]] = []
  let max = touch_max_coord()
  for j in 0..<items.length() {
    guard items[j] is Array(c) else {
      return Err(
        "\{at}[\{j}] must be [id 0..255, x, y] or [id, x, y, 1] with x, y on the 1/128 grid in 0..\{max}",
      )
    }
    let ok_len = c.length() == 3 ||
      (c.length() == 4 && json_int(c[3]) is Some(1))
    let id_ok = match json_int(c[0]) {
      Some(id) => id >= 0 && id <= 255
      None => false
    }
    let xy_ok = match (json_finite(c[1]), json_finite(c[2])) {
      (Some(x), Some(y)) => on_grid(x) && on_grid(y)
      _ => false
    }
    if !(ok_len && id_ok && xy_ok) {
      return Err(
        "\{at}[\{j}] must be [id 0..255, x, y] or [id, x, y, 1] with x, y on the 1/128 grid in 0..\{max}",
      )
    }
    let row : Array[Double] = []
    for cell in c {
      match json_finite(cell) {
        Some(n) => row.push(n)
        None =>
          match json_int(cell) {
            Some(n) => row.push(n.to_double())
            None => return Err("\{at}[\{j}] bad contact cell")
          }
      }
    }
    out.push(row)
  }
  Ok(out)
}

///|
fn surfaces_list(v : Json, at : String) -> Result[Array[Int32], String] {
  guard v is Array(items) else { return Err("\{at} surfaces must be 0 or 1") }
  let out : Array[Int32] = []
  for s in items {
    match json_int(s) {
      Some(n) =>
        if n == 0 || n == 1 {
          out.push(n)
        } else {
          return Err("\{at} surfaces must be 0 or 1")
        }
      None => return Err("\{at} surfaces must be 0 or 1")
    }
  }
  Ok(out)
}

///|
fn widgets_list(v : Json, at : String) -> Result[Array[WidgetRow], String] {
  guard v is Array(items) && items.length() > 0 else {
    return Err("\{at} must be a non-empty event list")
  }
  let out : Array[WidgetRow] = []
  for j in 0..<items.length() {
    guard items[j] is Array(row) && row.length() == 3 else {
      return Err("\{at}[\{j}] must be [id, kind, value | text]")
    }
    guard (json_int(row[0]), json_int(row[1])) is (Some(id), Some(kind)) else {
      return Err("\{at}[\{j}] must be [id, kind, value | text]")
    }
    let value = match row[2] {
      String(s) => Text(s)
      Number(n, ..) => Num(n)
      _ => return Err("\{at}[\{j}] must be [id, kind, value | text]")
    }
    out.push({ id, kind, value, })
  }
  Ok(out)
}

///|
fn catch_up_steps(v : Json, at : String) -> Result[Int32, String] {
  match json_int(v) {
    Some(steps) =>
      if steps >= 1 && steps <= MAX_CATCH_UP {
        Ok(steps)
      } else {
        Err("\{at} steps must be an integer 1..\{MAX_CATCH_UP}")
      }
    None => Err("\{at} steps must be an integer 1..\{MAX_CATCH_UP}")
  }
}

///|
fn net_string(v : Json, at : String) -> Result[String, String] {
  match json_string(v) {
    Some(s) => Ok(s)
    None => Err("\{at} must be a poll string")
  }
}

///|
fn io_array(v : Json, at : String) -> Result[Json, String] {
  match v {
    Array(_) => Ok(v)
    _ => Err("\{at} must be an event array")
  }
}

///|
fn host_fact_fields(kind : String) -> Array[String]? {
  match kind {
    "key" =>
      Some(["type", "key", "code", "repeat", "mods", "platform", "fb", "h"])
    "wheel" => Some(["dx", "dy", "x", "y", "mods", "source", "phase"])
    "magnify" | "rotate" => Some(["delta", "x", "y"])
    "cmd" | "gcap" => Some(["id"])
    "gkey" => Some(["type", "key", "code", "repeat", "mods", "app", "bundleId"])
    "viewport" => Some(["w", "h", "density"])
    "pointer" => Some(["x", "y", "down", "b", "out"])
    "clip" => Some(["text"])
    "traits" => Some(["v"])
    "safeArea" => Some(["top", "r", "b", "l"])
    "appearance" | "locale" => Some(["v"])
    "time" => Some(["ms"])
    _ => None
  }
}

///|
fn host_fact_cap(kind : String) -> Int32 {
  match kind {
    "key" | "gkey" => 64
    "cmd" | "gcap" => 32
    "clip" => 16
    _ => 1
  }
}

///|
fn check_host_fact(fact : Json, at : String) -> Result[Unit, String] {
  guard fact is Object(f) else {
    return Err("\{at} must be a host fact object")
  }
  let kind = match f.get("t") {
    Some(String(k)) => k
    _ => return Err("\{at} has unknown host fact kind null")
  }
  let fields = match host_fact_fields(kind) {
    Some(fs) => fs
    None => return Err("\{at} has unknown host fact kind \"\{kind}\"")
  }
  for key in f.keys() {
    if key != "t" && key != "inj" && !field_ok(fields, key) {
      return Err("\{at} \{kind} has unknown field \"\{key}\"")
    }
  }
  match f.get("inj") {
    None | Some(True) => ()
    _ => return Err("\{at} inj must be true")
  }
  match kind {
    "key" | "gkey" => {
      match f.get("type") {
        Some(String("keydown")) | Some(String("keyup")) => ()
        _ => return Err("\{at} \{kind}.type must be \"keydown\" or \"keyup\"")
      }
      match f.get("key") {
        Some(String(_)) => ()
        _ => return Err("\{at} \{kind}.key must be a string")
      }
      match f.get("code") {
        Some(String(_)) => ()
        _ => return Err("\{at} \{kind}.code must be a string")
      }
      match f.get("repeat") {
        None | Some(True) => ()
        _ => return Err("\{at} \{kind}.repeat must be true")
      }
      match f.get("mods") {
        Some(j) =>
          match json_int(j) {
            Some(m) =>
              if m < 0 || m > 15 {
                return Err("\{at} \{kind}.mods must be an integer 0..15")
              }
            None => return Err("\{at} \{kind}.mods must be an integer 0..15")
          }
        None => return Err("\{at} \{kind}.mods must be an integer 0..15")
      }
      if kind == "key" {
        match f.get("fb") {
          None => ()
          Some(j) =>
            match json_int(j) {
              Some(n) =>
                if n < 1 {
                  return Err("\{at} key.fb must be a positive integer")
                }
              None => return Err("\{at} key.fb must be a positive integer")
            }
        }
        match f.get("h") {
          None | Some(True) | Some(False) => ()
          _ => return Err("\{at} key.h must be a boolean")
        }
      }
      Ok(())
    }
    "wheel" => {
      for key in ["dx", "dy"] {
        match f.get(key) {
          Some(j) =>
            match json_finite(j) {
              Some(_) => ()
              None => return Err("\{at} \{kind}.\{key} must be a finite number")
            }
          None => return Err("\{at} \{kind}.\{key} must be a finite number")
        }
      }
      let has_x = f.get("x") is Some(_)
      let has_y = f.get("y") is Some(_)
      if has_x != has_y {
        return Err("\{at} wheel needs both x and y")
      }
      match f.get("mods") {
        None => ()
        Some(j) =>
          match json_int(j) {
            Some(m) =>
              if m < 0 || m > 15 {
                return Err("\{at} \{kind}.mods must be an integer 0..15")
              }
            None => return Err("\{at} \{kind}.mods must be an integer 0..15")
          }
      }
      Ok(())
    }
    "magnify" | "rotate" => {
      for key in ["delta", "x", "y"] {
        match f.get(key) {
          Some(j) =>
            match json_finite(j) {
              Some(_) => ()
              None => return Err("\{at} \{kind}.\{key} must be a finite number")
            }
          None => return Err("\{at} \{kind}.\{key} must be a finite number")
        }
      }
      Ok(())
    }
    "cmd" | "gcap" =>
      match f.get("id") {
        Some(String(s)) =>
          if s.length() == 0 {
            return Err("\{at} \{kind}.id must be a non-empty string")
          } else {
            Ok(())
          }
        _ => return Err("\{at} \{kind}.id must be a non-empty string")
      }
    "viewport" => {
      for key in ["w", "h"] {
        match f.get(key) {
          Some(j) =>
            match json_int(j) {
              Some(v) =>
                if v < 1 || v > 16384 {
                  return Err(
                    "\{at} viewport.\{key} must be an integer 1..16384",
                  )
                }
              None =>
                return Err("\{at} viewport.\{key} must be an integer 1..16384")
            }
          None =>
            return Err("\{at} viewport.\{key} must be an integer 1..16384")
        }
      }
      match f.get("density") {
        None => ()
        Some(j) =>
          match json_finite(j) {
            Some(d) =>
              if d <= 0.0 {
                return Err("\{at} viewport.density must be a positive number")
              }
            None =>
              return Err("\{at} viewport.density must be a positive number")
          }
      }
      Ok(())
    }
    "pointer" => {
      let x = match f.get("x") {
        Some(j) =>
          match json_finite(j) {
            Some(n) => n
            None => return Err("\{at} pointer.x must be a finite number")
          }
        None => return Err("\{at} pointer.x must be a finite number")
      }
      let y = match f.get("y") {
        Some(j) =>
          match json_finite(j) {
            Some(n) => n
            None => return Err("\{at} pointer.y must be a finite number")
          }
        None => return Err("\{at} pointer.y must be a finite number")
      }
      if !two_decimals(x) {
        return Err("\{at} pointer.x has more than 2 decimals")
      }
      if !two_decimals(y) {
        return Err("\{at} pointer.y has more than 2 decimals")
      }
      match f.get("down") {
        Some(Number(0, ..)) | Some(Number(1, ..)) => ()
        _ => return Err("\{at} pointer.down must be 0 or 1")
      }
      match f.get("b") {
        None
        | Some(Number(0, ..))
        | Some(Number(1, ..))
        | Some(Number(2, ..)) => ()
        _ => return Err("\{at} pointer.b must be 0, 1 or 2")
      }
      match f.get("out") {
        None | Some(True) => ()
        _ => return Err("\{at} pointer.out must be true")
      }
      Ok(())
    }
    "clip" =>
      match f.get("text") {
        Some(String(_)) => Ok(())
        _ => Err("\{at} clip.text must be a string")
      }
    "traits" =>
      match f.get("v") {
        Some(Object(_)) => Ok(())
        _ => Err("\{at} traits.v must be an object")
      }
    "safeArea" => {
      for key in ["top", "r", "b", "l"] {
        match f.get(key) {
          Some(j) =>
            match json_finite(j) {
              Some(_) => ()
              None =>
                return Err("\{at} safeArea.\{key} must be a finite number")
            }
          None => return Err("\{at} safeArea.\{key} must be a finite number")
        }
      }
      Ok(())
    }
    "time" =>
      match f.get("ms") {
        Some(j) =>
          match json_int(j) {
            Some(n) =>
              if n < 0 {
                return Err("\{at} time.ms must be epoch ms")
              } else {
                Ok(())
              }
            None => Err("\{at} time.ms must be epoch ms")
          }
        None => Err("\{at} time.ms must be epoch ms")
      }
    "appearance" | "locale" =>
      match f.get("v") {
        Some(_) => Ok(())
        None => Err("\{at} \{kind}.v is required")
      }
    _ => Err("\{at} has unknown host fact kind \"\{kind}\"")
  }
}

///|
pub fn validate_host_facts(
  facts : Json,
  at : String,
) -> Result[Array[Json], String] {
  guard facts is Array(items) && items.length() > 0 else {
    return Err("\{at} must be a non-empty fact list")
  }
  let counts : Map[String, Int32] = {}
  let out : Array[Json] = []
  for i in 0..<items.length() {
    match check_host_fact(items[i], "\{at}[\{i}]") {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
    guard items[i] is Object(f) && f.get("t") is Some(String(kind)) else {
      return Err("\{at}[\{i}] must be a host fact object")
    }
    let n = match counts.get(kind) {
      Some(c) => c + 1
      None => 1
    }
    counts[kind] = n
    let cap = host_fact_cap(kind)
    if n > cap {
      return Err("\{at} has more than \{cap} \{kind} fact(s) in one turn")
    }
    out.push(items[i])
  }
  Ok(out)
}

///|
fn validate_tape_env(env : Json) -> Result[Json, String] {
  guard env is Object(e) else { return Err("tape env must be an object") }
  for key in e.keys() {
    if !field_ok(env_fields(), key) {
      return Err("tape env has unknown field \"\{key}\"")
    }
  }
  guard e.get("viewport") is Some(Object(vp)) else {
    return Err("tape env.viewport is required")
  }
  for key in vp.keys() {
    if key != "w" && key != "h" && key != "density" {
      return Err("tape env.viewport has unknown field \"\{key}\"")
    }
  }
  for key in ["w", "h"] {
    match vp.get(key) {
      Some(j) =>
        match json_int(j) {
          Some(v) =>
            if v < 1 || v > 16384 {
              return Err("tape env.viewport.\{key} must be an integer 1..16384")
            }
          None =>
            return Err("tape env.viewport.\{key} must be an integer 1..16384")
        }
      None => return Err("tape env.viewport.\{key} must be an integer 1..16384")
    }
  }
  match vp.get("density") {
    None => ()
    Some(j) =>
      match json_finite(j) {
        Some(d) =>
          if d <= 0.0 {
            return Err("tape env.viewport.density must be a positive number")
          }
        None =>
          return Err("tape env.viewport.density must be a positive number")
      }
  }
  match e.get("traits") {
    None => ()
    Some(v) => {
      let obj : Map[String, Json] = { "t": Json::string("traits"), "v": v }
      match check_host_fact(Json::object(obj), "tape env") {
        Err(err) => return Err(err)
        Ok(_) => ()
      }
    }
  }
  match e.get("safeArea") {
    None => ()
    Some(Object(sa)) => {
      let obj : Map[String, Json] = { "t": Json::string("safeArea") }
      for k in sa.keys() {
        match sa.get(k) {
          Some(v) => ignore(obj.set(k, v))
          None => ()
        }
      }
      match check_host_fact(Json::object(obj), "tape env") {
        Err(err) => return Err(err)
        Ok(_) => ()
      }
    }
    Some(_) => return Err("tape env safeArea must be an object")
  }
  for key in ["fixture", "host", "seed"] {
    match e.get(key) {
      None | Some(String(_)) => ()
      _ => return Err("tape env.\{key} must be a string")
    }
  }
  match e.get("startTime") {
    None => ()
    Some(j) =>
      match json_int(j) {
        Some(n) =>
          if n < 0 {
            return Err("tape env.startTime must be epoch ms")
          }
        None => return Err("tape env.startTime must be epoch ms")
      }
  }
  match e.get("hourCycle") {
    None | Some(String("h12")) | Some(String("h23")) => ()
    _ => return Err("tape env.hourCycle must be \"h12\" or \"h23\"")
  }
  match e.get("navigator") {
    None => ()
    Some(Object(nav)) =>
      for key in nav.keys() {
        match key {
          "userAgent" | "platform" =>
            match nav.get(key) {
              Some(String(_)) => ()
              _ => return Err("tape env.navigator.\{key} must be a string")
            }
          "languages" =>
            match nav.get(key) {
              Some(Array(xs)) =>
                for x in xs {
                  guard x is String(_) else {
                    return Err("tape env.navigator.languages must be string[]")
                  }
                }
              _ => return Err("tape env.navigator.languages must be string[]")
            }
          "hardwareConcurrency" | "maxTouchPoints" =>
            match nav.get(key) {
              Some(j) =>
                match json_int(j) {
                  Some(n) if n >= 0 => ()
                  _ =>
                    return Err(
                      "tape env.navigator.\{key} must be a non-negative integer",
                    )
                }
              None => ()
            }
          "onLine" =>
            match nav.get(key) {
              Some(True | False) => ()
              _ => return Err("tape env.navigator.onLine must be a boolean")
            }
          _ => return Err("tape env.navigator has unknown field \"\{key}\"")
        }
      }
    Some(_) => return Err("tape env.navigator must be an object")
  }
  Ok(env)
}

///|
fn origin_call_list(rows : Json) -> Result[Unit, String] {
  guard rows is Array(items) else {
    return Err("tape origin.calls must be [[seq, result], …]")
  }
  for i in 0..<items.length() {
    guard items[i] is Array(row) && row.length() == 2 else {
      return Err("tape origin.calls[\{i}] must be [seq, result]")
    }
    guard json_int(row[0]) is Some(_) else {
      return Err("tape origin.calls[\{i}][0] must be an integer seq")
    }
    match row[1] {
      String(_) | Number(_, ..) | True | False | Null => ()
      Object(o) => {
        if o.length() != 1 {
          return Err("tape origin.calls[\{i}][1] must be a valid origin result")
        }
        match (o.get("q"), o.get("b")) {
          (Some(String(_)), None) | (None, Some(String(_))) => ()
          _ =>
            return Err(
              "tape origin.calls[\{i}][1] must be a valid origin result",
            )
        }
      }
      _ =>
        return Err("tape origin.calls[\{i}][1] must be a valid origin result")
    }
  }
  Ok(())
}

///|
fn pair_list_int_string(
  name : String,
  rows : Json,
) -> Result[Array[(Int32, String)], String] {
  guard rows is Array(items) else {
    return Err("tape \{name} must be [[handle, base64], …]")
  }
  let out : Array[(Int32, String)] = []
  for i in 0..<items.length() {
    guard items[i] is Array(row) && row.length() == 2 else {
      return Err("tape \{name}[\{i}] must be [handle, base64]")
    }
    guard (json_int(row[0]), json_string(row[1])) is (Some(h), Some(s)) else {
      return Err("tape \{name}[\{i}] must be [handle, base64]")
    }
    out.push((h, s))
  }
  Ok(out)
}

///|
fn host_sparse_value(v : Json, at : String) -> Result[Array[Json], String] {
  validate_host_facts(v, at)
}

///|
/// Validate a tape JSON document (fail closed).
pub fn validate_tape(doc : Json) -> Result[Tape, String] {
  guard doc is Object(t) else {
    return Err("tape must be an object {frames, …}")
  }
  for key in t.keys() {
    if !field_ok(tape_fields(), key) {
      if key == "v" {
        return Err(
          "tape v is gone: there is one tape format (re-record or migrate the tape)",
        )
      }
      return Err("tape has unknown field \"\{key}\"")
    }
  }
  match t.get("app") {
    None | Some(String(_)) => ()
    _ => return Err("tape app must be a string")
  }
  let total = match t.get("frames") {
    Some(j) =>
      match json_int(j) {
        Some(f) =>
          if f < 0 {
            return Err("tape frames must be a non-negative integer")
          } else {
            f
          }
        None => return Err("tape frames must be a non-negative integer")
      }
    None => return Err("tape frames must be a non-negative integer")
  }
  let start_frame = match t.get("startFrame") {
    None => None
    Some(j) =>
      match json_int(j) {
        Some(n) =>
          if n < 0 {
            return Err("tape startFrame must be a non-negative integer")
          } else {
            Some(n)
          }
        None => return Err("tape startFrame must be a non-negative integer")
      }
  }
  let touch = match t.get("touch") {
    None => None
    Some(j) =>
      match check_sparse("touch", j, total, contact_list) {
        Ok(v) => Some(v)
        Err(e) => return Err(e)
      }
  }
  let touch_surfaces = match t.get("touchSurfaces") {
    None => None
    Some(j) =>
      match check_sparse("touchSurfaces", j, total, surfaces_list) {
        Ok(v) => Some(v)
        Err(e) => return Err(e)
      }
  }
  let widgets = match t.get("widgets") {
    None => None
    Some(j) =>
      match check_sparse("widgets", j, total, widgets_list) {
        Ok(v) => Some(v)
        Err(e) => return Err(e)
      }
  }
  let catch_up = match t.get("catchUp") {
    None => None
    Some(j) =>
      match check_sparse("catchUp", j, total, catch_up_steps) {
        Ok(v) => Some(v)
        Err(e) => return Err(e)
      }
  }
  let net = match t.get("net") {
    None => None
    Some(j) =>
      match check_sparse("net", j, total, net_string) {
        Ok(v) => Some(v)
        Err(e) => return Err(e)
      }
  }
  let io = match t.get("io") {
    None => None
    Some(j) =>
      match check_sparse("io", j, total, io_array) {
        Ok(v) => Some(v)
        Err(e) => return Err(e)
      }
  }
  let host = match t.get("host") {
    None => None
    Some(j) =>
      match check_sparse("host", j, total, host_sparse_value) {
        Ok(v) => Some(v)
        Err(e) => return Err(e)
      }
  }
  let env = match t.get("env") {
    None => None
    Some(j) =>
      match validate_tape_env(j) {
        Ok(v) => Some(v)
        Err(e) => return Err(e)
      }
  }
  let origin = match t.get("origin") {
    None => None
    Some(Object(o)) => {
      for key in o.keys() {
        if key != "calls" && key != "polls" {
          return Err("tape origin has unknown field \"\{key}\"")
        }
      }
      match (o.get("calls"), o.get("polls")) {
        (Some(c), Some(p)) => {
          if origin_call_list(c) is Err(e) {
            return Err(e)
          }
          if pair_list_int_string("origin.polls", p) is Err(e) {
            return Err(e)
          }
          Some(Json::object(o))
        }
        _ => return Err("tape origin must be {calls, polls}")
      }
    }
    Some(_) => return Err("tape origin must be {calls, polls}")
  }
  let bodies = match t.get("bodies") {
    None => None
    Some(j) =>
      match pair_list_int_string("bodies", j) {
        Ok(v) => Some(v)
        Err(e) => return Err(e)
      }
  }
  let io_bytes = match t.get("ioBytes") {
    None => None
    Some(j) =>
      match pair_list_int_string("ioBytes", j) {
        Ok(v) => Some(v)
        Err(e) => return Err(e)
      }
  }
  let app = match t.get("app") {
    Some(String(s)) => Some(s)
    _ => None
  }
  Ok({
    app,
    frames: total,
    touch,
    touch_surfaces,
    widgets,
    catch_up,
    net,
    io,
    host,
    env,
    start_frame,
    origin,
    bodies,
    io_bytes,
  })
}

///|
pub fn validate_tape_text(text : String) -> Result[Tape, String] {
  let doc = @json.parse(text) catch {
    _ => return Err("tape must be an object {frames, …}")
  }
  validate_tape(doc)
}

///|
pub fn validate_host_facts_text(
  text : String,
  at : String,
) -> Result[Array[Json], String] {
  let doc = @json.parse(text) catch {
    _ => return Err("\{at} must be a non-empty fact list")
  }
  validate_host_facts(doc, at)
}
