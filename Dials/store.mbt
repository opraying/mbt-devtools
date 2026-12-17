///|
/// Live dial registry: ref-counted panel registration with value
/// reconciliation, normalized writes, coalesced edit sessions with undo/redo,
/// named presets, change subscriptions, and remote-watcher accounting.

///|
/// Origin of a mutation. Views use it to ignore echoes of their own edits.
#derive(Eq, Debug)
pub(all) enum DialSource {
  Local
  Remote(String)
}

///|
/// Continuous edits (drags) send `Begin` / `Update` and finish with `Commit`;
/// the whole gesture becomes one undo step. A one-shot write is `Commit`.
#derive(Eq, Debug)
pub(all) enum EditPhase {
  Begin
  Update
  Commit
}

///|
pub fn EditPhase::wire_name(self : EditPhase) -> String {
  match self {
    Begin => "begin"
    Update => "update"
    Commit => "commit"
  }
}

///|
pub fn EditPhase::from_wire(name : String) -> EditPhase {
  match name {
    "begin" => Begin
    "update" => Update
    _ => Commit
  }
}

///|
#derive(Eq, Debug)
pub(all) enum DialEventKind {
  ValueChanged
  ValuesReplaced
  PanelRegistered
  PanelUnregistered
  ActionTriggered
  PresetsChanged
  RemoteWatchers
}

///|
#derive(Eq, Debug)
pub(all) struct DialEvent {
  revision : Int32
  kind : DialEventKind
  panel_id : String
  path : String
  source : DialSource
  phase : EditPhase
}

///|
priv struct PanelState {
  mut spec : DialPanelSpec
  mut index : Map[String, DialControlMeta]
  mut values : Map[String, DialValue]
  mut refs : Int32
  undo : Array[Map[String, DialValue]]
  redo : Array[Map[String, DialValue]]
  mut editing : String?
  presets : Map[String, Map[String, DialValue]]
}

///|
priv struct Listener {
  id : Int32
  panel_id : String
  f : (DialEvent) -> Unit
}

///|
pub struct DialStore {
  priv states : Map[String, PanelState]
  priv order : Array[String]
  priv mut revision : Int32
  priv mut listeners : Array[Listener]
  priv mut next_listener : Int32
  priv mut remote_watchers : Int32
  priv undo_capacity : Int32
}

///|
pub fn DialStore::new(undo_capacity~ : Int32 = 64) -> DialStore {
  {
    states: Map([]),
    order: [],
    revision: 0,
    listeners: [],
    next_listener: 1,
    remote_watchers: 0,
    undo_capacity: if undo_capacity < 1 {
      1
    } else {
      undo_capacity
    },
  }
}

///|
fn index_controls(
  controls : Array[DialControlMeta],
) -> Map[String, DialControlMeta] {
  let m : Map[String, DialControlMeta] = Map([])
  for c in flatten_controls(controls) {
    m.set(c.path, c)
  }
  m
}

///|
fn default_values(
  index : Map[String, DialControlMeta],
) -> Map[String, DialValue] {
  let m : Map[String, DialValue] = Map([])
  for path, c in index {
    match c.default_value {
      Some(v) => m.set(path, v)
      None => ()
    }
  }
  m
}

///|
fn same_values(a : Map[String, DialValue], b : Map[String, DialValue]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for k, v in a {
    match b.get(k) {
      Some(w) if w == v => ()
      _ => return false
    }
  }
  true
}

///|
fn DialStore::emit(
  self : DialStore,
  kind : DialEventKind,
  panel_id : String,
  path : String,
  source : DialSource,
  phase : EditPhase,
) -> Unit {
  self.revision += 1
  let ev = { revision: self.revision, kind, panel_id, path, source, phase, }
  for l in self.listeners.copy() {
    if l.panel_id == "" || l.panel_id == panel_id || kind == RemoteWatchers {
      (l.f)(ev)
    }
  }
}

