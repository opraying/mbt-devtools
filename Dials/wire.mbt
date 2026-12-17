///|
/// Flat, transport-neutral snapshot and command shapes for remote dial
/// consoles, with JSON codecs. Controls travel in pre-order with `parent`
/// links; values travel as tagged scalars.

///|
#derive(Eq, Debug)
pub(all) struct DialPanelRow {
  id : String
  name : String
  can_undo : Bool
  can_redo : Bool
  presets : Array[String]
}

///|
#derive(Eq, Debug)
pub(all) struct DialControlRow {
  panel_id : String
  path : String
  kind : String
  label : String
  parent : String?
  min : Double?
  max : Double?
  step : Double?
  options : Array[DialOption]
  default_open : Bool?
  alpha : Bool?
  placeholder : String?
  widget : String
  unit : String
  description : String
  attrs : Array[(String, String)]
}

///|
#derive(Eq, Debug)
pub(all) struct DialValueRow {
  panel_id : String
  path : String
  value : DialValue
}

///|
#derive(Eq, Debug)
pub(all) struct DialSnapshot {
  revision : Int32
  remote : Bool
  panels : Array[DialPanelRow]
  controls : Array[DialControlRow]
  values : Array[DialValueRow]
  defaults : Array[DialValueRow]
  /// Recent monitor samples per control.
  samples : Array[DialSampleRow]
  /// Progress controls currently playing.
  playing : Array[DialPathRow]
  time_scale : Double
}

///|
#derive(Eq, Debug)
pub(all) struct DialSampleRow {
  panel_id : String
  path : String
  values : Array[Double]
}

///|
#derive(Eq, Debug)
pub(all) struct DialPathRow {
  panel_id : String
  path : String
}

///|
fn control_rows(
  panel_id : String,
  parent : String?,
  controls : Array[DialControlMeta],
  out : Array[DialControlRow],
) -> Unit {
  for c in controls {
    let base : DialControlRow = {
      panel_id,
      path: c.path,
      kind: c.kind.wire_kind(),
      label: c.label,
      parent,
      min: None,
      max: None,
      step: None,
      options: [],
      default_open: None,
      alpha: None,
      placeholder: None,
      widget: c.widget,
      unit: c.unit,
      description: c.description,
      attrs: c.attrs,
    }
    match c.kind {
      Slider(min~, max~, step~) =>
        out.push({ ..base, min: Some(min), max: Some(max), step: Some(step), })
      Select(options) => out.push({ ..base, options, })
      Color(alpha~) => out.push({ ..base, alpha: Some(alpha), })
      Text(placeholder~) =>
        out.push({ ..base, placeholder: Some(placeholder), })
      Folder(children, default_open~) => {
        out.push({ ..base, default_open: Some(default_open), })
        control_rows(panel_id, Some(c.path), children, out)
      }
      Monitor(min~, max~) => out.push({ ..base, min, max, })
      Toggle | Action => out.push(base)
    }
  }
}

///|
/// Flat snapshot of every registered panel.
pub fn DialStore::snapshot(self : DialStore) -> DialSnapshot {
  let panels : Array[DialPanelRow] = []
  let controls : Array[DialControlRow] = []
  let values : Array[DialValueRow] = []
  let defaults : Array[DialValueRow] = []
  let samples : Array[DialSampleRow] = []
  let playing : Array[DialPathRow] = []
  for p in self.panels() {
    for path, vs in p.samples {
      samples.push({ panel_id: p.id, path, values: vs, })
    }
    for path in p.playing {
      playing.push({ panel_id: p.id, path, })
    }
    panels.push({
      id: p.id,
      name: p.name,
      can_undo: p.can_undo,
      can_redo: p.can_redo,
      presets: p.presets,
    })
    control_rows(p.id, None, p.controls, controls)
    for c in flatten_controls(p.controls) {
      match c.default_value {
        Some(d) => {
          defaults.push({ panel_id: p.id, path: c.path, value: d, })
          values.push({
            panel_id: p.id,
            path: c.path,
            value: p.values.get(c.path).unwrap_or(d),
          })
        }
        None => ()
      }
    }
  }
  {
    revision: self.revision(),
    remote: self.remote_attached(),
    panels,
    controls,
    values,
    defaults,
    samples,
    playing,
    time_scale: self.time_scale(),
  }
}

