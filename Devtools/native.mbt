///|
/// Memory stand-in for the native panels.
/// Groups + Network ingest + FakeFrames capture/chunk + Memory CDP inject
/// bus. AppKit/`holt-present` FrameSource + Hermes CDPAgent stay Keep-Rust.

///|
/// One Network.requestWillBeSent row kept per target.
pub(all) struct NativeNetworkEntry {
  request_id : String
  http_method : String
  url : String
}

///|
/// Typed native-panel Memory state fed from DevTools bus lines.
pub(all) struct NativePanels {
  has_frames : Bool
  mut entries : Map[String, Array[NativeNetworkEntry]]
}

///|
pub fn NativePanels::new(has_frames : Bool) -> NativePanels {
  { has_frames, entries: Map([]), }
}

///|
/// Panel groups served here (Screenshot only with a frame source).
/// Cap names are lowercase Memory stand-ins (`network`, …).
pub fn native_groups(has_frames : Bool) -> Array[String] {
  let groups = ["network", "performance", "observe", "debugger"]
  if has_frames {
    groups.push("screenshot")
  }
  groups
}

///|
pub fn NativePanels::groups(self : NativePanels) -> Array[String] {
  native_groups(self.has_frames)
}

///|
/// Agent-facing capability list intent: native groups + Trees always.
pub fn agent_capabilities(has_frames : Bool) -> Array[String] {
  let caps = native_groups(has_frames)
  caps.push("trees")
  caps
}

///|
fn native_groups_has(groups : Array[String], name : String) -> Bool {
  let mut i = 0
  while i < groups.length() {
    if groups[i] == name {
      return true
    }
    i = i + 1
  }
  false
}

///|
/// True when the bus line is one NativePanels reduces (filter only).
fn native_line_interesting(line : String) -> Bool {
  line.contains("\"method\":\"Network.") ||
  line.contains("\"method\":\"Performance.metrics\"") ||
  line.contains("\"method\":\"Holt.") ||
  line.contains("\"method\":\"Debugger.")
}

///|
/// HTTP method inside nested `"request":{...}` (outer CDP method comes first).
fn native_request_http_method(line : String) -> String {
  match line.find("\"request\":") {
    None => "GET"
    Some(at) => {
      let rest = line[at:].to_owned()
      match json_string_field(rest, "method") {
        None => "GET"
        Some(m) => m
      }
    }
  }
}

///|
/// Ingest one DevTools bus line for `target`. Noise is dropped; only
/// `Network.requestWillBeSent` appends a Memory network entry.
pub fn NativePanels::ingest(
  self : NativePanels,
  target : String,
  line : String,
) -> Unit {
  if !native_line_interesting(line) {
    return
  }
  if !line.contains("\"method\":\"Network.requestWillBeSent\"") {
    return
  }
  let request_id = match json_string_field(line, "requestId") {
    None => return
    Some(id) => id
  }
  let url = match json_string_field(line, "url") {
    None => ""
    Some(u) => u
  }
  let http_method = native_request_http_method(line)
  let entry : NativeNetworkEntry = { request_id, http_method, url, }
  match self.entries.get(target) {
    None => self.entries.set(target, [entry])
    Some(list) => {
      list.push(entry)
      self.entries.set(target, list)
    }
  }
  native_notify_network(entry)
}

///|
pub fn NativePanels::entries_for(
  self : NativePanels,
  target : String,
) -> Array[NativeNetworkEntry] {
  match self.entries.get(target) {
    None => []
    Some(list) => list
  }
}

///|
/// Clear network history for one target (or all when `target` is empty).
pub fn NativePanels::clear_requests(
  self : NativePanels,
  target : String,
) -> Unit {
  if target == "" {
    self.entries = Map([])
  } else {
    self.entries.remove(target)
  }
}