///|
/// Register (or re-register) a panel. Registration is ref-counted; a
/// re-registration keeps previous values that are still valid under the new
/// schema and resets everything else to the new defaults.
pub fn DialStore::register(
  self : DialStore,
  spec : DialPanelSpec,
) -> DialHandle {
  let index = index_controls(spec.controls)
  match self.states.get(spec.id) {
    Some(st) => {
      let next = default_values(index)
      for path, prev in st.values {
        match index.get(path) {
          Some(c) =>
            match normalize_dial_value(c, prev) {
              Ok(v) => next.set(path, v)
              Err(_) => ()
            }
          None => ()
        }
      }
      st.spec = spec
      st.index = index
      st.values = next
      st.refs += 1
      st.editing = None
    }
    None => {
      self.states.set(spec.id, {
        spec,
        index,
        values: default_values(index),
        refs: 1,
        undo: [],
        redo: [],
        editing: None,
        presets: Map([]),
      })
      self.order.push(spec.id)
    }
  }
  self.emit(PanelRegistered, spec.id, "", Local, Commit)
  { store: self, panel_id: spec.id, }
}

///|
/// Compatibility helper: register from an id, name, and control list.
pub fn DialStore::register_panel(
  self : DialStore,
  id~ : String,
  name~ : String,
  controls : Array[DialControlMeta],
) -> DialHandle {
  self.register({ id, name, controls, })
}

///|
/// Drop one registration; the panel disappears when its count reaches zero.
pub fn DialStore::unregister(self : DialStore, panel_id : String) -> Unit {
  match self.states.get(panel_id) {
    Some(st) => {
      st.refs -= 1
      if st.refs <= 0 {
        self.states.remove(panel_id)
        match self.order.search(panel_id) {
          Some(i) => ignore(self.order.remove(i))
          None => ()
        }
        self.emit(PanelUnregistered, panel_id, "", Local, Commit)
      }
    }
    None => ()
  }
}

///|
pub fn DialStore::has_panel(self : DialStore, panel_id : String) -> Bool {
  self.states.contains(panel_id)
}

///|
pub fn DialStore::panel_ids(self : DialStore) -> Array[String] {
  self.order.copy()
}

///|
fn DialStore::view(self : DialStore, st : PanelState) -> DialPanel {
  ignore(self)
  {
    id: st.spec.id,
    name: st.spec.name,
    controls: st.spec.controls,
    values: st.values.copy(),
    can_undo: st.undo.length() > 0,
    can_redo: st.redo.length() > 0,
    presets: st.presets.keys().collect(),
  }
}

///|
pub fn DialStore::panel(self : DialStore, panel_id : String) -> DialPanel? {
  match self.states.get(panel_id) {
    Some(st) => Some(self.view(st))
    None => None
  }
}

///|
pub fn DialStore::panels(self : DialStore) -> Array[DialPanel] {
  let out : Array[DialPanel] = []
  for id in self.order {
    match self.states.get(id) {
      Some(st) => out.push(self.view(st))
      None => ()
    }
  }
  out
}

///|
pub fn DialStore::control(
  self : DialStore,
  panel_id : String,
  path : String,
) -> DialControlMeta? {
  match self.states.get(panel_id) {
    Some(st) => st.index.get(path)
    None => None
  }
}

///|
pub fn DialStore::get_value(
  self : DialStore,
  panel_id : String,
  path : String,
) -> DialValue? {
  match self.states.get(panel_id) {
    Some(st) => st.values.get(path)
    None => None
  }
}

///|
pub fn DialStore::default_value(
  self : DialStore,
  panel_id : String,
  path : String,
) -> DialValue? {
  match self.control(panel_id, path) {
    Some(c) => c.default_value
    None => None
  }
}

///|
pub fn DialStore::is_modified(
  self : DialStore,
  panel_id : String,
  path : String,
) -> Bool {
  match (self.get_value(panel_id, path), self.default_value(panel_id, path)) {
    (Some(v), Some(d)) => v != d
    _ => false
  }
}

///|
/// Paths whose value differs from the default, in control order.
pub fn DialStore::modified_paths(
  self : DialStore,
  panel_id : String,
) -> Array[String] {
  let out : Array[String] = []
  match self.states.get(panel_id) {
    Some(st) =>
      for c in flatten_controls(st.spec.controls) {
        match (c.default_value, st.values.get(c.path)) {
          (Some(d), Some(v)) if d != v => out.push(c.path)
          _ => ()
        }
      }
    None => ()
  }
  out
}

