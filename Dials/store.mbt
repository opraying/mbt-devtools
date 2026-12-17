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
  /// A monitor received a sample (`DialStore::push_sample`).
  Sampled
  /// A progress control started or stopped playing.
  PlaybackChanged
  /// The store-wide playback speed changed.
  TimeScaleChanged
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
  samples : Map[String, Array[Double]]
  playing : Array[String]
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
  priv mut time_scale : Double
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
    time_scale: 1.0,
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
      let keep = st.playing.filter(fn(p) { index.contains(p) })
      st.playing.clear()
      st.playing.append(keep)
      for path in st.samples.keys().collect() {
        if !index.contains(path) {
          st.samples.remove(path)
        }
      }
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
        samples: Map([]),
        playing: [],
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
    samples: st.samples.map(fn(_, v) { v.copy() }),
    playing: st.playing.copy(),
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
/// Validated atomic write of several values of one panel (one undo entry,
/// one edit session for `Begin`/`Update` phases). Emits `ValueChanged` per
/// changed path. All values are validated before any is written.
pub fn DialStore::try_set_values(
  self : DialStore,
  panel_id : String,
  values : Array[(String, DialValue)],
  source~ : DialSource = Local,
  phase~ : EditPhase = Commit,
) -> Result[Bool, String] {
  guard self.states.get(panel_id) is Some(st) else {
    Err("unknown dial panel '\{panel_id}'")
  }
  let normalized : Array[(String, DialValue)] = []
  for kv in values {
    guard st.index.get(kv.0) is Some(control) else {
      return Err("unknown dial control '\{panel_id}/\{kv.0}'")
    }
    match normalize_dial_value(control, kv.1) {
      Ok(v) => normalized.push((kv.0, v))
      Err(e) => return Err(e)
    }
  }
  if normalized.length() == 0 {
    return Ok(false)
  }
  let key = normalized.map(fn(kv) { kv.0 }).iter().join("\u{1}")
  let in_session = st.editing == Some(key)
  let changed_paths = normalized
    .filter(fn(kv) { st.values.get(kv.0) != Some(kv.1) })
    .map(fn(kv) { kv.0 })
  let changed = changed_paths.length() > 0
  match phase {
    Begin | Update =>
      if !in_session {
        self.push_undo(st)
        st.editing = Some(key)
      }
    Commit => if !in_session && changed { self.push_undo(st) }
  }
  for kv in normalized {
    st.values.set(kv.0, kv.1)
  }
  if phase == Commit && in_session {
    st.editing = None
    match st.undo.last() {
      Some(top) if same_values(top, st.values) => ignore(st.undo.pop())
      _ => ()
    }
  }
  if changed {
    for p in changed_paths {
      self.emit(ValueChanged, panel_id, p, source, phase)
    }
  } else if phase == Commit && in_session {
    self.emit(ValueChanged, panel_id, normalized[0].0, source, phase)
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
/// Append a sample to the monitor at `path` (keeps the newest `history`
/// samples, 60 by default). Samples never enter values, presets or undo.
pub fn DialStore::push_sample(
  self : DialStore,
  panel_id : String,
  path : String,
  value : Double,
) -> Bool {
  guard self.states.get(panel_id) is Some(st) else { return false }
  guard st.index.get(path) is Some(c) else { return false }
  guard c.kind is Monitor(..) else { return false }
  if value.is_nan() || value.is_inf() {
    return false
  }
  let cap = c.attr_num("history", 60.0).to_int().max(2)
  let buf = match st.samples.get(path) {
    Some(b) => b
    None => {
      let b : Array[Double] = []
      st.samples.set(path, b)
      b
    }
  }
  buf.push(value)
  while buf.length() > cap {
    ignore(buf.remove(0))
  }
  self.emit(Sampled, panel_id, path, Local, Update)
  true
}

///|
pub fn DialStore::samples(
  self : DialStore,
  panel_id : String,
  path : String,
) -> Array[Double] {
  match self.states.get(panel_id) {
    Some(st) => st.samples.get(path).map(fn(b) { b.copy() }).unwrap_or([])
    None => []
  }
}

///|
fn is_progress(c : DialControlMeta) -> Bool {
  c.widget == "progress" && c.kind is Slider(..)
}

///|
/// Start or stop playback of a progress control. Playing from the end
/// restarts at 0. Advance with `DialStore::tick`.
pub fn DialStore::set_playing(
  self : DialStore,
  panel_id : String,
  path : String,
  playing : Bool,
  source~ : DialSource = Local,
) -> Bool {
  guard self.states.get(panel_id) is Some(st) else { return false }
  guard st.index.get(path) is Some(c) else { return false }
  guard is_progress(c) else { return false }
  let now = st.playing.contains(path)
  if now == playing {
    return false
  }
  if playing {
    st.playing.push(path)
    match st.values.get(path) {
      Some(Num(v)) if v >= 1.0 => {
        st.values.set(path, Num(0.0))
        self.emit(ValueChanged, panel_id, path, source, Update)
      }
      _ => ()
    }
  } else {
    st.playing.retain(fn(p) { p != path })
  }
  self.emit(PlaybackChanged, panel_id, path, source, Commit)
  true
}

///|
pub fn DialStore::is_playing(
  self : DialStore,
  panel_id : String,
  path : String,
) -> Bool {
  match self.states.get(panel_id) {
    Some(st) => st.playing.contains(path)
    None => false
  }
}

///|
/// Store-wide playback speed for progress controls (1, 0.25, 0.05, ...).
pub fn DialStore::time_scale(self : DialStore) -> Double {
  self.time_scale
}

///|
pub fn DialStore::set_time_scale(
  self : DialStore,
  scale : Double,
  source~ : DialSource = Local,
) -> Bool {
  let s = if scale.is_nan() || scale <= 0.0 { 1.0 } else { scale }
  if s == self.time_scale {
    return false
  }
  self.time_scale = s
  self.emit(TimeScaleChanged, "", "", source, Commit)
  true
}

///|
/// Advance playing progress controls by `dt` seconds (scaled by
/// `time_scale`). Hosts call this from their frame loop. Playback writes
/// bypass undo. Returns true when any value moved.
pub fn DialStore::tick(self : DialStore, dt : Double) -> Bool {
  if dt <= 0.0 || dt.is_nan() {
    return false
  }
  let mut moved = false
  for panel_id in self.order.copy() {
    guard self.states.get(panel_id) is Some(st) else { continue }
    for path in st.playing.copy() {
      guard st.index.get(path) is Some(c) else { continue }
      let duration = c.attr_num("duration", 1.0).max(0.001)
      let looping = c.attr_bool("loop")
      let cur = match st.values.get(path) {
        Some(Num(v)) => v
        _ => 0.0
      }
      let mut next = cur + dt * self.time_scale / duration
      let mut stop = false
      if next >= 1.0 {
        if looping {
          next = next - next.floor()
        } else {
          next = 1.0
          stop = true
        }
      }
      st.values.set(path, Num(next))
      moved = true
      self.emit(ValueChanged, panel_id, path, Local, Update)
      if stop {
        st.playing.retain(fn(p) { p != path })
        self.emit(PlaybackChanged, panel_id, path, Local, Commit)
      }
    }
  }
  moved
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
  match self.transition(path) {
    Spring(mass~, stiffness~, damping~, ..) => (mass, stiffness, damping)
    Easing(..) =>
      (
        self.num(path + ".mass", fallback=1.0),
        self.num(path + ".tension", fallback=170.0),
        self.num(path + ".friction", fallback=26.0),
      )
  }
}

///|
/// Normalized `(r, g, b, a)` of a color dial (opaque black when unset).
pub fn DialHandle::rgba(
  self : DialHandle,
  path : String,
) -> (Double, Double, Double, Double) {
  let s = self.str(path)
  match parse_css_color(s) {
    Some(c) => c
    None =>
      match parse_css_gradient(s) {
        Some(g) => g.sample(0.0)
        None => (0.0, 0.0, 0.0, 1.0)
      }
  }
}

///|
/// Gradient of a fill dial (a solid color becomes a single-color ramp).
pub fn DialHandle::gradient(self : DialHandle, path : String) -> DialGradient? {
  let s = self.str(path)
  match parse_css_gradient(s) {
    Some(g) => Some(g)
    None =>
      if is_css_color(s) {
        Some({
          kind: Linear,
          angle: 180.0,
          cx: 0.5,
          cy: 0.5,
          stops: [{ color: s, position: 0.0, }, { color: s, position: 1.0, }],
        })
      } else {
        None
      }
  }
}

///|
/// `(lo, hi)` of a `range` dial.
pub fn DialHandle::range(self : DialHandle, path : String) -> (Double, Double) {
  (self.num(path + ".lo"), self.num(path + ".hi"))
}

///|
/// Components of a `vector` dial (2-4 axes, in axis order).
pub fn DialHandle::vector(self : DialHandle, path : String) -> Array[Double] {
  let out : Array[Double] = []
  match self.store.control(self.panel_id, path) {
    Some(c) =>
      for child in c.children() {
        out.push(self.num(child.path))
      }
    None => ()
  }
  out
}

///|
/// Parsed path of a `path` dial.
pub fn DialHandle::path(self : DialHandle, path : String) -> DialPath? {
  parse_svg_path(self.str(path))
}

///|
/// Spring or easing described by a transition dial (`spring`, `easing` or
/// `transition`). Time-mode springs resolve to physics parameters.
pub fn DialHandle::transition(
  self : DialHandle,
  path : String,
) -> DialTransition {
  let mode = self.str(path + ".mode", fallback="")
  let widget = match self.store.control(self.panel_id, path) {
    Some(c) => c.widget
    None => ""
  }
  let easing = mode == "easing" || (mode == "" && widget == "easing")
  if easing {
    Easing(
      duration=self.num(path + ".duration", fallback=0.3),
      x1=self.num(path + ".x1", fallback=0.25),
      y1=self.num(path + ".y1", fallback=0.1),
      x2=self.num(path + ".x2", fallback=0.25),
      y2=self.num(path + ".y2", fallback=1.0),
    )
  } else if mode == "time" {
    let mass = self.num(path + ".mass", fallback=1.0)
    let duration = self.num(path + ".duration", fallback=0.5)
    let bounce = self.num(path + ".bounce", fallback=0.2)
    let (stiffness, damping) = spring_from_duration(duration, bounce, mass~)
    Spring(mass~, stiffness~, damping~, duration~, bounce~)
  } else {
    let mass = self.num(path + ".mass", fallback=1.0)
    let stiffness = self.num(path + ".tension", fallback=170.0)
    let damping = self.num(path + ".friction", fallback=26.0)
    let (duration, bounce) = spring_duration_from_physics(
      mass, stiffness, damping,
    )
    Spring(mass~, stiffness~, damping~, duration~, bounce~)
  }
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