///|
fn row_kind(
  row : DialControlRow,
  children : Array[DialControlMeta],
) -> DialControlKind {
  match row.kind {
    "slider" =>
      Slider(
        min=row.min.unwrap_or(0.0),
        max=row.max.unwrap_or(1.0),
        step=row.step.unwrap_or(0.01),
      )
    "toggle" => Toggle
    "color" => Color(alpha=row.alpha.unwrap_or(false))
    "select" => Select(row.options)
    "action" => Action
    "folder" => Folder(children, default_open=row.default_open.unwrap_or(true))
    "monitor" => Monitor(min=row.min, max=row.max)
    _ => Text(placeholder=row.placeholder.unwrap_or(""))
  }
}

///|
/// Rebuild panel views (control trees + values) from a flat snapshot, so a
/// remote console can render with the same view code as the local store.
pub fn DialSnapshot::to_panels(self : DialSnapshot) -> Array[DialPanel] {
  let defaults : Map[String, DialValue] = Map([])
  for d in self.defaults {
    defaults.set(d.panel_id + "\u{0}" + d.path, d.value)
  }
  let out : Array[DialPanel] = []
  for p in self.panels {
    let rows = self.controls.filter(fn(r) { r.panel_id == p.id })
    fn build(parent : String?) -> Array[DialControlMeta] {
      let list : Array[DialControlMeta] = []
      for r in rows {
        if r.parent == parent {
          let children = if r.kind == "folder" {
            build(Some(r.path))
          } else {
            []
          }
          list.push({
            path: r.path,
            label: r.label,
            kind: row_kind(r, children),
            default_value: defaults.get(p.id + "\u{0}" + r.path),
            widget: r.widget,
            unit: r.unit,
            description: r.description,
            attrs: r.attrs,
          })
        }
      }
      list
    }

    let values : Map[String, DialValue] = Map([])
    for v in self.values {
      if v.panel_id == p.id {
        values.set(v.path, v.value)
      }
    }
    out.push({
      id: p.id,
      name: p.name,
      controls: build(None),
      values,
      can_undo: p.can_undo,
      can_redo: p.can_redo,
      presets: p.presets,
      samples: Map::from_array(
        self.samples
        .filter(fn(s) { s.panel_id == p.id })
        .map(fn(s) { (s.path, s.values) }),
      ),
      playing: self.playing
      .filter(fn(r) { r.panel_id == p.id })
      .map(fn(r) { r.path }),
    })
  }
  out
}

///|
/// Remote mutation request, applied with `DialStore::apply_command`.
#derive(Eq, Debug)
pub(all) enum DialCommand {
  SetValue(
    panel_id~ : String,
    path~ : String,
    value~ : DialValue,
    phase~ : EditPhase,
  )
  TriggerAction(panel_id~ : String, path~ : String)
  ResetValue(panel_id~ : String, path~ : String)
  ResetPanel(panel_id~ : String)
  Undo(panel_id~ : String)
  Redo(panel_id~ : String)
  SavePreset(panel_id~ : String, name~ : String)
  ApplyPreset(panel_id~ : String, name~ : String)
  DeletePreset(panel_id~ : String, name~ : String)
  /// Atomic multi-value write (one undo entry).
  SetValues(
    panel_id~ : String,
    values~ : Array[(String, DialValue)],
    phase~ : EditPhase,
  )
  /// Start/stop a progress control's playback.
  SetPlaying(panel_id~ : String, path~ : String, playing~ : Bool)
  /// Store-wide playback speed (1, 0.25, 0.05, ...).
  SetTimeScale(scale~ : Double)
}