///|
pub fn DialStore::revision(self : DialStore) -> Int32 {
  self.revision
}

///|
fn DialStore::push_undo(self : DialStore, st : PanelState) -> Unit {
  st.undo.push(st.values.copy())
  while st.undo.length() > self.undo_capacity {
    ignore(st.undo.remove(0))
  }
  st.redo.clear()
}

///|
/// Validated write. Returns `Ok(true)` when the stored value changed,
/// `Ok(false)` when it already held the normalized value, and `Err` with a
/// reason when the panel/control is unknown or the value is invalid.
pub fn DialStore::try_set_value(
  self : DialStore,
  panel_id : String,
  path : String,
  value : DialValue,
  source~ : DialSource = Local,
  phase~ : EditPhase = Commit,
) -> Result[Bool, String] {
  guard self.states.get(panel_id) is Some(st) else {
    Err("unknown dial panel '\{panel_id}'")
  }
  guard st.index.get(path) is Some(control) else {
    Err("unknown dial control '\{panel_id}/\{path}'")
  }
  let normalized = match normalize_dial_value(control, value) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let in_session = st.editing == Some(path)
  let changed = st.values.get(path) != Some(normalized)
  match phase {
    Begin | Update =>
      if !in_session {
        self.push_undo(st)
        st.editing = Some(path)
      }
    Commit => if !in_session && changed { self.push_undo(st) }
  }
  if changed {
    st.values.set(path, normalized)
  }
  if phase == Commit && in_session {
    st.editing = None
    match st.undo.last() {
      Some(top) if same_values(top, st.values) => ignore(st.undo.pop())
      _ => ()
    }
  }
  if changed || (phase == Commit && in_session) {
    self.emit(ValueChanged, panel_id, path, source, phase)
  }
  Ok(changed)
}

///|
/// Convenience write that reports only whether the value changed.
pub fn DialStore::set_value(
  self : DialStore,
  panel_id : String,
  path : String,
  value : DialValue,
  source~ : DialSource = Local,
  phase~ : EditPhase = Commit,
) -> Bool {
  match self.try_set_value(panel_id, path, value, source~, phase~) {
    Ok(changed) => changed
    Err(_) => false
  }
}

///|
fn DialStore::replace_values(
  self : DialStore,
  panel_id : String,
  st : PanelState,
  next : Map[String, DialValue],
  source : DialSource,
) -> Bool {
  if same_values(st.values, next) {
    return false
  }
  self.push_undo(st)
  st.values = next
  st.editing = None
  self.emit(ValuesReplaced, panel_id, "", source, Commit)
  true
}

///|
pub fn DialStore::reset_value(
  self : DialStore,
  panel_id : String,
  path : String,
  source~ : DialSource = Local,
) -> Bool {
  match self.default_value(panel_id, path) {
    Some(d) => self.set_value(panel_id, path, d, source~)
    None => false
  }
}

///|
/// Reset every control of a panel (or only those under `prefix`) to defaults.
pub fn DialStore::reset_panel(
  self : DialStore,
  panel_id : String,
  prefix? : String,
  source~ : DialSource = Local,
) -> Bool {
  guard self.states.get(panel_id) is Some(st) else { return false }
  let next = st.values.copy()
  for path, c in st.index {
    let hit = match prefix {
      None => true
      Some(p) => path == p || path.has_prefix(p + ".")
    }
    match c.default_value {
      Some(d) if hit => next.set(path, d)
      _ => ()
    }
  }
  self.replace_values(panel_id, st, next, source)
}

///|
pub fn DialStore::can_undo(self : DialStore, panel_id : String) -> Bool {
  match self.states.get(panel_id) {
    Some(st) => st.undo.length() > 0
    None => false
  }
}

///|
pub fn DialStore::can_redo(self : DialStore, panel_id : String) -> Bool {
  match self.states.get(panel_id) {
    Some(st) => st.redo.length() > 0
    None => false
  }
}