///|
/// Cheap generated-layout presence check (Network group name + fingerprint).
fn native_layout_ok() -> Bool {
  let g = network_group()
  g.name == "Network" && g.fingerprint == NETWORK_FINGERPRINT
}

///|
/// Image format tag (Memory; mirrors generated ImageFormat literals).
pub let native_image_png : String = "png"

///|
/// Image format tag for raw RGBA.
pub let native_image_rgba : String = "rgba"

///|
/// One captured frame (Rust `CapturedFrame`).
pub(all) struct CapturedFrame {
  seq : UInt64
  width : Int32
  height : Int32
  scale : Double
  format : String
  bytes : Bytes
}

///|
/// One Screenshot stream chunk (Rust `ScreenshotChunk` shape, Memory).
pub(all) struct ScreenshotChunkMem {
  seq : UInt64
  width : Int32
  height : Int32
  scale : Double
  format : String
  offset : Int32
  total : Int32
  bytes : Bytes
}

///|
/// FakeFrames — conformance-shaped Memory FrameSource (2×1 RGBA).
/// AppKit/`holt-present` readback remains Keep-Rust.
pub(all) struct FakeFrames {
  mut seq : UInt64
  mut closed : Bool
}

///|
pub fn FakeFrames::new() -> FakeFrames {
  { seq: 0UL, closed: false, }
}

///|
/// Sequence of the last presented frame (`0` when none).
pub fn FakeFrames::presented_seq(self : FakeFrames) -> UInt64 {
  if self.closed {
    return 0UL
  }
  self.seq
}

///|
/// Present the next fake frame (Memory stand-in for compositor present).
pub fn FakeFrames::present(self : FakeFrames) -> UInt64 {
  self.seq = self.seq + 1UL
  self.seq
}

///|
pub fn FakeFrames::close(self : FakeFrames) -> Unit {
  self.closed = true
}

///|
/// Capture last presented frame. `target` paints into pixel 0; seq into pixel 1.
pub fn FakeFrames::capture(
  self : FakeFrames,
  target : Int64?,
  format : String,
) -> Result[CapturedFrame, String] {
  if self.closed {
    return Err("capture: window closed")
  }
  let seq = if self.seq == 0UL { 1UL } else { self.seq }
  let t = match target {
    None => 1
    Some(v) => v.to_int()
  }
  let tb = (t & 0xff).to_byte()
  let sb = (seq.to_int() & 0xff).to_byte()
  // 2×1 RGBA: [t, seq, 0, 255, 0, t, 0, 255]
  let bytes = Bytes::from_array([
    tb, sb, b'\x00', b'\xff', b'\x00', tb, b'\x00', b'\xff',
  ])
  Ok({ seq, width: 2, height: 1, scale: 2.0, format, bytes, })
}

///|
/// Wait for a frame newer than `after`. Memory: present one immediately.
pub fn FakeFrames::wait_next(
  self : FakeFrames,
  after : UInt64,
) -> Result[UInt64?, String] {
  if self.closed {
    return Err("wait_next: window closed")
  }
  if self.seq > after {
    return Ok(Some(self.seq))
  }
  let next = self.present()
  Ok(Some(next))
}

///|
/// Split `frame` into chunks of `size` bytes (one empty chunk when empty).
pub fn image_chunks(
  frame : CapturedFrame,
  size : Int32,
) -> Array[ScreenshotChunkMem] {
  let step = if size < 1 { 1 } else { size }
  let total = frame.bytes.length()
  let out : Array[ScreenshotChunkMem] = []
  if total == 0 {
    out.push({
      seq: frame.seq,
      width: frame.width,
      height: frame.height,
      scale: frame.scale,
      format: frame.format,
      offset: 0,
      total: 0,
      bytes: Bytes::make(0, b'\x00'),
    })
    return out
  }
  let mut offset = 0
  while offset < total {
    let end = if offset + step < total { offset + step } else { total }
    let n = end - offset
    let slice : Array[Byte] = Array::make(n, b'\x00')
    let mut i = 0
    while i < n {
      slice[i] = frame.bytes[offset + i]
      i = i + 1
    }
    out.push({
      seq: frame.seq,
      width: frame.width,
      height: frame.height,
      scale: frame.scale,
      format: frame.format,
      offset,
      total,
      bytes: Bytes::from_array(slice),
    })
    offset = end
  }
  out
}

