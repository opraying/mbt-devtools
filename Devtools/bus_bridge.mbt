///|
/// Pure-MoonBit process-wide DevTools target bus (`DbgTargetBus`) +
/// `dbg_transport` bridge.
///
/// Manages monotonic target IDs, active `current_target` / `primary_target`,
/// bounded inbound/outbound line queues (cap 1024), HMR `succeed_target`
/// generation bumps, and per-target `CdpScriptCache` to answer
/// `Debugger.getScriptSource` while paused.

///|
pub const DBG_QUEUE_CAP : Int32 = 1024

///|
fn trim_dbg_line(line : String) -> String {
  let mut end = line.length()
  while end > 0 && (line[end - 1] == '\n' || line[end - 1] == '\r') {
    end = end - 1
  }
  if end == 0 {
    ""
  } else if end == line.length() {
    line
  } else {
    line[:end].to_owned()
  }
}

///|
priv struct BoundedLineQueue {
  cap : Int32
  mut items : Array[String]
  mut head : Int32
  mut dropped : Int32
}

///|
fn BoundedLineQueue::new(cap : Int32) -> BoundedLineQueue {
  { cap, items: [], head: 0, dropped: 0, }
}

///|
fn BoundedLineQueue::len(self : BoundedLineQueue) -> Int32 {
  self.items.length() - self.head
}

///|
fn BoundedLineQueue::push(self : BoundedLineQueue, line : String) -> Bool {
  let trimmed = trim_dbg_line(line)
  if trimmed == "" {
    return false
  }
  if self.len() >= self.cap {
    self.dropped = self.dropped + 1
    return false
  }
  self.items.push(trimmed)
  true
}

///|
fn BoundedLineQueue::pop(self : BoundedLineQueue) -> String? {
  if self.head >= self.items.length() {
    return None
  }
  let item = self.items[self.head]
  self.head = self.head + 1
  if self.head == self.items.length() {
    self.items = []
    self.head = 0
  } else if self.head >= 64 && self.head * 2 >= self.items.length() {
    let rest : Array[String] = []
    let mut i = self.head
    while i < self.items.length() {
      rest.push(self.items[i])
      i = i + 1
    }
    self.items = rest
    self.head = 0
  }
  Some(item)
}

///|
priv struct DbgTargetSlot {
  mut generation : Int32
  mut routed : Bool
  inbound : BoundedLineQueue
  outbound : BoundedLineQueue
  scripts : CdpScriptCache
}

///|
pub struct DbgTargetBus {
  priv mut next_id : Int64
  priv mut current_target : Int64
  priv mut primary_target : Int64
  priv targets : Map[Int64, DbgTargetSlot]
  priv mut open_order : Array[Int64]
}

///|
pub fn DbgTargetBus::new() -> DbgTargetBus {
  {
    next_id: 1L,
    current_target: 0L,
    primary_target: 0L,
    targets: Map([]),
    open_order: [],
  }
}

///|
pub fn DbgTargetBus::reset(self : DbgTargetBus) -> Unit {
  self.next_id = 1L
  self.current_target = 0L
  self.primary_target = 0L
  self.targets.clear()
  self.open_order = []
}

///|
pub fn DbgTargetBus::open_target(self : DbgTargetBus) -> Int64 {
  let mut id = self.next_id
  if id <= 0L {
    id = 1L
  }
  self.next_id = id + 1L
  if self.next_id <= 0L {
    self.next_id = 1L
  }
  let slot : DbgTargetSlot = {
    generation: 1,
    routed: false,
    inbound: BoundedLineQueue::new(DBG_QUEUE_CAP),
    outbound: BoundedLineQueue::new(DBG_QUEUE_CAP),
    scripts: CdpScriptCache::new(),
  }
  self.targets.set(id, slot)
  self.open_order.push(id)
  if self.primary_target == 0L {
    self.primary_target = id
  }
  id
}

///|
pub fn DbgTargetBus::close_target(self : DbgTargetBus, target : Int64) -> Bool {
  if !self.targets.contains(target) {
    return false
  }
  self.targets.remove(target)
  let next_order : Array[Int64] = []
  let mut i = 0
  while i < self.open_order.length() {
    if self.open_order[i] != target {
      next_order.push(self.open_order[i])
    }
    i = i + 1
  }
  self.open_order = next_order
  if self.current_target == target {
    self.current_target = 0L
  }
  if self.primary_target == target {
    self.primary_target = if self.open_order.length() > 0 {
      self.open_order[0]
    } else {
      0L
    }
  }
  true
}