///|
/// Apply a command on behalf of `source`. `Ok(changed)` or an error reason.
pub fn DialStore::apply_command(
  self : DialStore,
  cmd : DialCommand,
  source~ : DialSource = Local,
) -> Result[Bool, String] {
  let need = fn(id : String) -> Result[Unit, String] {
    if self.has_panel(id) {
      Ok(())
    } else {
      Err("unknown dial panel '\{id}'")
    }
  }
  match cmd {
    SetValue(panel_id~, path~, value~, phase~) =>
      self.try_set_value(panel_id, path, value, source~, phase~)
    TriggerAction(panel_id~, path~) =>
      if self.trigger_action(panel_id, path, source~) {
        Ok(true)
      } else {
        Err("unknown dial action '\{panel_id}/\{path}'")
      }
    ResetValue(panel_id~, path~) =>
      match self.control(panel_id, path) {
        Some(_) => Ok(self.reset_value(panel_id, path, source~))
        None => Err("unknown dial control '\{panel_id}/\{path}'")
      }
    ResetPanel(panel_id~) =>
      need(panel_id).map(fn(_) { self.reset_panel(panel_id, source~) })
    Undo(panel_id~) =>
      need(panel_id).map(fn(_) { self.undo(panel_id, source~) })
    Redo(panel_id~) =>
      need(panel_id).map(fn(_) { self.redo(panel_id, source~) })
    SavePreset(panel_id~, name~) =>
      need(panel_id).map(fn(_) { self.save_preset(panel_id, name, source~) })
    ApplyPreset(panel_id~, name~) =>
      need(panel_id).map(fn(_) { self.apply_preset(panel_id, name, source~) })
    DeletePreset(panel_id~, name~) =>
      need(panel_id).map(fn(_) { self.delete_preset(panel_id, name, source~) })
    SetValues(panel_id~, values~, phase~) =>
      self.try_set_values(panel_id, values, source~, phase~)
    SetPlaying(panel_id~, path~, playing~) =>
      match self.control(panel_id, path) {
        Some(c) if is_progress(c) =>
          Ok(self.set_playing(panel_id, path, playing, source~))
        _ => Err("unknown progress dial '\{panel_id}/\{path}'")
      }
    SetTimeScale(scale~) => Ok(self.set_time_scale(scale, source~))
  }
}

// ---------------------------------------------------------------------------
// JSON codecs

///|
pub fn DialValue::to_json(self : DialValue) -> Json {
  match self {
    Num(n) =>
      Json::object(
        Map([("kind", Json::string("number")), ("number", Json::number(n))]),
      )
    BoolVal(b) =>
      Json::object(
        Map([("kind", Json::string("boolean")), ("boolean", Json::boolean(b))]),
      )
    StrVal(s) =>
      Json::object(
        Map([("kind", Json::string("string")), ("string", Json::string(s))]),
      )
  }
}

///|
pub fn DialValue::from_json(json : Json) -> Result[DialValue, String] {
  match json {
    Number(n, ..) => Ok(Num(n))
    True => Ok(BoolVal(true))
    False => Ok(BoolVal(false))
    String(s) => Ok(StrVal(s))
    Object(m) =>
      match
        (m.get("kind"), m.get("number"), m.get("boolean"), m.get("string")) {
        (Some(String("number")), Some(Number(n, ..)), _, _) => Ok(Num(n))
        (Some(String("boolean")), _, Some(True), _) => Ok(BoolVal(true))
        (Some(String("boolean")), _, Some(False), _) => Ok(BoolVal(false))
        (Some(String("string")), _, _, Some(String(s))) => Ok(StrVal(s))
        _ => Err("malformed dial value")
      }
    _ => Err("malformed dial value")
  }
}

///|
fn opt_num(m : Map[String, Json], k : String, v : Double?) -> Unit {
  match v {
    Some(n) => m.set(k, Json::number(n))
    None => ()
  }
}

///|
fn opt_str(m : Map[String, Json], k : String, v : String) -> Unit {
  if v != "" {
    m.set(k, Json::string(v))
  }
}

