///|
/// Pure-MoonBit live tuning model: scalar values, control metadata, panel
/// views, normalization, and recursive search filtering.

///|
#derive(Eq, Debug)
pub(all) enum DialValue {
  Num(Double)
  BoolVal(Bool)
  StrVal(String)
}

///|
pub fn DialValue::display(self : DialValue) -> String {
  match self {
    Num(n) => "\{n}"
    BoolVal(b) => if b { "true" } else { "false" }
    StrVal(s) => s
  }
}

///|
/// Wire tag of a scalar value: "number", "boolean", or "string".
pub fn DialValue::wire_kind(self : DialValue) -> String {
  match self {
    Num(_) => "number"
    BoolVal(_) => "boolean"
    StrVal(_) => "string"
  }
}

///|
pub fn DialValue::as_num(self : DialValue) -> Double? {
  match self {
    Num(n) => Some(n)
    _ => None
  }
}

///|
pub fn DialValue::as_bool(self : DialValue) -> Bool? {
  match self {
    BoolVal(b) => Some(b)
    _ => None
  }
}

///|
pub fn DialValue::as_str(self : DialValue) -> String? {
  match self {
    StrVal(s) => Some(s)
    _ => None
  }
}

///|
/// One entry of a select control: the stored `value` and its display `label`.
#derive(Eq, Debug)
pub(all) struct DialOption {
  value : String
  label : String
}

///|
pub fn DialOption::new(value : String, label? : String) -> DialOption {
  { value, label: label.unwrap_or(value), }
}

///|
/// Base control kinds. These seven kinds are the stable wire vocabulary; richer
/// editors (spring, point2d, gradient, origin, ...) are selected by the
/// `widget` hint on `DialControlMeta` and degrade to the base kind.
#derive(Eq, Debug)
pub(all) enum DialControlKind {
  Slider(min~ : Double, max~ : Double, step~ : Double)
  Toggle
  Text(placeholder~ : String)
  Color(alpha~ : Bool)
  Select(Array[DialOption])
  Action
  Folder(Array[DialControlMeta], default_open~ : Bool)
  /// Read-only live readout fed by `DialStore::push_sample`; bounds are
  /// fitted to recent samples when `None`. Holds no value.
  Monitor(min~ : Double?, max~ : Double?)
}

///|
pub fn DialControlKind::wire_kind(self : DialControlKind) -> String {
  match self {
    Slider(..) => "slider"
    Toggle => "toggle"
    Text(..) => "text"
    Color(..) => "color"
    Select(_) => "select"
    Action => "action"
    Folder(_, ..) => "folder"
    Monitor(..) => "monitor"
  }
}

///|
/// Control metadata. `path` is fully qualified (`folder.child`);
/// `default_value` is `None` for folders and actions. Empty strings mean
/// "unset" for `widget`, `unit`, and `description`.
#derive(Eq, Debug)
pub(all) struct DialControlMeta {
  path : String
  label : String
  kind : DialControlKind
  default_value : DialValue?
  widget : String
  unit : String
  description : String
  /// Widget options (`duration`, `loop`, `linked`, `decimals`, ...).
  attrs : Array[(String, String)]
}

///|
/// Widget option `key`, if set.
pub fn DialControlMeta::attr(self : DialControlMeta, key : String) -> String? {
  for kv in self.attrs {
    if kv.0 == key {
      return Some(kv.1)
    }
  }
  None
}

///|
pub fn DialControlMeta::attr_num(
  self : DialControlMeta,
  key : String,
  fallback : Double,
) -> Double {
  match self.attr(key) {
    Some(s) => @string.parse_double(s) catch { _ => fallback }
    None => fallback
  }
}

///|
pub fn DialControlMeta::attr_bool(self : DialControlMeta, key : String) -> Bool {
  self.attr(key) == Some("true")
}

///|
/// Last path segment (`a.b.c` -> `c`).
pub fn DialControlMeta::key(self : DialControlMeta) -> String {
  match self.path.rev_find(".") {
    Some(i) => self.path.clamped_view(start=i + 1).to_owned()
    None => self.path
  }
}

///|
/// Whether this control stores a value (everything except folders and actions).
pub fn DialControlMeta::holds_value(self : DialControlMeta) -> Bool {
  match self.kind {
    Folder(_, ..) | Action | Monitor(..) => false
    _ => true
  }
}

///|
pub fn DialControlMeta::children(
  self : DialControlMeta,
) -> Array[DialControlMeta] {
  match self.kind {
    Folder(children, ..) => children
    _ => []
  }
}

///|
/// Panel view shared by the local store and remote snapshots.
pub(all) struct DialPanel {
  id : String
  name : String
  controls : Array[DialControlMeta]
  values : Map[String, DialValue]
  can_undo : Bool
  can_redo : Bool
  presets : Array[String]
  /// Recent samples of monitor controls, oldest first.
  samples : Map[String, Array[Double]]
  /// Paths of progress controls currently playing.
  playing : Array[String]
}

///|
/// Current value of `path`, falling back to the control default.
pub fn DialPanel::value(self : DialPanel, path : String) -> DialValue? {
  match self.values.get(path) {
    Some(v) => Some(v)
    None =>
      match find_control(self.controls, path) {
        Some(c) => c.default_value
        None => None
      }
  }
}

///|
pub fn DialPanel::is_modified(self : DialPanel, path : String) -> Bool {
  match find_control(self.controls, path) {
    Some({ default_value: Some(d), .. }) =>
      match self.values.get(path) {
        Some(v) => v != d
        None => false
      }
    _ => false
  }
}

