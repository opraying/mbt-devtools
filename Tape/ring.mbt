///|
/// Guest flight-recorder ring (`createTapeRing` / `recordTapeFrame` /
/// `exportTapeRing`).

///|
/// One recorded widget event (before encode).
pub(all) struct RingWidget {
  id : Int32
  k : Int32
  v : Double?
  t : String?
}

///|
pub(all) struct TapeRing {
  /// Sparse contact-word lists keyed by ring index.
  mut touch : Map[Int32, Array[Double]]?
  mut touch_surfaces : Map[Int32, Array[Int32]]?
  mut widgets : Map[Int32, Array[RingWidget]]?
  mut catch_up : Map[Int32, Int32]?
  mut net : Map[Int32, String]?
  mut io : Map[Int32, String]?
  mut host : Map[Int32, Array[Json]]?
  /// Newest state fact per kind dropped by wrap (`hostBase`).
  mut host_base : Map[String, Json]?
  mut start : Int32
  mut len : Int32
  mut first_frame : Int32
}

///|
pub fn create_tape_ring() -> TapeRing {
  {
    touch: None,
    touch_surfaces: None,
    widgets: None,
    catch_up: None,
    net: None,
    io: None,
    host: None,
    host_base: None,
    start: 0,
    len: 0,
    first_frame: 0,
  }
}

///|
pub fn reset_tape_ring(ring : TapeRing) -> Unit {
  ring.start = 0
  ring.len = 0
  ring.first_frame = 0
  ring.touch = None
  ring.touch_surfaces = None
  ring.widgets = None
  ring.catch_up = None
  ring.net = None
  ring.io = None
  ring.host = None
  ring.host_base = None
}

///|
fn newest_slot(ring : TapeRing) -> Int32 {
  (ring.start + ring.len - 1) % TAPE_CAP
}

///|
fn sparse_set_doubles(
  bag : Map[Int32, Array[Double]],
  at : Int32,
  value : Array[Double]?,
) -> Unit {
  match value {
    None => ignore(bag.remove(at))
    Some(v) => bag[at] = v
  }
}

///|
fn sparse_set_ints(
  bag : Map[Int32, Array[Int32]],
  at : Int32,
  value : Array[Int32]?,
) -> Unit {
  match value {
    None => ignore(bag.remove(at))
    Some(v) => bag[at] = v
  }
}

///|
fn sparse_set_widgets(
  bag : Map[Int32, Array[RingWidget]],
  at : Int32,
  value : Array[RingWidget]?,
) -> Unit {
  match value {
    None => ignore(bag.remove(at))
    Some(v) => bag[at] = v
  }
}

///|
fn clear_frame_input(ring : TapeRing, at : Int32) -> Unit {
  match ring.catch_up {
    Some(m) => ignore(m.remove(at))
    None => ()
  }
  match ring.net {
    Some(m) => ignore(m.remove(at))
    None => ()
  }
  match ring.io {
    Some(m) => ignore(m.remove(at))
    None => ()
  }
  match ring.host {
    Some(m) => ignore(m.remove(at))
    None => ()
  }
}

///|
/// Virtual frames the newest turn advanced. Non-finite or ≤1 records nothing.
pub fn record_tape_catch_up(ring : TapeRing, steps : Double) -> Unit {
  if ring.len <= 0 || !(steps > 1.0) || !steps.is_finite() {
    return
  }
  if ring.catch_up is None {
    ring.catch_up = Some(Map([]))
  }
  let n = steps.floor().to_int()
  let capped = if n > MAX_CATCH_UP { MAX_CATCH_UP } else { n }
  match ring.catch_up {
    Some(m) => m[newest_slot(ring)] = capped
    None => ()
  }
}

///|
fn fold_batch(prev : String?, next : String) -> String {
  match prev {
    None => next
    Some(p) => {
      let a = @json.parse(p) catch { _ => return next }
      let b = @json.parse(next) catch { _ => return next }
      match (a, b) {
        (Array(aa), Array(bb)) => {
          let out : Array[Json] = []
          for x in aa {
            out.push(x)
          }
          for x in bb {
            out.push(x)
          }
          Json::array(out).stringify()
        }
        _ => next
      }
    }
  }
}