///|
/// Capture once (no follow): last frame → chunks. Mirrors `capture_frames`
/// single-shot path (`fresh=false`, `follow=false`).
pub fn capture_once(
  frames : FakeFrames,
  target : Int64?,
  format : String,
  chunk_size : Int32,
) -> Result[Array[ScreenshotChunkMem], String] {
  let current = frames.presented_seq()
  if current == 0UL {
    // @rpc.Never presented: FakeFrames capture still yields seq 1 (conformance).
    let _ = frames.present()
  }
  let frame = match frames.capture(target, format) {
    Err(e) => return Err(e)
    Ok(f) => f
  }
  Ok(image_chunks(frame, chunk_size))
}

///|
/// First CDP request id (Rust `FIRST_CDP_ID`).
pub const NATIVE_FIRST_CDP_ID : UInt64 = 1000001UL

///|
/// Pending CDP reply slot (Memory inject bus).
struct CdpPending {
  id : UInt64
  mut reply : String?
}

///|
/// Memory CDP inject bus — stand-in for `Inject` + reply correlation.
/// Real Hermes `cdp::inject` / CDPAgent stays Keep-Rust.
pub(all) struct MemoryCdpBus {
  mut next_id : UInt64
  mut outbound : Array[String]
  mut pending : Array[CdpPending]
  mut debugger_events : Array[String]
  /// Auto-reply `result` JSON object body (no wrapping).
  mut auto_result : String
  /// Parsed scripts for WatchDebugger / GetScriptSource Memory.
  mut scripts : Array[(String, String, Int32)]
  mut sources : Map[String, String]
}

///|
pub fn MemoryCdpBus::new() -> MemoryCdpBus {
  {
    next_id: NATIVE_FIRST_CDP_ID,
    outbound: [],
    pending: [],
    debugger_events: [],
    auto_result: "{}",
    scripts: [],
    sources: Map([]),
  }
}

///|
pub fn MemoryCdpBus::take_outbound(self : MemoryCdpBus) -> Array[String] {
  let out = self.outbound
  self.outbound = []
  out
}

///|
pub fn MemoryCdpBus::take_debugger_events(self : MemoryCdpBus) -> Array[String] {
  let out = self.debugger_events
  self.debugger_events = []
  out
}

///|
pub fn MemoryCdpBus::scripts(
  self : MemoryCdpBus,
) -> Array[(String, String, Int32)] {
  self.scripts
}

///|
pub fn MemoryCdpBus::script_source(
  self : MemoryCdpBus,
  script_id : String,
) -> String {
  match self.sources.get(script_id) {
    None => ""
    Some(s) => s
  }
}

///|
pub fn MemoryCdpBus::set_auto_result(
  self : MemoryCdpBus,
  body : String,
) -> Unit {
  self.auto_result = body
}

///|
/// Seed a Memory script (WatchDebugger history + GetScriptSource).
pub fn MemoryCdpBus::seed_script(
  self : MemoryCdpBus,
  script_id : String,
  url : String,
  source : String,
) -> Unit {
  self.scripts.push((script_id, url, source.length()))
  self.sources.set(script_id, source)
}