///|
pub fn DbgTargetBus::is_open(self : DbgTargetBus, target : Int64) -> Bool {
  self.targets.contains(target)
}

///|
pub fn DbgTargetBus::enter_target(self : DbgTargetBus, target : Int64) -> Int64 {
  let previous = self.current_target
  if target == 0L || self.targets.contains(target) {
    self.current_target = target
  }
  previous
}

///|
pub fn DbgTargetBus::current_target(self : DbgTargetBus) -> Int64 {
  self.current_target
}

///|
pub fn DbgTargetBus::primary_target(self : DbgTargetBus) -> Int64 {
  self.primary_target
}

///|
pub fn DbgTargetBus::route_target(self : DbgTargetBus, target : Int64) -> Bool {
  match self.targets.get(target) {
    None => false
    Some(slot) => {
      slot.routed = true
      true
    }
  }
}

///|
pub fn DbgTargetBus::is_routed(self : DbgTargetBus, target : Int64) -> Bool {
  match self.targets.get(target) {
    None => false
    Some(slot) => slot.routed
  }
}

///|
pub fn DbgTargetBus::generation(self : DbgTargetBus, target : Int64) -> Int32 {
  match self.targets.get(target) {
    None => 0
    Some(slot) => slot.generation
  }
}

///|
/// Preserve `targetId` across HMR reloads while bumping reload generation and
/// clearing stale cached scripts from the retired guest generation.
pub fn DbgTargetBus::succeed_target(
  self : DbgTargetBus,
  target : Int64,
) -> Int32? {
  match self.targets.get(target) {
    None => None
    Some(slot) => {
      slot.generation = slot.generation + 1
      slot.scripts.clear()
      Some(slot.generation)
    }
  }
}

///|
pub fn DbgTargetBus::push_inbound(
  self : DbgTargetBus,
  target : Int64,
  line : String,
) -> Bool {
  match self.targets.get(target) {
    None => false
    Some(slot) => slot.inbound.push(line)
  }
}

///|
pub fn DbgTargetBus::take_inbound(
  self : DbgTargetBus,
  target : Int64,
) -> String? {
  match self.targets.get(target) {
    None => None
    Some(slot) => slot.inbound.pop()
  }
}

///|
pub fn DbgTargetBus::inbound_len(self : DbgTargetBus, target : Int64) -> Int32 {
  match self.targets.get(target) {
    None => 0
    Some(slot) => slot.inbound.len()
  }
}

///|
pub fn DbgTargetBus::inbound_dropped(
  self : DbgTargetBus,
  target : Int64,
) -> Int32 {
  match self.targets.get(target) {
    None => 0
    Some(slot) => slot.inbound.dropped
  }
}

///|
pub fn DbgTargetBus::push_engine_outbound(
  self : DbgTargetBus,
  target : Int64,
  line : String,
) -> Bool {
  match self.targets.get(target) {
    None => false
    Some(slot) => slot.outbound.push(line)
  }
}

///|
pub fn DbgTargetBus::take_outbound(
  self : DbgTargetBus,
  target : Int64,
) -> String? {
  match self.targets.get(target) {
    None => None
    Some(slot) => slot.outbound.pop()
  }
}

///|
pub fn DbgTargetBus::outbound_len(self : DbgTargetBus, target : Int64) -> Int32 {
  match self.targets.get(target) {
    None => 0
    Some(slot) => slot.outbound.len()
  }
}

///|
pub fn DbgTargetBus::outbound_dropped(
  self : DbgTargetBus,
  target : Int64,
) -> Int32 {
  match self.targets.get(target) {
    None => 0
    Some(slot) => slot.outbound.dropped
  }
}

///|
pub fn DbgTargetBus::cache_script(
  self : DbgTargetBus,
  target : Int64,
  script_id : String,
  url : String,
  source : String,
) -> Bool {
  match self.targets.get(target) {
    None => false
    Some(slot) => slot.scripts.put(script_id, url, source)
  }
}

///|
pub fn DbgTargetBus::script_source(
  self : DbgTargetBus,
  target : Int64,
  script_id : String,
) -> String? {
  match self.targets.get(target) {
    None => None
    Some(slot) => slot.scripts.get_source(script_id)
  }
}

///|
pub fn DbgTargetBus::script_cache(
  self : DbgTargetBus,
  target : Int64,
) -> CdpScriptCache? {
  match self.targets.get(target) {
    None => None
    Some(slot) => Some(slot.scripts)
  }
}