///|
pub fn record_tape_net(ring : TapeRing, batch : String) -> Unit {
  if ring.len <= 0 {
    return
  }
  if ring.net is None {
    ring.net = Some(Map([]))
  }
  let at = newest_slot(ring)
  match ring.net {
    Some(m) => {
      let prev = m.get(at)
      m[at] = fold_batch(prev, batch)
    }
    None => ()
  }
}

///|
pub fn record_tape_io(ring : TapeRing, batch : String) -> Unit {
  if ring.len <= 0 {
    return
  }
  if ring.io is None {
    ring.io = Some(Map([]))
  }
  let at = newest_slot(ring)
  match ring.io {
    Some(m) => {
      let prev = m.get(at)
      m[at] = fold_batch(prev, batch)
    }
    None => ()
  }
}

///|
pub fn append_tape_widgets(ring : TapeRing, extra : Array[RingWidget]) -> Unit {
  if extra.length() == 0 || ring.len <= 0 {
    return
  }
  if ring.widgets is None {
    ring.widgets = Some(Map([]))
  }
  let at = newest_slot(ring)
  match ring.widgets {
    Some(m) => {
      let cur = match m.get(at) {
        Some(c) => c
        None => []
      }
      let next : Array[RingWidget] = []
      for w in cur {
        next.push(w)
      }
      for w in extra {
        next.push(w)
      }
      m[at] = next
    }
    None => ()
  }
}

///|
/// Record one guest frame. `touch` is packed contact words; surfaces 0|1.
pub fn record_tape_frame(
  ring : TapeRing,
  touch : Array[Double]?,
  touch_surfaces : Array[Int32]?,
  widget_events : Array[RingWidget]?,
) -> Unit {
  let contacts = match touch {
    Some(t) =>
      if t.length() > 0 {
        let n = if t.length() > 16 { 16 } else { t.length() }
        let copy : Array[Double] = []
        for i in 0..<n {
          copy.push(t[i])
        }
        Some(copy)
      } else {
        None
      }
    None => None
  }
  if contacts is Some(_) && ring.touch is None {
    ring.touch = Some(Map([]))
  }
  let surfaces = match (contacts, touch_surfaces) {
    (Some(c), Some(s)) => {
      let n = if s.length() < c.length() { s.length() } else { c.length() }
      let out : Array[Int32] = []
      for i in 0..<n {
        let v = if s[i] == 1 { 1 } else { 0 }
        out.push(v)
      }
      Some(out)
    }
    _ => None
  }
  match surfaces {
    Some(s) => {
      let mut any = false
      for v in s {
        if v == 1 {
          any = true
        }
      }
      if any && ring.touch_surfaces is None {
        ring.touch_surfaces = Some(Map([]))
      }
    }
    None => ()
  }
  let widgets = match widget_events {
    Some(w) => if w.length() > 0 { Some(w) } else { None }
    None => None
  }
  if widgets is Some(_) && ring.widgets is None {
    ring.widgets = Some(Map([]))
  }
  if ring.len < TAPE_CAP {
    let at = (ring.start + ring.len) % TAPE_CAP
    match (ring.touch, contacts) {
      (Some(bag), c) => sparse_set_doubles(bag, at, c)
      _ => ()
    }
    match (ring.touch_surfaces, surfaces) {
      (Some(bag), s) => sparse_set_ints(bag, at, s)
      _ => ()
    }
    match (ring.widgets, widgets) {
      (Some(bag), w) => sparse_set_widgets(bag, at, w)
      _ => ()
    }
    clear_frame_input(ring, at)
    ring.len = ring.len + 1
  } else {
    let at = ring.start
    match (ring.touch, contacts) {
      (Some(bag), c) => sparse_set_doubles(bag, at, c)
      _ => ()
    }
    match (ring.touch_surfaces, surfaces) {
      (Some(bag), s) => sparse_set_ints(bag, at, s)
      _ => ()
    }
    match (ring.widgets, widgets) {
      (Some(bag), w) => sparse_set_widgets(bag, at, w)
      _ => ()
    }
    fold_host_base(ring, at)
    clear_frame_input(ring, at)
    ring.start = (ring.start + 1) % TAPE_CAP
    ring.first_frame = ring.first_frame + 1
  }
}

///|
fn host_state_kind(kind : String) -> Bool {
  kind == "viewport" ||
  kind == "pointer" ||
  kind == "traits" ||
  kind == "safeArea" ||
  kind == "appearance" ||
  kind == "locale"
}

