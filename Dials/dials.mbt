///|
/// Pure-MoonBit live control Dials store & filter.

///|
#derive(Eq)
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
pub(all) enum DialControlKind {
  Slider(Double, Double, Double)
  Toggle
  Choice(Array[String])
  Folder(Array[DialControlMeta])
}

///|
pub(all) struct DialControlMeta {
  path : String
  label : String
  kind : DialControlKind
}

///|
pub(all) struct DialPanel {
  id : String
  name : String
  controls : Array[DialControlMeta]
  values : Map[String, DialValue]
}

///|
pub struct DialStore {
  priv panels_map : Map[String, DialPanel]
  priv panel_order : Array[String]
}

///|
pub fn DialStore::new() -> DialStore {
  { panels_map: Map([]), panel_order: [], }
}

///|
pub fn DialStore::register_panel(
  self : DialStore,
  id~ : String,
  name~ : String,
  controls : Array[DialControlMeta],
  defaults~ : Array[(String, DialValue)] = [],
) -> Unit {
  if !self.panels_map.contains(id) {
    self.panel_order.push(id)
  }
  let values : Map[String, DialValue] = Map([])
  for kv in defaults {
    values.set(kv.0, kv.1)
  }
  self.panels_map.set(id, { id, name, controls: controls.copy(), values, })
}

///|
pub fn DialStore::set_value(
  self : DialStore,
  panel_id : String,
  path : String,
  value : DialValue,
) -> Bool {
  match self.panels_map.get(panel_id) {
    Some(panel) => {
      panel.values.set(path, value)
      true
    }
    None => false
  }
}

///|
pub fn DialStore::get_value(
  self : DialStore,
  panel_id : String,
  path : String,
) -> DialValue? {
  match self.panels_map.get(panel_id) {
    Some(panel) => panel.values.get(path)
    None => None
  }
}

///|
pub fn DialStore::panels(self : DialStore) -> Array[DialPanel] {
  let out : Array[DialPanel] = []
  for id in self.panel_order {
    match self.panels_map.get(id) {
      Some(p) => out.push(p)
      None => ()
    }
  }
  out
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
    Choice(opts) => {
      for o in opts {
        if o.to_lower().contains(needle) {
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
      Folder(children) => {
        let filtered_children = filter_controls(children, query)
        if filtered_children.length() > 0 {
          out.push({ ..ctrl, kind: Folder(filtered_children), })
        } else if control_matches(ctrl, needle) {
          out.push({ ..ctrl, kind: Folder(children), })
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