///|
pub fn DialStore::undo(
  self : DialStore,
  panel_id : String,
  source~ : DialSource = Local,
) -> Bool {
  guard self.states.get(panel_id) is Some(st) else { return false }
  guard st.undo.pop() is Some(prev) else { return false }
  st.redo.push(st.values)
  st.values = prev
  st.editing = None
  self.emit(ValuesReplaced, panel_id, "", source, Commit)
  true
}

///|
pub fn DialStore::redo(
  self : DialStore,
  panel_id : String,
  source~ : DialSource = Local,
) -> Bool {
  guard self.states.get(panel_id) is Some(st) else { return false }
  guard st.redo.pop() is Some(next) else { return false }
  st.undo.push(st.values)
  st.values = next
  st.editing = None
  self.emit(ValuesReplaced, panel_id, "", source, Commit)
  true
}

///|
/// Fire an action control. Returns false for unknown or non-action paths.
pub fn DialStore::trigger_action(
  self : DialStore,
  panel_id : String,
  path : String,
  source~ : DialSource = Local,
) -> Bool {
  match self.control(panel_id, path) {
    Some({ kind: Action, .. }) => {
      self.emit(ActionTriggered, panel_id, path, source, Commit)
      true
    }
    _ => false
  }
}

///|
/// Store the panel's current values under `name` (overwrites).
pub fn DialStore::save_preset(
  self : DialStore,
  panel_id : String,
  name : String,
  source~ : DialSource = Local,
) -> Bool {
  guard self.states.get(panel_id) is Some(st) else { return false }
  if name.trim().to_owned() == "" {
    return false
  }
  st.presets.set(name, st.values.copy())
  self.emit(PresetsChanged, panel_id, name, source, Commit)
  true
}

///|
pub fn DialStore::apply_preset(
  self : DialStore,
  panel_id : String,
  name : String,
  source~ : DialSource = Local,
) -> Bool {
  guard self.states.get(panel_id) is Some(st) else { return false }
  guard st.presets.get(name) is Some(saved) else { return false }
  let next = default_values(st.index)
  for path, v in saved {
    match st.index.get(path) {
      Some(c) =>
        match normalize_dial_value(c, v) {
          Ok(n) => next.set(path, n)
          Err(_) => ()
        }
      None => ()
    }
  }
  self.replace_values(panel_id, st, next, source)
}

///|
pub fn DialStore::delete_preset(
  self : DialStore,
  panel_id : String,
  name : String,
  source~ : DialSource = Local,
) -> Bool {
  guard self.states.get(panel_id) is Some(st) else { return false }
  if !st.presets.contains(name) {
    return false
  }
  st.presets.remove(name)
  self.emit(PresetsChanged, panel_id, name, source, Commit)
  true
}

///|
pub fn DialStore::preset_names(
  self : DialStore,
  panel_id : String,
) -> Array[String] {
  match self.states.get(panel_id) {
    Some(st) => st.presets.keys().collect()
    None => []
  }
}

///|
/// Subscribe to store events (optionally only one panel's). Returns a disposer.
pub fn DialStore::subscribe(
  self : DialStore,
  listener : (DialEvent) -> Unit,
  panel_id~ : String = "",
) -> () -> Unit {
  let id = self.next_listener
  self.next_listener += 1
  self.listeners.push({ id, panel_id, f: listener, })
  fn() { self.listeners = self.listeners.filter(fn(l) { l.id != id }) }
}

///|
/// Count a remote client (e.g. a devtools console) watching this store.
/// Returns a disposer that releases the watcher.
pub fn DialStore::add_remote_watcher(self : DialStore) -> () -> Unit {
  self.remote_watchers += 1
  self.emit(RemoteWatchers, "", "", Local, Commit)
  let mut released = false
  fn() {
    if !released {
      released = true
      self.remote_watchers -= 1
      self.emit(RemoteWatchers, "", "", Local, Commit)
    }
  }
}

///|
pub fn DialStore::remote_attached(self : DialStore) -> Bool {
  self.remote_watchers > 0
}