///|
fn fold_host_base(ring : TapeRing, at : Int32) -> Unit {
  match ring.host {
    None => ()
    Some(bag) =>
      match bag.get(at) {
        None => ()
        Some(facts) =>
          for fact in facts {
            match fact {
              Object(f) =>
                match f.get("t") {
                  Some(String(kind)) =>
                    if host_state_kind(kind) {
                      if ring.host_base is None {
                        ring.host_base = Some(Map([]))
                      }
                      match ring.host_base {
                        Some(base) => base[kind] = fact
                        None => ()
                      }
                    }
                  _ => ()
                }
              _ => ()
            }
          }
      }
  }
}

///|
pub fn record_tape_host_text(ring : TapeRing, text : String) -> Unit {
  let fact = @json.parse(text) catch { _ => return }
  record_tape_host(ring, fact)
}

///|
/// One host fact on the newest recorded turn (caps match validateHostFacts).
pub fn record_tape_host(ring : TapeRing, fact : Json) -> Unit {
  if ring.len <= 0 {
    return
  }
  match check_host_fact(fact, "recordTapeHost") {
    Err(_) => return
    Ok(_) => ()
  }
  if ring.host is None {
    ring.host = Some(Map([]))
  }
  let at = newest_slot(ring)
  let kind = match fact {
    Object(f) =>
      match f.get("t") {
        Some(String(k)) => k
        _ => return
      }
    _ => return
  }
  match ring.host {
    Some(bag) => {
      let list = match bag.get(at) {
        Some(cur) => cur
        None => {
          let empty : Array[Json] = []
          bag[at] = empty
          empty
        }
      }
      let single = host_fact_cap(kind) == 1 &&
        (
          kind == "wheel" ||
          kind == "magnify" ||
          kind == "rotate" ||
          kind == "viewport" ||
          kind == "pointer" ||
          kind == "traits" ||
          kind == "safeArea" ||
          kind == "appearance" ||
          kind == "locale" ||
          kind == "time"
        )
      if single {
        for i in 0..<list.length() {
          match list[i] {
            Object(f) =>
              match f.get("t") {
                Some(String(k)) =>
                  if k == kind {
                    list[i] = fact
                    return
                  }
                _ => ()
              }
            _ => ()
          }
        }
        list.push(fact)
        return
      }
      let mut n = 0
      for item in list {
        match item {
          Object(f) =>
            match f.get("t") {
              Some(String(k)) => if k == kind { n = n + 1 }
              _ => ()
            }
          _ => ()
        }
      }
      if n < host_fact_cap(kind) {
        list.push(fact)
      }
    }
    None => ()
  }
}

///|
fn encode_ring_widget(event : RingWidget) -> WidgetRow {
  match event.t {
    Some(text) => { id: event.id, kind: event.k, value: Text(text), }
    None => {
      let v = match event.v {
        Some(n) => n
        None => 0.0
      }
      { id: event.id, kind: event.k, value: Num(v), }
    }
  }
}