///|
pub fn DialSnapshot::to_json(self : DialSnapshot) -> Json {
  let value_row = fn(r : DialValueRow) {
    Json::object(
      Map([
        ("panelId", Json::string(r.panel_id)),
        ("path", Json::string(r.path)),
        ("value", r.value.to_json()),
      ]),
    )
  }
  let control = fn(r : DialControlRow) {
    let m : Map[String, Json] = Map([
      ("panelId", Json::string(r.panel_id)),
      ("path", Json::string(r.path)),
      ("kind", Json::string(r.kind)),
      ("label", Json::string(r.label)),
    ])
    match r.parent {
      Some(p) => m.set("parent", Json::string(p))
      None => ()
    }
    opt_num(m, "min", r.min)
    opt_num(m, "max", r.max)
    opt_num(m, "step", r.step)
    if r.options.length() > 0 {
      m.set(
        "options",
        Json::array(
          r.options.map(fn(o) {
            Json::object(
              Map([
                ("value", Json::string(o.value)),
                ("label", Json::string(o.label)),
              ]),
            )
          }),
        ),
      )
    }
    match r.default_open {
      Some(b) => m.set("defaultOpen", Json::boolean(b))
      None => ()
    }
    match r.alpha {
      Some(b) => m.set("alpha", Json::boolean(b))
      None => ()
    }
    match r.placeholder {
      Some(s) => m.set("placeholder", Json::string(s))
      None => ()
    }
    opt_str(m, "widget", r.widget)
    opt_str(m, "unit", r.unit)
    opt_str(m, "description", r.description)
    if r.attrs.length() > 0 {
      m.set(
        "attrs",
        Json::object(
          Map::from_array(r.attrs.map(fn(kv) { (kv.0, Json::string(kv.1)) })),
        ),
      )
    }
    Json::object(m)
  }
  Json::object(
    Map([
      ("revision", Json::number(self.revision.to_double())),
      ("remote", Json::boolean(self.remote)),
      (
        "panels",
        Json::array(
          self.panels.map(fn(p) {
            Json::object(
              Map([
                ("id", Json::string(p.id)),
                ("name", Json::string(p.name)),
                ("canUndo", Json::boolean(p.can_undo)),
                ("canRedo", Json::boolean(p.can_redo)),
                ("presets", Json::array(p.presets.map(Json::string))),
              ]),
            )
          }),
        ),
      ),
      ("controls", Json::array(self.controls.map(control))),
      ("values", Json::array(self.values.map(value_row))),
      ("defaults", Json::array(self.defaults.map(value_row))),
      (
        "samples",
        Json::array(
          self.samples.map(fn(r) {
            Json::object(
              Map([
                ("panelId", Json::string(r.panel_id)),
                ("path", Json::string(r.path)),
                ("values", Json::array(r.values.map(fn(n) { Json::number(n) }))),
              ]),
            )
          }),
        ),
      ),
      (
        "playing",
        Json::array(
          self.playing.map(fn(r) {
            Json::object(
              Map([
                ("panelId", Json::string(r.panel_id)),
                ("path", Json::string(r.path)),
              ]),
            )
          }),
        ),
      ),
      ("timeScale", Json::number(self.time_scale)),
    ]),
  )
}

///|
fn get_str(m : Map[String, Json], k : String) -> String? {
  match m.get(k) {
    Some(String(s)) => Some(s)
    _ => None
  }
}

///|
fn get_num(m : Map[String, Json], k : String) -> Double? {
  match m.get(k) {
    Some(Number(n, ..)) => Some(n)
    _ => None
  }
}

///|
fn get_bool(m : Map[String, Json], k : String) -> Bool? {
  match m.get(k) {
    Some(True) => Some(true)
    Some(False) => Some(false)
    _ => None
  }
}

///|
fn get_arr(m : Map[String, Json], k : String) -> Array[Json] {
  match m.get(k) {
    Some(Array(a)) => a
    _ => []
  }
}

///|
fn value_row_from_json(j : Json) -> Result[DialValueRow, String] {
  guard j is Object(m) else { Err("malformed value row") }
  guard (get_str(m, "panelId"), get_str(m, "path"), m.get("value"))
    is (Some(panel_id), Some(path), Some(v)) else {
    Err("malformed value row")
  }
  match DialValue::from_json(v) {
    Ok(value) => Ok({ panel_id, path, value, })
    Err(e) => Err(e)
  }
}

///|
fn option_from_json(j : Json) -> DialOption? {
  match j {
    String(s) => Some({ value: s, label: s, })
    Object(m) =>
      match get_str(m, "value") {
        Some(v) => Some({ value: v, label: get_str(m, "label").unwrap_or(v), })
        None => None
      }
    _ => None
  }
}