///|
/// Inject one CDP command line; Memory auto-fills a matching reply.
pub fn MemoryCdpBus::cdp(
  self : MemoryCdpBus,
  target : Int64,
  cdp_method : String,
  params_json : String,
) -> Result[String, String] {
  let id = self.next_id
  self.next_id = self.next_id + 1UL
  let tgt = if target == 0L { "null" } else { target.to_string() }
  let line = "{\"id\":\{id},\"method\":\"\{cdp_method}\",\"params\":\{params_json},\"_target\":\{tgt}}"
  self.outbound.push(line)
  self.pending.push({ id, reply: None, })
  // Memory peer: immediate result reply (Hermes would answer asynchronously).
  let reply = "{\"id\":\{id},\"result\":\{self.auto_result}}"
  self.ingest_line(reply)
  match self.take_reply(id) {
    None => Err("\{cdp_method}: no reply (is the debugger attached?)")
    Some(r) => {
      if r.contains("\"error\"") {
        return Err("\{cdp_method}: failed")
      }
      Ok(r)
    }
  }
}

///|
fn MemoryCdpBus::take_reply(self : MemoryCdpBus, id : UInt64) -> String? {
  let mut i = 0
  while i < self.pending.length() {
    if self.pending[i].id == id {
      let r = self.pending[i].reply
      self.pending[i].reply = None
      return r
    }
    i = i + 1
  }
  None
}

///|
/// Ingest a bus line: CDP replies (id, no method) fill pending; Debugger.*
/// events accumulate for WatchDebugger Memory.
pub fn MemoryCdpBus::ingest_line(self : MemoryCdpBus, line : String) -> Unit {
  if line.contains("\"method\":\"Debugger.") {
    self.debugger_events.push(line)
    let kind = if line.contains("Debugger.paused") {
      "paused"
    } else if line.contains("Debugger.resumed") {
      "resumed"
    } else if line.contains("Debugger.breakpointResolved") {
      "breakpointResolved"
    } else if line.contains("Debugger.scriptParsed") {
      "scriptParsed"
    } else {
      "scriptParsed"
    }
    native_notify_debugger_event(kind)
    protocol_ingest_bus_line(line)
    return
  }
  if line.contains("\"method\":\"Runtime.") {
    protocol_ingest_bus_line(line)
    return
  }
  // Reply: has "id" and no "method".
  if line.contains("\"method\"") {
    return
  }
  match json_int_field(line, "id") {
    None => ()
    Some(id_i) => {
      let id = id_i.to_uint64()
      let mut i = 0
      while i < self.pending.length() {
        if self.pending[i].id == id {
          self.pending[i].reply = Some(line)
          return
        }
        i = i + 1
      }
    }
  }
}