///|
/// Export the ring as a `Tape`. Optional `env` is written when the host lane
/// (or hostBase) is present; hostBase state facts fold into env / frame-0 host.
pub fn export_tape_ring(ring : TapeRing, app : String?, env : Json?) -> Tape {
  let touch = match ring.touch {
    None => None
    Some(bag) => {
      let out : Array[(Int32, Array[Array[Double]])] = []
      for i in 0..<ring.len {
        let at = (ring.start + i) % TAPE_CAP
        match bag.get(at) {
          Some(contacts) => {
            let tuples : Array[Array[Double]] = []
            for w in contacts {
              tuples.push(tape_contact(w))
            }
            out.push((i, tuples))
          }
          None => ()
        }
      }
      if out.length() > 0 {
        Some(out)
      } else {
        None
      }
    }
  }
  let touch_surfaces = match ring.touch_surfaces {
    None => None
    Some(bag) => {
      let out : Array[(Int32, Array[Int32])] = []
      for i in 0..<ring.len {
        let at = (ring.start + i) % TAPE_CAP
        match bag.get(at) {
          Some(surfaces) => out.push((i, surfaces))
          None => ()
        }
      }
      if out.length() > 0 {
        Some(out)
      } else {
        None
      }
    }
  }
  let widgets = match ring.widgets {
    None => None
    Some(bag) => {
      let out : Array[(Int32, Array[WidgetRow])] = []
      for i in 0..<ring.len {
        let at = (ring.start + i) % TAPE_CAP
        match bag.get(at) {
          Some(events) =>
            if events.length() > 0 {
              let rows : Array[WidgetRow] = []
              for e in events {
                rows.push(encode_ring_widget(e))
              }
              out.push((i, rows))
            }
          None => ()
        }
      }
      if out.length() > 0 {
        Some(out)
      } else {
        None
      }
    }
  }
  let catch_up : Array[(Int32, Int32)] = []
  let net : Array[(Int32, String)] = []
  let io : Array[(Int32, Json)] = []
  for i in 0..<ring.len {
    let at = (ring.start + i) % TAPE_CAP
    match ring.catch_up {
      Some(m) =>
        match m.get(at) {
          Some(steps) => catch_up.push((i, steps))
          None => ()
        }
      None => ()
    }
    match ring.net {
      Some(m) =>
        match m.get(at) {
          Some(batch) => net.push((i, batch))
          None => ()
        }
      None => ()
    }
    match ring.io {
      Some(m) =>
        match m.get(at) {
          Some(events) => {
            let parsed = @json.parse(events) catch { _ => Json::null() }
            match parsed {
              Array(_) as j => io.push((i, j))
              _ => ()
            }
          }
          None => ()
        }
      None => ()
    }
  }
  {
    app,
    frames: ring.len,
    touch,
    touch_surfaces,
    widgets,
    catch_up: if catch_up.length() > 0 {
      Some(catch_up)
    } else {
      None
    },
    net: if net.length() > 0 {
      Some(net)
    } else {
      None
    },
    io: if io.length() > 0 {
      Some(io)
    } else {
      None
    },
    host: export_host_lane(
      ring,
      match env {
        Some(_) => true
        None => false
      },
    ),
    env: merge_export_env(ring, env),
    start_frame: Some(ring.first_frame),
    origin: None,
    bodies: None,
    io_bytes: None,
  }
}

///|
fn merge_export_env(ring : TapeRing, env : Json?) -> Json? {
  let fold_env = match env {
    Some(_) => true
    None => false
  }
  let host = export_host_lane(ring, fold_env)
  let has_host = match host {
    Some(h) => h.length() > 0
    None => false
  }
  let has_base = match ring.host_base {
    Some(b) => {
      let mut n = 0
      for _ in b.keys() {
        n = n + 1
      }
      n > 0
    }
    None => false
  }
  if !(has_host || has_base) {
    return None
  }
  match env {
    None => None
    Some(Object(e)) => {
      let out : Map[String, Json] = Map([])
      for k in e.keys() {
        match e.get(k) {
          Some(v) => out[k] = v
          None => ()
        }
      }
      // deep-ish viewport copy
      match out.get("viewport") {
        Some(Object(vp)) => {
          let vpc : Map[String, Json] = Map([])
          for k in vp.keys() {
            match vp.get(k) {
              Some(v) => vpc[k] = v
              None => ()
            }
          }
          out["viewport"] = Json::object(vpc)
        }
        _ => ()
      }
      match ring.host_base {
        None => ()
        Some(base) =>
          for kind in base.keys() {
            match base.get(kind) {
              Some(Object(f)) =>
                match kind {
                  "viewport" =>
                    match (f.get("w"), f.get("h")) {
                      (Some(w), Some(h)) => {
                        let vp = match out.get("viewport") {
                          Some(Object(cur)) => cur
                          _ => Map([])
                        }
                        vp["w"] = w
                        vp["h"] = h
                        out["viewport"] = Json::object(vp)
                      }
                      _ => ()
                    }
                  "traits" =>
                    match f.get("v") {
                      Some(v) => out["traits"] = v
                      None => ()
                    }
                  "safeArea" => {
                    let sa : Map[String, Json] = Map([])
                    for k in ["top", "r", "b", "l"] {
                      match f.get(k) {
                        Some(v) => sa[k] = v
                        None => ()
                      }
                    }
                    out["safeArea"] = Json::object(sa)
                  }
                  "appearance" =>
                    match f.get("v") {
                      Some(v) => out["appearance"] = v
                      None => ()
                    }
                  "locale" =>
                    match f.get("v") {
                      Some(v) => out["locale"] = v
                      None => ()
                    }
                  _ => ()
                }
              _ => ()
            }
          }
      }
      Some(Json::object(out))
    }
    Some(_) => env
  }
}