///|
pub fn DialSnapshot::from_json(json : Json) -> Result[DialSnapshot, String] {
  guard json is Object(root) else { Err("dial snapshot must be an object") }
  let panels : Array[DialPanelRow] = []
  for pj in get_arr(root, "panels") {
    guard pj is Object(m) else { return Err("malformed panel row") }
    guard (get_str(m, "id"), get_str(m, "name")) is (Some(id), Some(name)) else {
      return Err("malformed panel row")
    }
    panels.push({
      id,
      name,
      can_undo: get_bool(m, "canUndo").unwrap_or(false),
      can_redo: get_bool(m, "canRedo").unwrap_or(false),
      presets: get_arr(m, "presets").filter_map(fn(p) {
        match p {
          String(s) => Some(s)
          _ => None
        }
      }),
    })
  }
  let controls : Array[DialControlRow] = []
  for cj in get_arr(root, "controls") {
    guard cj is Object(m) else { return Err("malformed control row") }
    guard (get_str(m, "panelId"), get_str(m, "path"), get_str(m, "kind"))
      is (Some(panel_id), Some(path), Some(kind)) else {
      return Err("malformed control row")
    }
    controls.push({
      panel_id,
      path,
      kind,
      label: get_str(m, "label").unwrap_or(path),
      parent: get_str(m, "parent"),
      min: get_num(m, "min"),
      max: get_num(m, "max"),
      step: get_num(m, "step"),
      options: get_arr(m, "options").filter_map(option_from_json),
      default_open: get_bool(m, "defaultOpen"),
      alpha: get_bool(m, "alpha"),
      placeholder: get_str(m, "placeholder"),
      widget: get_str(m, "widget").unwrap_or(""),
      unit: get_str(m, "unit").unwrap_or(""),
      description: get_str(m, "description").unwrap_or(""),
      attrs: match m.get("attrs") {
        Some(Object(am)) =>
          am
          .to_array()
          .filter_map(fn(kv) {
            match kv.1 {
              String(s) => Some((kv.0, s))
              _ => None
            }
          })
        _ => []
      },
    })
  }
  let values : Array[DialValueRow] = []
  for vj in get_arr(root, "values") {
    match value_row_from_json(vj) {
      Ok(r) => values.push(r)
      Err(e) => return Err(e)
    }
  }
  let defaults : Array[DialValueRow] = []
  for vj in get_arr(root, "defaults") {
    match value_row_from_json(vj) {
      Ok(r) => defaults.push(r)
      Err(e) => return Err(e)
    }
  }
  let samples : Array[DialSampleRow] = []
  for sj in get_arr(root, "samples") {
    match sj {
      Object(sm) =>
        match (get_str(sm, "panelId"), get_str(sm, "path")) {
          (Some(panel_id), Some(path)) =>
            samples.push({
              panel_id,
              path,
              values: get_arr(sm, "values").filter_map(fn(v) {
                match v {
                  Number(n, ..) => Some(n)
                  _ => None
                }
              }),
            })
          _ => ()
        }
      _ => ()
    }
  }
  let playing : Array[DialPathRow] = []
  for pj in get_arr(root, "playing") {
    match pj {
      Object(pm) =>
        match (get_str(pm, "panelId"), get_str(pm, "path")) {
          (Some(panel_id), Some(path)) => playing.push({ panel_id, path, })
          _ => ()
        }
      _ => ()
    }
  }
  Ok({
    revision: get_num(root, "revision").unwrap_or(0.0).to_int(),
    remote: get_bool(root, "remote").unwrap_or(false),
    panels,
    controls,
    values,
    defaults,
    samples,
    playing,
    time_scale: get_num(root, "timeScale").unwrap_or(1.0),
  })
}