///|
/// Number of modified value controls under `controls` (recursive).
pub fn DialPanel::modified_count(
  self : DialPanel,
  controls? : Array[DialControlMeta],
) -> Int32 {
  let mut n = 0
  for c in flatten_controls(controls.unwrap_or(self.controls)) {
    if c.holds_value() && self.is_modified(c.path) {
      n += 1
    }
  }
  n
}

///|
/// Pre-order flattening (folders precede their children).
pub fn flatten_controls(
  controls : Array[DialControlMeta],
) -> Array[DialControlMeta] {
  let out : Array[DialControlMeta] = []
  fn go(list : Array[DialControlMeta]) {
    for c in list {
      out.push(c)
      match c.kind {
        Folder(children, ..) => go(children)
        _ => ()
      }
    }
  }

  go(controls)
  out
}

///|
pub fn find_control(
  controls : Array[DialControlMeta],
  path : String,
) -> DialControlMeta? {
  for c in controls {
    if c.path == path {
      return Some(c)
    }
    match c.kind {
      Folder(children, ..) =>
        match find_control(children, path) {
          Some(hit) => return Some(hit)
          None => ()
        }
      _ => ()
    }
  }
  None
}

///|
/// Validate and canonicalize `value` for `control`: sliders clamp and snap to
/// the step grid, selects must name an option, colors must be hex, and
/// structured text widgets (`gradient`, `list`) must hold valid JSON.
pub fn normalize_dial_value(
  control : DialControlMeta,
  value : DialValue,
) -> Result[DialValue, String] {
  match (control.kind, value) {
    (Slider(min~, max~, step~), Num(n)) =>
      match clamp_dial_number(n, Some(min), Some(max), Some(step)) {
        Some(c) => Ok(Num(round_to_decimals(c, step_decimals(step))))
        None => Err("\{control.path}: value is not a finite number")
      }
    (Slider(..), _) => Err("\{control.path}: expected a number")
    (Toggle, BoolVal(_)) => Ok(value)
    (Toggle, _) => Err("\{control.path}: expected a boolean")
    (Color(..), StrVal(s)) =>
      if is_hex_color(s) {
        Ok(StrVal(s.to_lower()))
      } else if is_css_color(s) {
        Ok(StrVal(s.trim().to_owned()))
      } else if control.attr_bool("gradient") && is_css_gradient(s) {
        Ok(StrVal(s.trim().to_owned()))
      } else {
        Err("\{control.path}: expected a CSS color")
      }
    (Color(..), _) => Err("\{control.path}: expected a color string")
    (Select(options), StrVal(s)) =>
      if control.widget == "image" || options.iter().any(fn(o) { o.value == s }) {
        Ok(value)
      } else {
        Err("\{control.path}: '\{s}' is not one of the options")
      }
    (Select(_), _) => Err("\{control.path}: expected an option string")
    (Text(..), StrVal(s)) =>
      match control.widget {
        "gradient" =>
          match decode_gradient_stops(s) {
            Ok(_) => Ok(value)
            Err(_) => Err("\{control.path}: invalid gradient stops JSON")
          }
        "list" =>
          if is_json(s) {
            Ok(value)
          } else {
            Err("\{control.path}: invalid list JSON")
          }
        "path" =>
          if s.trim().to_owned() == "" || parse_svg_path(s) is Some(_) {
            Ok(value)
          } else {
            Err("\{control.path}: invalid SVG path data")
          }
        _ => Ok(value)
      }
    (Text(..), _) => Err("\{control.path}: expected a string")
    (Action, _) | (Folder(_, ..), _) | (Monitor(..), _) =>
      Err("\{control.path}: control does not hold a value")
  }
}

///|
fn is_json(raw : String) -> Bool {
  let _ = @json.parse(raw) catch { _ => return false }
  true
}

///|
fn control_matches(control : DialControlMeta, needle : String) -> Bool {
  if control.label.to_lower().contains(needle) {
    return true
  }
  if control.path.to_lower().contains(needle) {
    return true
  }
  match control.kind {
    Select(opts) => {
      for o in opts {
        if o.value.to_lower().contains(needle) ||
          o.label.to_lower().contains(needle) {
          return true
        }
      }
      false
    }
    _ => false
  }
}

///|
/// Filter controls recursively while keeping folders that match or still have
/// matching descendants.
pub fn filter_controls(
  controls : Array[DialControlMeta],
  query : String,
) -> Array[DialControlMeta] {
  let needle = query.trim().to_owned().to_lower()
  if needle == "" {
    return controls.copy()
  }
  let out : Array[DialControlMeta] = []
  for ctrl in controls {
    match ctrl.kind {
      Folder(children, default_open~) => {
        let filtered_children = filter_controls(children, query)
        if filtered_children.length() > 0 {
          out.push({ ..ctrl, kind: Folder(filtered_children, default_open~), })
        } else if control_matches(ctrl, needle) {
          out.push(ctrl)
        }
      }
      _ => if control_matches(ctrl, needle) { out.push(ctrl) }
    }
  }
  out
}

///|
pub fn filter_panel(panel : DialPanel, query : String) -> DialPanel? {
  let needle = query.trim().to_owned().to_lower()
  if needle == "" {
    return Some(panel)
  }
  let name_hit = panel.name.to_lower().contains(needle) ||
    panel.id.to_lower().contains(needle)
  let filtered = filter_controls(panel.controls, query)
  if !name_hit && filtered.length() == 0 {
    return None
  }
  let kept = if name_hit && filtered.length() == 0 {
    panel.controls
  } else {
    filtered
  }
  Some({ ..panel, controls: kept, })
}