///|
/// Memory NativePanels smoke flags for `__holtRpcProbe`.
pub fn rpc_devtools_native_smoke() -> Result[String, String] {
  let no_frames = NativePanels::new(false)
  let caps = no_frames.groups()
  if caps.length() != 4 {
    return Err("native caps len \{caps.length()} want 4")
  }
  if native_groups_has(caps, "screenshot") {
    return Err("screenshot present without frames")
  }
  if !(native_groups_has(caps, "network") &&
    native_groups_has(caps, "performance") &&
    native_groups_has(caps, "observe") &&
    native_groups_has(caps, "debugger")) {
    return Err("native core groups missing")
  }
  let agent = agent_capabilities(false)
  if !native_groups_has(agent, "trees") {
    return Err("agent caps missing trees")
  }
  if native_groups_has(agent, "screenshot") {
    return Err("agent caps screenshot without frames")
  }
  let with_frames = NativePanels::new(true)
  if !native_groups_has(with_frames.groups(), "screenshot") {
    return Err("screenshot missing with frames")
  }

  let panels = NativePanels::new(false)
  panels.ingest("1", "{\"method\":\"Runtime.consoleAPICalled\",\"params\":{}}")
  panels.ingest(
    "1", "{\"method\":\"Network.requestWillBeSent\",\"params\":{\"requestId\":\"4\",\"request\":{\"url\":\"https://x.test/a\",\"method\":\"POST\"}}}",
  )
  panels.ingest(
    "1", "{\"method\":\"Something.else\",\"params\":{\"requestId\":\"noise\"}}",
  )
  let got = panels.entries_for("1")
  if got.length() != 1 {
    return Err("ingest entries \{got.length()} want 1")
  }
  if got[0].request_id != "4" {
    return Err("ingest requestId \{got[0].request_id}")
  }
  if got[0].http_method != "POST" {
    return Err("ingest http_method \{got[0].http_method}")
  }
  if got[0].url != "https://x.test/a" {
    return Err("ingest url \{got[0].url}")
  }

  let layout = if native_layout_ok() { "true" } else { "false" }

  // --- FakeFrames capture + image_chunks (Memory; AppKit Keep-Rust) ---
  let frames = FakeFrames::new()
  let _ = frames.present()
  let chunks = match capture_once(frames, Some(4L), native_image_rgba, 4) {
    Err(e) => return Err("fake capture: \{e}")
    Ok(c) => c
  }
  if chunks.length() != 2 {
    return Err("image_chunks len \{chunks.length()} want 2 (8 bytes / 4)")
  }
  if chunks[0].total != 8 || chunks[0].offset != 0 || chunks[1].offset != 4 {
    return Err("image_chunks offsets")
  }
  if chunks[0].width != 2 || chunks[0].height != 1 {
    return Err("image_chunks size")
  }
  if chunks[0].bytes.length() != 4 || chunks[1].bytes.length() != 4 {
    return Err("image_chunks slice len")
  }
  // pixel0 target=4, pixel1 seq=1
  if chunks[0].bytes[0] != b'\x04' {
    return Err("fake pixel target")
  }
  match frames.wait_next(frames.presented_seq()) {
    Err(e) => return Err("wait_next: \{e}")
    Ok(None) => return Err("wait_next none")
    Ok(Some(s)) => if s != 2UL { return Err("wait_next seq \{s}") }
  }
  let shot = screenshot_group()
  if shot.name != "Screenshot" || shot.fingerprint != SCREENSHOT_FINGERPRINT {
    return Err("screenshot group layout")
  }

  // --- Memory CDP inject bus (Hermes CDPAgent Keep-Rust) ---
  let bus = MemoryCdpBus::new()
  bus.auto_result = "{\"breakpointId\":\"1:0:0\"}"
  let pause = match bus.cdp(1L, "Debugger.pause", "{}") {
    Err(e) => return Err("cdp pause: \{e}")
    Ok(r) => r
  }
  if pause.find("\"id\":") is None || pause.find("\"result\"") is None {
    return Err("cdp pause reply \{pause}")
  }
  if bus.outbound.length() != 1 {
    return Err("cdp outbound \{bus.outbound.length()}")
  }
  if bus.outbound[0].find("Debugger.pause") is None {
    return Err("cdp outbound method")
  }
  bus.ingest_line(
    "{\"method\":\"Debugger.scriptParsed\",\"params\":{\"scriptId\":\"42\",\"url\":\"app.js\"}}",
  )
  bus.ingest_line("{\"method\":\"Network.requestWillBeSent\",\"params\":{}}")
  if bus.debugger_events.length() != 1 {
    return Err("debugger events \{bus.debugger_events.length()}")
  }
  if bus.debugger_events[0].find("scriptParsed") is None {
    return Err("debugger event shape")
  }
  let enable = match bus.cdp(1L, "Debugger.enable", "{}") {
    Err(e) => return Err("cdp enable: \{e}")
    Ok(r) => r
  }
  if enable.find("\"result\"") is None {
    return Err("cdp enable reply")
  }

  Ok(
    "{\"devtoolsNativeCapsOk\":true,\"devtoolsNativeIngestOk\":true,\"devtoolsScreenshotCapAbsentOk\":true,\"devtoolsNativeLayoutOk\":" +
    layout +
    ",\"devtoolsScreenshotFakeCaptureOk\":true,\"devtoolsDebuggerCdpRoundTripOk\":true,\"devtoolsDebuggerIngestOk\":true}",
  )
}