///|
fn export_host_lane(
  ring : TapeRing,
  fold_env : Bool,
) -> Array[(Int32, Array[Json])]? {
  let rows : Array[(Int32, Array[Json])] = []
  match ring.host {
    Some(bag) =>
      for i in 0..<ring.len {
        let at = (ring.start + i) % TAPE_CAP
        match bag.get(at) {
          Some(facts) => if facts.length() > 0 { rows.push((i, facts)) }
          None => ()
        }
      }
    None => ()
  }
  let lead : Array[Json] = []
  match ring.host_base {
    None => ()
    Some(base) => {
      let row0 = if rows.length() > 0 {
        let (frame, facts) = rows[0]
        if frame == 0 {
          facts
        } else {
          []
        }
      } else {
        []
      }
      for kind in base.keys() {
        // With an env, those kinds fold into it. Without one they stay on the lead.
        if fold_env &&
          (
            kind == "viewport" ||
            kind == "traits" ||
            kind == "safeArea" ||
            kind == "appearance" ||
            kind == "locale"
          ) {
          continue
        }
        match base.get(kind) {
          Some(fact) => {
            let mut present = false
            for f in row0 {
              match f {
                Object(o) =>
                  match o.get("t") {
                    Some(String(k)) => if k == kind { present = true }
                    _ => ()
                  }
                _ => ()
              }
            }
            if !present {
              lead.push(fact)
            }
          }
          None => ()
        }
      }
    }
  }
  let out : Array[(Int32, Array[Json])] = []
  if lead.length() > 0 {
    if rows.length() > 0 {
      let (frame, facts) = rows[0]
      if frame == 0 {
        let merged : Array[Json] = []
        for f in lead {
          merged.push(f)
        }
        for f in facts {
          merged.push(f)
        }
        out.push((0, merged))
        for i in 1..<rows.length() {
          out.push(rows[i])
        }
      } else {
        out.push((0, lead))
        for row in rows {
          out.push(row)
        }
      }
    } else {
      out.push((0, lead))
    }
  } else {
    for row in rows {
      out.push(row)
    }
  }
  if out.length() > 0 {
    Some(out)
  } else {
    None
  }
}

///|
/// Canonical key for injection matching. `inj` / `fb` / `h` are ignored, and
/// `mods: 0` matches a fact that omitted mods.
fn inject_key(fact : Json) -> String {
  match fact {
    Object(f) => {
      let keys : Array[String] = []
      for k in f.keys() {
        if k == "inj" || k == "fb" || k == "h" {
          continue
        }
        if k == "mods" {
          match f.get("mods") {
            Some(v) =>
              match json_int(v) {
                Some(0) => continue
                _ => ()
              }
            None => ()
          }
        }
        keys.push(k)
      }
      keys.sort()
      let pairs : Array[Json] = []
      for k in keys {
        match f.get(k) {
          Some(v) => pairs.push(Json::array([Json::string(k), v]))
          None => ()
        }
      }
      Json::array(pairs).stringify()
    }
    _ => ""
  }
}

///|
/// Mark recorded host facts on the newest turn that match `facts`. Each
/// injected fact stamps at most one unmarked recorded fact.
pub fn mark_tape_host_injected(ring : TapeRing, facts : Array[Json]) -> Unit {
  if ring.len <= 0 {
    return
  }
  match ring.host {
    None => return
    Some(bag) => {
      let at = newest_slot(ring)
      match bag.get(at) {
        None => return
        Some(list) =>
          for fact in facts {
            let key = inject_key(fact)
            let mut i = 0
            while i < list.length() {
              let already = match list[i] {
                Object(o) => o.get("inj") is Some(True)
                _ => true
              }
              if !already && inject_key(list[i]) == key {
                match list[i] {
                  Object(o) => o["inj"] = Json::boolean(true)
                  _ => ()
                }
                break
              }
              i = i + 1
            }
          }
      }
    }
  }
}

///|
pub fn mark_tape_host_injected_text(ring : TapeRing, text : String) -> Unit {
  let doc = @json.parse(text) catch { _ => return }
  match doc {
    Array(items) => mark_tape_host_injected(ring, items)
    _ => ()
  }
}