///|
/// Typed accessor for one registered panel; cheap to copy and hold in app state.
pub struct DialHandle {
  store : DialStore
  panel_id : String
}

///|
pub fn DialHandle::value(self : DialHandle, path : String) -> DialValue? {
  self.store.get_value(self.panel_id, path)
}

///|
pub fn DialHandle::num(
  self : DialHandle,
  path : String,
  fallback~ : Double = 0.0,
) -> Double {
  match self.store.get_value(self.panel_id, path) {
    Some(Num(n)) => n
    _ => fallback
  }
}

///|
pub fn DialHandle::int(
  self : DialHandle,
  path : String,
  fallback~ : Int32 = 0,
) -> Int32 {
  match self.store.get_value(self.panel_id, path) {
    Some(Num(n)) => n.round().to_int()
    _ => fallback
  }
}

///|
pub fn DialHandle::bool(
  self : DialHandle,
  path : String,
  fallback~ : Bool = false,
) -> Bool {
  match self.store.get_value(self.panel_id, path) {
    Some(BoolVal(b)) => b
    _ => fallback
  }
}

///|
pub fn DialHandle::str(
  self : DialHandle,
  path : String,
  fallback~ : String = "",
) -> String {
  match self.store.get_value(self.panel_id, path) {
    Some(StrVal(s)) => s
    _ => fallback
  }
}

///|
pub fn DialHandle::point2d(
  self : DialHandle,
  path : String,
) -> (Double, Double) {
  (self.num(path + ".x"), self.num(path + ".y"))
}

///|
pub fn DialHandle::vec3(
  self : DialHandle,
  path : String,
) -> (Double, Double, Double) {
  (self.num(path + ".x"), self.num(path + ".y"), self.num(path + ".z"))
}

///|
/// `(mass, tension, friction)` of a `spring` dial.
pub fn DialHandle::spring(
  self : DialHandle,
  path : String,
) -> (Double, Double, Double) {
  (
    self.num(path + ".mass", fallback=1.0),
    self.num(path + ".tension", fallback=170.0),
    self.num(path + ".friction", fallback=26.0),
  )
}

///|
/// Normalized `(r, g, b, a)` of a color dial (opaque black when unset).
pub fn DialHandle::rgba(
  self : DialHandle,
  path : String,
) -> (Double, Double, Double, Double) {
  parse_hex_color(self.str(path)).unwrap_or((0.0, 0.0, 0.0, 1.0))
}

///|
pub fn DialHandle::set(
  self : DialHandle,
  path : String,
  value : DialValue,
) -> Bool {
  self.store.set_value(self.panel_id, path, value)
}

///|
pub fn DialHandle::set_num(
  self : DialHandle,
  path : String,
  value : Double,
) -> Bool {
  self.set(path, Num(value))
}

///|
pub fn DialHandle::set_bool(
  self : DialHandle,
  path : String,
  value : Bool,
) -> Bool {
  self.set(path, BoolVal(value))
}

///|
pub fn DialHandle::set_str(
  self : DialHandle,
  path : String,
  value : String,
) -> Bool {
  self.set(path, StrVal(value))
}

///|
pub fn DialHandle::reset(self : DialHandle) -> Bool {
  self.store.reset_panel(self.panel_id)
}

///|
pub fn DialHandle::unregister(self : DialHandle) -> Unit {
  self.store.unregister(self.panel_id)
}

///|
/// Called after any value change of this panel (local or remote).
pub fn DialHandle::on_change(
  self : DialHandle,
  f : (DialEvent) -> Unit,
) -> () -> Unit {
  self.store.subscribe(
    fn(ev) {
      match ev.kind {
        ValueChanged | ValuesReplaced => f(ev)
        _ => ()
      }
    },
    panel_id=self.panel_id,
  )
}

///|
/// Called when the action at `path` is triggered (locally or remotely).
pub fn DialHandle::on_action(
  self : DialHandle,
  path : String,
  f : () -> Unit,
) -> () -> Unit {
  self.store.subscribe(
    fn(ev) { if ev.kind == ActionTriggered && ev.path == path { f() } },
    panel_id=self.panel_id,
  )
}