///|
pub fn DialCommand::to_json(self : DialCommand) -> Json {
  let obj = fn(op : String, pairs : Array[(String, Json)]) {
    let m : Map[String, Json] = Map([("op", Json::string(op))])
    for p in pairs {
      m.set(p.0, p.1)
    }
    Json::object(m)
  }
  let s = Json::string
  match self {
    SetValue(panel_id~, path~, value~, phase~) =>
      obj("set", [
        ("panelId", s(panel_id)),
        ("path", s(path)),
        ("value", value.to_json()),
        ("phase", s(phase.wire_name())),
      ])
    TriggerAction(panel_id~, path~) =>
      obj("action", [("panelId", s(panel_id)), ("path", s(path))])
    ResetValue(panel_id~, path~) =>
      obj("reset", [("panelId", s(panel_id)), ("path", s(path))])
    ResetPanel(panel_id~) => obj("reset", [("panelId", s(panel_id))])
    Undo(panel_id~) => obj("undo", [("panelId", s(panel_id))])
    Redo(panel_id~) => obj("redo", [("panelId", s(panel_id))])
    SavePreset(panel_id~, name~) =>
      obj("savePreset", [("panelId", s(panel_id)), ("name", s(name))])
    ApplyPreset(panel_id~, name~) =>
      obj("applyPreset", [("panelId", s(panel_id)), ("name", s(name))])
    DeletePreset(panel_id~, name~) =>
      obj("deletePreset", [("panelId", s(panel_id)), ("name", s(name))])
    SetValues(panel_id~, values~, phase~) =>
      obj("setMany", [
        ("panelId", s(panel_id)),
        (
          "values",
          Json::array(
            values.map(fn(kv) {
              Json::object(Map([("path", s(kv.0)), ("value", kv.1.to_json())]))
            }),
          ),
        ),
        ("phase", s(phase.wire_name())),
      ])
    SetPlaying(panel_id~, path~, playing~) =>
      obj("play", [
        ("panelId", s(panel_id)),
        ("path", s(path)),
        ("playing", Json::boolean(playing)),
      ])
    SetTimeScale(scale~) =>
      obj("timeScale", [("panelId", s("")), ("scale", Json::number(scale))])
  }
}

///|
pub fn DialCommand::from_json(json : Json) -> Result[DialCommand, String] {
  guard json is Object(m) else { Err("dial command must be an object") }
  guard get_str(m, "panelId") is Some(panel_id) else {
    Err("dial command missing panelId")
  }
  let path = get_str(m, "path")
  let name = get_str(m, "name")
  match (get_str(m, "op").unwrap_or(""), path, name) {
    ("set", Some(path), _) =>
      match m.get("value") {
        Some(v) =>
          DialValue::from_json(v).map(fn(value) {
            SetValue(
              panel_id~,
              path~,
              value~,
              phase=EditPhase::from_wire(
                get_str(m, "phase").unwrap_or("commit"),
              ),
            )
          })
        None => Err("dial set command missing value")
      }
    ("action", Some(path), _) => Ok(TriggerAction(panel_id~, path~))
    ("reset", Some(path), _) => Ok(ResetValue(panel_id~, path~))
    ("reset", None, _) => Ok(ResetPanel(panel_id~))
    ("undo", _, _) => Ok(Undo(panel_id~))
    ("redo", _, _) => Ok(Redo(panel_id~))
    ("savePreset", _, Some(name)) => Ok(SavePreset(panel_id~, name~))
    ("applyPreset", _, Some(name)) => Ok(ApplyPreset(panel_id~, name~))
    ("deletePreset", _, Some(name)) => Ok(DeletePreset(panel_id~, name~))
    ("setMany", _, _) => {
      let values : Array[(String, DialValue)] = []
      for item in get_arr(m, "values") {
        guard item is Object(im) else { return Err("malformed setMany entry") }
        guard (get_str(im, "path"), im.get("value")) is (Some(p), Some(vj)) else {
          return Err("malformed setMany entry")
        }
        match DialValue::from_json(vj) {
          Ok(v) => values.push((p, v))
          Err(e) => return Err(e)
        }
      }
      Ok(
        SetValues(
          panel_id~,
          values~,
          phase=EditPhase::from_wire(get_str(m, "phase").unwrap_or("commit")),
        ),
      )
    }
    ("play", Some(path), _) =>
      Ok(
        SetPlaying(
          panel_id~,
          path~,
          playing=get_bool(m, "playing").unwrap_or(true),
        ),
      )
    ("timeScale", _, _) =>
      match get_num(m, "scale") {
        Some(scale) => Ok(SetTimeScale(scale~))
        None => Err("dial timeScale command missing scale")
      }
    (op, _, _) => Err("unsupported dial command '\{op}'")
  }
}