///|
pub fn DbgTargetBus::answer_get_script_source(
  self : DbgTargetBus,
  target : Int64,
  id_json : String,
  script_id : String,
) -> String? {
  match self.targets.get(target) {
    None => None
    Some(slot) => slot.scripts.answer_get_script_source_json(id_json, script_id)
  }
}

///|
/// If `line` is a CDP `Debugger.getScriptSource` request and `target` holds the
/// script in its `CdpScriptCache`, return the serialized JSON-RPC reply so the
/// caller can answer immediately even when the engine is paused.
pub fn DbgTargetBus::try_answer_script_source_line(
  self : DbgTargetBus,
  target : Int64,
  line : String,
) -> String? {
  let slot = match self.targets.get(target) {
    None => return None
    Some(s) => s
  }
  let parsed = @json.parse(line) catch { _ => return None }
  let fields = match parsed {
    Object(m) => m
    _ => return None
  }
  guard fields.get("method") is Some(String("Debugger.getScriptSource")) else {
    return None
  }
  let id_json = match fields.get("id") {
    Some(id_val) => id_val.stringify()
    None => return None
  }
  let script_id = match fields.get("params") {
    Some(Object(p)) =>
      match p.get("scriptId") {
        Some(String(sid)) => sid
        _ => return None
      }
    _ => return None
  }
  slot.scripts.answer_get_script_source_json(id_json, script_id)
}

///|
let dbg_target_bus : DbgTargetBus = DbgTargetBus::new()

///|
pub fn dbg_open_target() -> Int64 {
  dbg_target_bus.open_target()
}

///|
pub fn dbg_close_target(target : Int64) -> Bool {
  dbg_target_bus.close_target(target)
}

///|
pub fn dbg_enter_target(target : Int64) -> Int64 {
  dbg_target_bus.enter_target(target)
}

///|
pub fn dbg_current_target() -> Int64 {
  dbg_target_bus.current_target()
}

///|
pub fn dbg_primary_target() -> Int64 {
  dbg_target_bus.primary_target()
}

///|
pub fn dbg_route_target(target : Int64) -> Bool {
  dbg_target_bus.route_target(target)
}

///|
pub fn dbg_succeed_target(target_id : Int64) -> Int32? {
  dbg_target_bus.succeed_target(target_id)
}

///|
pub fn dbg_target_generation(target_id : Int64) -> Int32 {
  dbg_target_bus.generation(target_id)
}

///|
pub fn dbg_push_inbound(target : Int64, line : String) -> Bool {
  dbg_target_bus.push_inbound(target, line)
}

///|
pub fn dbg_take_inbound(target : Int64) -> String? {
  dbg_target_bus.take_inbound(target)
}

///|
pub fn dbg_push_engine_outbound(target : Int64, line : String) -> Bool {
  dbg_target_bus.push_engine_outbound(target, line)
}

///|
pub fn dbg_take_outbound(target : Int64) -> String? {
  dbg_target_bus.take_outbound(target)
}

///|
pub fn dbg_cache_script(
  target : Int64,
  script_id : String,
  url : String,
  source : String,
) -> Bool {
  dbg_target_bus.cache_script(target, script_id, url, source)
}

///|
pub fn dbg_get_script_source(target : Int64, script_id : String) -> String? {
  dbg_target_bus.script_source(target, script_id)
}

///|
pub fn dbg_try_answer_script_source_line(
  target : Int64,
  line : String,
) -> String? {
  dbg_target_bus.try_answer_script_source_line(target, line)
}

///|
pub fn dbg_bus_reset() -> Unit {
  dbg_target_bus.reset()
}

///|
/// Drain engine→host outbound into `dbg_push_inbox` for `__dbgPoll`.
pub fn dbg_sync_from_native(target : Int64) -> Unit {
  if target <= 0L {
    return
  }
  while dbg_take_outbound(target) is Some(line) {
    dbg_push_inbox(line)
  }
}

///|
/// Drain leftover outbox into target inbound (Memory CDP already drained).
pub fn dbg_flush_to_native(target : Int64) -> Unit {
  native_drain_dbg_outbox()
  let lines = dbg_outbox_take()
  let mut i = 0
  while i < lines.length() {
    dbg_append_line_to_native(target, lines[i])
    i = i + 1
  }
}

///|
/// Open a dbg target and enter it (product mount).
pub fn dbg_bind_product_target() -> Int64 {
  let t = dbg_open_target()
  let _ = dbg_enter_target(t)
  t
}

///|
pub fn dbg_append_line_to_native(target : Int64, line : String) -> Unit {
  if target <= 0L {
    return
  }
  let _ = dbg_push_inbound(target, line)
}
