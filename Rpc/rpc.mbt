///|
/// RPC over contiguous frames + Memory pipe slice (+ Router/serve/wake
/// façade) + Memory Effect `RpcServer` Request/Ack/Interrupt/stream
/// latch subset → tip `rpc.mbt`.
/// Threaded reader execution is explicitly injected via RpcConnections.
/// Protocol/Memory queues stay here; no native implementation or OS wait.
/// Guest `globalThis.rpc` is installed through `host-caps.bind_rpc_on` on the current Session.
/// DevTools hub/agent/generated live in the `Devtools` package (SchemaWireHandler).

///|
/// Longest waitMs a guest may ask for.
pub let rpc_max_wait_ms : Double = 1000.0

///|
/// One poll returns at most about this many bytes (whole chunks).
pub let rpc_poll_bytes : Int32 = 1048576

///|
fn rpc_bytes_concat(a : Bytes, b : Bytes) -> Bytes {
  let n = a.length() + b.length()
  if n == 0 {
    return Bytes::make(0, b'\x00')
  }
  let arr : Array[Byte] = Array::make(n, b'\x00')
  let mut i = 0
  while i < a.length() {
    arr[i] = a[i]
    i = i + 1
  }
  let mut j = 0
  while j < b.length() {
    arr[i + j] = b[j]
    j = j + 1
  }
  Bytes::from_array(arr[:])
}

///|
fn rpc_bytes_to_ascii_upper(b : Bytes) -> Bytes {
  let n = b.length()
  if n == 0 {
    return Bytes::make(0, b'\x00')
  }
  let arr : Array[Byte] = Array::make(n, b'\x00')
  let mut i = 0
  while i < n {
    let c = b[i]
    // a-z → A-Z
    if c >= b'a' && c <= b'z' {
      arr[i] = (c.to_int() - 32).to_byte()
    } else {
      arr[i] = c
    }
    i = i + 1
  }
  Bytes::from_array(arr[:])
}

///|
fn rpc_bytes_eq(a : Bytes, b : Bytes) -> Bool {
  if a.length() != b.length() {
    return false
  }
  let mut i = 0
  while i < a.length() {
    if a[i] != b[i] {
      return false
    }
    i = i + 1
  }
  true
}

///|
fn rpc_bytes_to_string(b : Bytes) -> String {
  @utf8.decode_lossy(b)
}

///|
fn rpc_bytes_index_of(b : Bytes, needle : Byte) -> Int32? {
  let mut i = 0
  while i < b.length() {
    if b[i] == needle {
      return Some(i)
    }
    i = i + 1
  }
  None
}

///|
fn rpc_bytes_slice(src : Bytes, start : Int32, end : Int32) -> Bytes {
  let mut s = start
  let mut e = end
  if s < 0 {
    s = 0
  }
  if e > src.length() {
    e = src.length()
  }
  if e < s {
    e = s
  }
  let n = e - s
  if n == 0 {
    return Bytes::make(0, b'\x00')
  }
  let arr : Array[Byte] = Array::make(n, b'\x00')
  let mut i = 0
  while i < n {
    arr[i] = src[s + i]
    i = i + 1
  }
  Bytes::from_array(arr[:])
}

///|
/// Memory framing for RouterServe: `tag\\npayload` (first LF splits).
fn rpc_split_tag_payload(bytes : Bytes) -> (String, Bytes)? {
  match rpc_bytes_index_of(bytes, b'\n') {
    None => None
    Some(i) => {
      let tag = rpc_bytes_to_string(rpc_bytes_slice(bytes, 0, i))
      let payload = rpc_bytes_slice(bytes, i + 1, bytes.length())
      Some((tag, payload))
    }
  }
}

///|
/// What a guest poll found.
#derive(Debug)
pub(all) enum RpcPoll {
  Data(Bytes)
  Empty
  Closed
  Failed(String)
}

///|
/// Built-in Memory endpoint kind (plus RouterServe + threaded readers).
#derive(Eq)
pub(all) enum RpcEndpointKind {
  Upper
  Echo
  /// Sync Memory stand-in for `Endpoints::serve` (no pthread).
  RouterServe
  /// SchemaBinary serve (devtools.hub / .app) — handler via SchemaWireHandler.
  SchemaServe
  /// pthread Connection reader: ASCII-upper each chunk (smoke).
  ThreadedUpper
  /// pthread Connection reader: echo each chunk.
  ThreadedEcho
}

///|
/// Memory Router handler kinds (subset of the Router unary kinds).
/// Stream/Ack/Interrupt live on `RpcServer` (below), not on this façade.
#derive(Eq)
pub enum RpcRouterHandler {
  Upper
  Echo
  /// Reply `tag:payload` so smoke can prove tag dispatch.
  TagPrefix
}

///|
/// Memory `Router` façade: tag → handler. No Effect RpcGroupDef /
/// typed RpcMethod — register by string tag; dispatch returns reply bytes.
pub(all) struct RpcRouter {
  mut handlers : Map[String, RpcRouterHandler]
  mut requests : Int32
}

///|
pub fn RpcRouter::new() -> RpcRouter {
  { handlers: Map([]), requests: 0, }
}

///|
pub fn RpcRouter::register(
  self : RpcRouter,
  tag : String,
  handler : RpcRouterHandler,
) -> Unit {
  self.handlers.set(tag, handler)
}

///|
pub fn RpcRouter::unregister(self : RpcRouter, tag : String) -> Bool {
  if self.contains(tag) {
    self.handlers.remove(tag)
    true
  } else {
    false
  }
}

///|
pub fn RpcRouter::contains(self : RpcRouter, tag : String) -> Bool {
  match self.handlers.get(tag) {
    None => false
    Some(_) => true
  }
}

///|
pub fn RpcRouter::len(self : RpcRouter) -> Int32 {
  self.handlers.length()
}

///|
pub fn RpcRouter::names(self : RpcRouter) -> Array[String] {
  let out : Array[String] = []
  self.handlers.each(fn(k, _v) { out.push(k) })
  let mut i = 0
  while i < out.length() {
    let mut j = i + 1
    while j < out.length() {
      if out[j] < out[i] {
        let t = out[i]
        out[i] = out[j]
        out[j] = t
      }
      j = j + 1
    }
    i = i + 1
  }
  out
}

///|
/// Dispatch one unary Memory request. Mirrors Router handler lookup without
/// SchemaBinary Request frames (typed Request/Ack/stream → `RpcServer`).
pub fn RpcRouter::dispatch(
  self : RpcRouter,
  tag : String,
  payload : Bytes,
) -> Result[Bytes, String] {
  match self.handlers.get(tag) {
    None => Err("rpc router: no handler for \"\{tag}\"")
    Some(handler) => {
      self.requests = self.requests + 1
      match handler {
        Upper => Ok(rpc_bytes_to_ascii_upper(payload))
        Echo => Ok(payload)
        TagPrefix => {
          let prefix = @utf8.encode("\{tag}:")
          Ok(rpc_bytes_concat(prefix, payload))
        }
      }
    }
  }
}

///|
pub fn RpcRouter::request_count(self : RpcRouter) -> Int32 {
  self.requests
}

///|
/// Memory subset of `ServerOptions` (Effect `!disableClientAcks` /
/// `disableFatalDefects`). Stream Chunks wait for Ack when `supports_ack`.
pub(all) struct RpcServerOptions {
  supports_ack : Bool
  fatal_defects : Bool
}

///|
pub fn RpcServerOptions::default() -> RpcServerOptions {
  { supports_ack: true, fatal_defects: false, }
}

///|
pub fn RpcServerOptions::no_ack() -> RpcServerOptions {
  { supports_ack: false, fatal_defects: false, }
}

///|
/// How a Memory request exits (Effect Exit cause subset).
#derive(Eq, Debug)
pub enum RpcExitCause {
  Success
  Fail
  Die
  Interrupted
}

///|
/// Memory Effect RpcServer messages (no SchemaBinary — typed API).
/// Inbound: Request / Ack / Interrupt / Ping. Outbound: Chunk / Exit / Pong /
/// Defect.
#derive(Debug)
pub enum RpcMessage {
  Request(String, String, Bytes) // id, tag, payload
  Ack(String) // request_id
  Interrupt(String)
  Ping
  Chunk(String, Bytes) // request_id, values
  Exit(String, RpcExitCause, Bytes) // request_id, cause, payload/defect
  Pong
  Defect(String)
}

///|
/// Memory RpcServer handler kinds (unary + stream). Full typed Effect
/// Value/Failure layouts stay deferred (SchemaBinary in transport.mbt).
#derive(Eq)
pub enum RpcServerHandler {
  /// Unary: ASCII-upper payload → Exit(Success).
  UnaryUpper
  /// Unary: echo payload → Exit(Success).
  UnaryEcho
  /// Stream: split payload on `,`; each piece is one Chunk (ack-gated).
  StreamComma
  /// Stream: one Chunk = ASCII-upper(payload), then Exit.
  StreamUpperOnce
}

///|
/// Counters a test can read (mirrors `ServerStats`).
pub(all) struct RpcServerStats {
  mut requests : Int32
  mut interrupts : Int32
  mut acks : Int32
  mut pings : Int32
  /// Most Chunks in flight without an Ack (1 with acks on).
  mut max_unacked : Int32
}

///|
pub fn RpcServerStats::new() -> RpcServerStats {
  { requests: 0, interrupts: 0, acks: 0, pings: 0, max_unacked: 0, }
}

///|
/// In-flight request latch (Effect RequestState: interrupted + acks).
struct RpcRequestState {
  id : String
  tag : String
  mut interrupted : Bool
  mut acks : Int32
  mut sent : Int32
  /// Remaining Chunks waiting for Ack before emit (Memory stand-in for a
  /// blocked stream producer thread).
  mut pending : Array[Bytes]
  mut done : Bool
}

///|
/// Memory Effect `RpcServer.make` subset: Request / Ack / Interrupt / Ping +
/// stream Chunk latch. No pthread — stream handlers stage Chunks up front;
/// each Ack releases the next Chunk (or Exit after the last Ack).
pub(all) struct RpcServer {
  mut handlers : Map[String, RpcServerHandler]
  options : RpcServerOptions
  mut requests : Map[String, RpcRequestState]
  mut outbox : Array[RpcMessage]
  mut stats : RpcServerStats
  mut closed : Bool
}

///|
pub fn RpcServer::new(options : RpcServerOptions) -> RpcServer {
  {
    handlers: Map([]),
    options,
    requests: Map([]),
    outbox: [],
    stats: RpcServerStats::new(),
    closed: false,
  }
}

///|
pub fn RpcServer::register(
  self : RpcServer,
  tag : String,
  handler : RpcServerHandler,
) -> Unit {
  self.handlers.set(tag, handler)
}

///|
pub fn RpcServer::stats(self : RpcServer) -> RpcServerStats {
  self.stats
}

///|
pub fn RpcServer::take_outbox(self : RpcServer) -> Array[RpcMessage] {
  let out = self.outbox
  self.outbox = []
  out
}

///|
fn RpcServer::push_out(self : RpcServer, msg : RpcMessage) -> Unit {
  self.outbox.push(msg)
}

///|
fn RpcServer::note_unacked(self : RpcServer, n : Int32) -> Unit {
  if n > self.stats.max_unacked {
    self.stats.max_unacked = n
  }
}

///|
fn rpc_split_comma_chunks(payload : Bytes) -> Array[Bytes] {
  let out : Array[Bytes] = []
  let mut start = 0
  let mut i = 0
  while i < payload.length() {
    if payload[i] == b',' {
      out.push(rpc_bytes_slice(payload, start, i))
      start = i + 1
    }
    i = i + 1
  }
  out.push(rpc_bytes_slice(payload, start, payload.length()))
  out
}

///|
fn RpcServer::emit_chunk(
  self : RpcServer,
  state : RpcRequestState,
  chunk : Bytes,
) -> Unit {
  self.push_out(Chunk(state.id, chunk))
  state.sent = state.sent + 1
  self.note_unacked(state.sent - state.acks)
}

///|
fn RpcServer::finish_exit(
  self : RpcServer,
  state : RpcRequestState,
  cause : RpcExitCause,
  payload : Bytes,
) -> Unit {
  if state.done {
    return
  }
  state.done = true
  state.pending = []
  self.push_out(Exit(state.id, cause, payload))
  self.requests.remove(state.id)
}

///|
fn RpcServer::release_next(self : RpcServer, state : RpcRequestState) -> Unit {
  if state.interrupted || state.done {
    return
  }
  // Latch: only advance when every sent Chunk has been Acked.
  if self.options.supports_ack && state.acks < state.sent {
    return
  }
  if state.pending.length() == 0 {
    self.finish_exit(state, Success, Bytes::make(0, b'\x00'))
    return
  }
  let next = state.pending[0]
  let kept : Array[Bytes] = []
  let mut i = 1
  while i < state.pending.length() {
    kept.push(state.pending[i])
    i = i + 1
  }
  state.pending = kept
  self.emit_chunk(state, next)
  // Without acks, drain the rest + Exit immediately (Effect disableClientAcks).
  if !self.options.supports_ack {
    while state.pending.length() > 0 {
      let c = state.pending[0]
      let rest : Array[Bytes] = []
      let mut j = 1
      while j < state.pending.length() {
        rest.push(state.pending[j])
        j = j + 1
      }
      state.pending = rest
      self.emit_chunk(state, c)
    }
    self.finish_exit(state, Success, Bytes::make(0, b'\x00'))
  }
}

///|
fn RpcServer::handle_request(
  self : RpcServer,
  id : String,
  tag : String,
  payload : Bytes,
) -> Unit {
  // Duplicate id: ignored (as Effect does).
  match self.requests.get(id) {
    Some(_) => return
    None => ()
  }
  self.stats.requests = self.stats.requests + 1
  match self.handlers.get(tag) {
    None => {
      let msg = @utf8.encode("Unknown request tag: \{tag}")
      self.push_out(Exit(id, Die, msg))
    }
    Some(handler) =>
      match handler {
        UnaryUpper => {
          let reply = rpc_bytes_to_ascii_upper(payload)
          self.push_out(Exit(id, Success, reply))
        }
        UnaryEcho => self.push_out(Exit(id, Success, payload))
        StreamComma | StreamUpperOnce => {
          let chunks : Array[Bytes] = match handler {
            StreamUpperOnce => {
              let one : Array[Bytes] = []
              one.push(rpc_bytes_to_ascii_upper(payload))
              one
            }
            _ => rpc_split_comma_chunks(payload)
          }
          let state : RpcRequestState = {
            id,
            tag,
            interrupted: false,
            acks: 0,
            sent: 0,
            pending: chunks,
            done: false,
          }
          self.requests.set(id, state)
          // Pull state back for mutation through the map entry.
          match self.requests.get(id) {
            None => ()
            Some(st) => self.release_next(st)
          }
        }
      }
  }
}

///|
fn RpcServer::handle_ack(self : RpcServer, request_id : String) -> Unit {
  self.stats.acks = self.stats.acks + 1
  match self.requests.get(request_id) {
    None => ()
    Some(state) => {
      if state.done || state.interrupted {
        return
      }
      state.acks = state.acks + 1
      self.note_unacked(state.sent - state.acks)
      self.release_next(state)
    }
  }
}

///|
fn RpcServer::handle_interrupt(self : RpcServer, request_id : String) -> Unit {
  self.stats.interrupts = self.stats.interrupts + 1
  match self.requests.get(request_id) {
    Some(state) => {
      state.interrupted = true
      self.finish_exit(state, Interrupted, Bytes::make(0, b'\x00'))
    }
    None =>
      // Unknown id: still answer Exit(Interrupt), as Effect does.
      self.push_out(Exit(request_id, Interrupted, Bytes::make(0, b'\x00')))
  }
}

///|
/// Drive one inbound Memory message through the Effect RpcServer handle().
pub fn RpcServer::handle(self : RpcServer, message : RpcMessage) -> Unit {
  if self.closed {
    return
  }
  match message {
    Request(id, tag, payload) => self.handle_request(id, tag, payload)
    Ack(rid) => self.handle_ack(rid)
    Interrupt(rid) => self.handle_interrupt(rid)
    Ping => {
      self.stats.pings = self.stats.pings + 1
      self.push_out(Pong)
    }
    Chunk(_, _) | Exit(_, _, _) | Pong | Defect(_) =>
      self.push_out(Defect("Unknown request tag"))
  }
}

///|
pub fn RpcServer::close(self : RpcServer) -> Unit {
  // Disconnect: interrupt every in-flight request.
  let ids : Array[String] = []
  self.requests.each(fn(id, _st) { ids.push(id) })
  for id in ids {
    match self.requests.get(id) {
      None => ()
      Some(state) => {
        state.interrupted = true
        self.finish_exit(state, Interrupted, Bytes::make(0, b'\x00'))
      }
    }
  }
  self.closed = true
}

///|
fn rpc_msg_is_chunk(msg : RpcMessage, id : String, expect : Bytes) -> Bool {
  match msg {
    Chunk(rid, bytes) => rid == id && rpc_bytes_eq(bytes, expect)
    _ => false
  }
}

///|
fn rpc_msg_is_exit(msg : RpcMessage, id : String, cause : RpcExitCause) -> Bool {
  match msg {
    Exit(rid, c, _) => rid == id && c == cause
    _ => false
  }
}

///|
/// Guest end of one Memory / threaded pipe.
struct RpcGuestEnd {
  mut guest_open : Bool
  mut native_open : Bool
  mut eof : Bool
  mut inbox : Array[Bytes]
  kind : RpcEndpointKind
  /// Attached at open for RouterServe; empty router otherwise.
  router : RpcRouter
  /// SchemaServe handler (devtools.hub / .app).
  schema_handler : &SchemaWireHandler
  /// Accumulates SchemaBinary frames across sends.
  frame_parser : FrameParser
  mut connection : &RpcConnection?
}

///|
fn RpcGuestEnd::push_inbox(self : RpcGuestEnd, chunk : Bytes) -> Unit {
  self.inbox.push(chunk)
}

///|
fn RpcGuestEnd::drain_inbox(self : RpcGuestEnd, max_bytes : Int32) -> Bytes? {
  if self.inbox.length() == 0 {
    return None
  }
  let first = self.inbox[0]
  let mut out = first
  let mut drop_n = 1
  let mut i = 1
  while i < self.inbox.length() && out.length() < max_bytes {
    out = rpc_bytes_concat(out, self.inbox[i])
    drop_n = drop_n + 1
    i = i + 1
  }
  let kept : Array[Bytes] = []
  let mut j = drop_n
  while j < self.inbox.length() {
    kept.push(self.inbox[j])
    j = j + 1
  }
  self.inbox = kept
  Some(out)
}

///|
fn RpcGuestEnd::on_send(self : RpcGuestEnd, bytes : Bytes) -> Bool {
  if !(self.guest_open && self.native_open) {
    return false
  }
  match self.kind {
    Upper => {
      self.push_inbox(rpc_bytes_to_ascii_upper(bytes))
      true
    }
    Echo => {
      self.push_inbox(bytes)
      true
    }
    RouterServe =>
      match rpc_split_tag_payload(bytes) {
        None => false
        Some((tag, payload)) =>
          match self.router.dispatch(tag, payload) {
            Err(_) => false
            Ok(reply) => {
              self.push_inbox(reply)
              true
            }
          }
      }
    SchemaServe => {
      let frames = match self.frame_parser.feed(bytes) {
        Err(_) => return false
        Ok(fs) => fs
      }
      let mut i = 0
      while i < frames.length() {
        match self.schema_handler.handle_wire_frame(frames[i]) {
          Err(_) => return false
          Ok(replies) => {
            let mut j = 0
            while j < replies.length() {
              self.push_inbox(replies[j])
              j = j + 1
            }
          }
        }
        i = i + 1
      }
      true
    }
    ThreadedUpper | ThreadedEcho =>
      match self.connection {
        Some(c) => c.send(bytes)
        None => false
      }
  }
}

///|
fn RpcGuestEnd::poll(self : RpcGuestEnd, wait_ms : Int32) -> RpcPoll {
  if self.eof {
    return Closed
  }
  match self.kind {
    ThreadedUpper | ThreadedEcho =>
      return match self.connection {
        None => Closed
        Some(c) => {
          let result = c.poll(wait_ms)
          match result {
            Closed | Failed(_) => {
              self.eof = true
              self.guest_open = false
              self.native_open = false
            }
            _ => ()
          }
          result
        }
      }
    Upper | Echo | RouterServe | SchemaServe => ()
  }
  match self.drain_inbox(rpc_poll_bytes) {
    Some(bytes) => return Data(bytes)
    None => ()
  }
  if !self.native_open {
    self.eof = true
    self.guest_open = false
    return Closed
  }
  // Memory queues are synchronous: no hidden OS sleep pretending to wait.

  Empty
}

///|
fn RpcGuestEnd::close_guest(self : RpcGuestEnd) -> Result[Unit, String] {
  self.guest_open = false
  match self.connection {
    Some(c) =>
      match c.close() {
        Err(e) => return Err(e)
        Ok(_) => self.connection = None
      }
    None => ()
  }
  self.native_open = false
  self.eof = true
  Ok(())
}

///|
fn RpcGuestEnd::close_native(self : RpcGuestEnd) -> Unit {
  self.native_open = false
}

///|
/// Guest pipe table + named Memory endpoints (mirrors Pipes + Endpoints).
pub(all) struct RpcPipes {
  connections : &RpcConnections?
  mut next : Int32
  mut open : Map[Int32, RpcGuestEnd]
  mut endpoints : Map[String, RpcEndpointKind]
  mut routers : Map[String, RpcRouter]
  mut schema_handlers : Map[String, &SchemaWireHandler]
  mut serve_options : Map[String, RpcServerOptions]
  mut wake_set : Bool
  mut wake_count : Int32
  mut last_error : String
}

///|
pub fn RpcPipes::new(connections~ : &RpcConnections? = None) -> RpcPipes {
  let endpoints : Map[String, RpcEndpointKind] = Map([])
  endpoints.set("upper", Upper)
  endpoints.set("echo", Echo)
  {
    connections,
    next: 1,
    open: Map([]),
    endpoints,
    routers: Map([]),
    schema_handlers: Map([]),
    serve_options: Map([]),
    wake_set: false,
    wake_count: 0,
    last_error: "",
  }
}

///|
/// Capture endpoint registrations into a fresh guest session. Provider handlers
/// may be shared; pipe handles, queues, errors and wake bookkeeping never are.
pub fn RpcPipes::new_session(self : RpcPipes) -> RpcPipes {
  let session = RpcPipes::new(connections=self.connections)
  session.endpoints = self.endpoints.copy()
  session.routers = self.routers.copy()
  session.schema_handlers = self.schema_handlers.copy()
  session.serve_options = self.serve_options.copy()
  session
}

///|
pub fn RpcPipes::register_memory(
  self : RpcPipes,
  name : String,
  kind : RpcEndpointKind,
) -> Unit {
  self.endpoints.set(name, kind)
}

///|
/// Register `name` as a Memory server: every open is served by `router`
/// synchronously on send (mirrors `Endpoints::serve` without spawning a
/// thread — guest-thread rule).
pub fn RpcPipes::serve(
  self : RpcPipes,
  name : String,
  router : RpcRouter,
  options : RpcServerOptions,
) -> Unit {
  self.routers.set(name, router)
  self.serve_options.set(name, options)
  self.endpoints.set(name, RouterServe)
}

///|
/// Register SchemaBinary serve on `name` (e.g. DevTools hub/app).
pub fn RpcPipes::serve_schema(
  self : RpcPipes,
  name : String,
  handler : &SchemaWireHandler,
) -> Unit {
  self.schema_handlers.set(name, handler)
  self.endpoints.set(name, SchemaServe)
}

///|
/// Call after every native write to a guest inbox (Memory count). A UI host
/// would schedule a guest turn here; headless smoke asserts `wake_count`.
pub fn RpcPipes::set_wake(self : RpcPipes) -> Unit {
  self.wake_set = true
}

///|
pub fn RpcPipes::clear_wake(self : RpcPipes) -> Unit {
  self.wake_set = false
  self.wake_count = 0
}

///|
pub fn RpcPipes::wake_count(self : RpcPipes) -> Int32 {
  self.wake_count
}

///|
pub fn RpcPipes::wake_armed(self : RpcPipes) -> Bool {
  self.wake_set
}

///|
fn RpcPipes::note_wake(self : RpcPipes) -> Unit {
  if self.wake_set {
    self.wake_count = self.wake_count + 1
    // Product path: latch guest-turn wake + wakeReaders script (B5).
    rpc_note_product_wake()
  }
}

///|
pub fn RpcPipes::unregister(self : RpcPipes, name : String) -> Bool {
  if self.contains(name) {
    self.endpoints.remove(name)
    self.routers.remove(name)
    self.serve_options.remove(name)
    true
  } else {
    false
  }
}

///|
pub fn RpcPipes::contains(self : RpcPipes, name : String) -> Bool {
  match self.endpoints.get(name) {
    None => false
    Some(_) => true
  }
}

///|
pub fn RpcPipes::names(self : RpcPipes) -> Array[String] {
  let out : Array[String] = []
  self.endpoints.each(fn(k, _v) { out.push(k) })
  // stable-ish for smoke (insertion order not guaranteed — sort by bubbling)
  let mut i = 0
  while i < out.length() {
    let mut j = i + 1
    while j < out.length() {
      if out[j] < out[i] {
        let t = out[i]
        out[i] = out[j]
        out[j] = t
      }
      j = j + 1
    }
    i = i + 1
  }
  out
}

///|
fn rpc_handle_ok(value : Double) -> Result[Int32, String] {
  if value < 1.0 || value > 2147483647.0 {
    return Err("rpc: bad handle \{value}")
  }
  let as_int = value.to_int()
  if as_int.to_double() != value {
    return Err("rpc: bad handle \{value}")
  }
  Ok(as_int)
}

///|
pub fn RpcPipes::open(self : RpcPipes, name : String) -> Result[Int32, String] {
  match self.endpoints.get(name) {
    None => {
      self.last_error = "rpc: no endpoint named \"\{name}\""
      Err(self.last_error)
    }
    Some(kind) => {
      let handle = self.next
      self.next = if self.next == 2147483647 { 1 } else { self.next + 1 }
      let router = match self.routers.get(name) {
        None => RpcRouter::new()
        Some(r) => r
      }
      let connection : &RpcConnection? = match kind {
        ThreadedUpper | ThreadedEcho =>
          match self.connections {
            None =>
              return Err(
                "rpc: threaded endpoint requires explicit connections provider",
              )
            Some(factory) =>
              match factory.connect(kind is ThreadedUpper) {
                Err(e) => {
                  self.last_error = e
                  return Err(e)
                }
                Ok(c) => Some(c)
              }
          }
        _ => None
      }
      let schema_handler : &SchemaWireHandler = match
        self.schema_handlers.get(name) {
        Some(h) => h
        None => noop_schema_handler
      }
      self.open.set(handle, {
        guest_open: true,
        native_open: true,
        eof: false,
        inbox: [],
        kind,
        router,
        schema_handler,
        frame_parser: FrameParser::default(),
        connection,
      })
      Ok(handle)
    }
  }
}

///|
pub fn RpcPipes::send(self : RpcPipes, handle : Int32, bytes : Bytes) -> Bool {
  match self.open.get(handle) {
    None => false
    Some(end) => {
      let ok = end.on_send(bytes)
      if ok {
        match end.kind {
          // Threaded: wake fires when the reader thread writes the reply
          // (counted in poll below via conn wake_writes).
          ThreadedUpper | ThreadedEcho => ()
          Upper | Echo | RouterServe | SchemaServe => self.note_wake()
        }
      }
      ok
    }
  }
}

///|
pub fn RpcPipes::poll(
  self : RpcPipes,
  handle : Int32,
  wait_ms : Double,
) -> RpcPoll {
  match self.open.get(handle) {
    None => Closed
    Some(end) => {
      let mut ms = 0
      // NaN comparisons are false; reject non-positive / oversize via cap.
      if wait_ms > 0.0 {
        let capped = if wait_ms > rpc_max_wait_ms {
          rpc_max_wait_ms
        } else {
          wait_ms
        }
        ms = capped.to_int()
        if ms < 1 {
          ms = 1
        }
      }
      let result = end.poll(ms)
      match result {
        Failed(e) => self.last_error = e
        _ => ()
      }
      match (end.kind, result) {
        (ThreadedUpper | ThreadedEcho, Data(_)) =>
          // NativeWrite::write_frames → wake (reader thread already wrote).
          self.note_wake()
        _ => ()
      }
      result
    }
  }
}

///|
pub fn RpcPipes::close(self : RpcPipes, handle : Int32) -> Result[Unit, String] {
  match self.open.get(handle) {
    None => Ok(())
    Some(end) =>
      match end.close_guest() {
        Err(e) => Err(e)
        Ok(_) => {
          end.close_native()
          self.open.remove(handle)
          Ok(())
        }
      }
  }
}

///|
pub fn RpcPipes::close_all(self : RpcPipes) -> Result[Unit, String] {
  let handles : Array[Int32] = []
  self.open.each(fn(h, _) { handles.push(h) })
  let mut failure : String? = None
  for h in handles {
    match self.close(h) {
      Err(e) => failure = Some(e)
      Ok(_) => ()
    }
  }
  match failure {
    Some(e) => Err(e)
    None => Ok(())
  }
}

///|
pub fn RpcPipes::uses_connections(self : RpcPipes) -> Bool {
  self.connections is Some(_)
}

///|
pub fn RpcPipes::len(self : RpcPipes) -> Int32 {
  self.open.length()
}

///|
pub fn RpcPipes::is_empty(self : RpcPipes) -> Bool {
  self.open.length() == 0
}

///|
pub fn RpcPipes::last_error(self : RpcPipes) -> String {
  self.last_error
}

///|
/// Host-side smoke: missing open denied, upper/echo round-trip, empty poll,
/// close→Closed, bad handle, waitMs, Memory Router/serve/wake, Memory Effect
/// RpcServer Request/Ack/Interrupt/stream latch (streamOk/ackOk), plus
/// pthread Connection readers (threadedOk).
pub fn rpc_smoke_probe(
  ws_result : Result[String, String],
  connections : &RpcConnections,
) -> Result[String, String] {
  let pipes = RpcPipes::new(connections=Some(connections))
  if !(pipes.contains("upper") && pipes.contains("echo")) {
    return Err("builtin endpoints missing")
  }
  let names = pipes.names()
  if names.length() < 2 {
    return Err("names short")
  }
  match pipes.open("missing") {
    Ok(_) => return Err("missing open should fail")
    Err(e) =>
      if e.find("no endpoint") is None {
        return Err("missing error: \{e}")
      }
  }
  let handle = match pipes.open("upper") {
    Err(e) => return Err("open upper: \{e}")
    Ok(h) => h
  }
  if handle < 1 {
    return Err("bad handle \{handle}")
  }
  let payload = @utf8.encode("frame")
  if !pipes.send(handle, payload) {
    return Err("send failed")
  }
  // Sync Memory: data ready without wait.
  let got = match pipes.poll(handle, 0.0) {
    Data(b) => b
    Empty => return Err("poll empty after send")
    Failed(e) => return Err(e)
    Closed => return Err("poll closed after send")
  }
  if !rpc_bytes_eq(got, @utf8.encode("FRAME")) {
    return Err("upper mismatch \{rpc_bytes_to_string(got)}")
  }
  match pipes.poll(handle, 0.0) {
    Empty => ()
    Data(_) => return Err("expected empty after drain")
    Failed(e) => return Err(e)
    Closed => return Err("unexpected closed")
  }
  // echo endpoint
  let h2 = match pipes.open("echo") {
    Err(e) => return Err("open echo: \{e}")
    Ok(h) => h
  }
  let hi = @utf8.encode("Hi")
  if !pipes.send(h2, hi) {
    return Err("echo send failed")
  }
  match pipes.poll(h2, 0.0) {
    Data(b) => if !rpc_bytes_eq(b, hi) { return Err("echo mismatch") }
    _ => return Err("echo poll")
  }
  match pipes.close(handle) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match pipes.poll(handle, 0.0) {
    Closed => ()
    _ => return Err("closed handle should poll Closed")
  }
  match rpc_handle_ok(0.5) {
    Ok(_) => return Err("0.5 should be bad handle")
    Err(_) => ()
  }
  match rpc_handle_ok(handle.to_double()) {
    Err(e) => return Err("handle_ok: \{e}")
    Ok(h) => if h != handle { return Err("handle_ok value") }
  }
  // waitMs path: empty + short sleep still Empty (Memory has nothing pending)
  match pipes.poll(h2, 5.0) {
    Empty => ()
    Data(_) => return Err("echo should be empty")
    Failed(e) => return Err(e)
    Closed => return Err("echo should still be open")
  }
  match pipes.close(h2) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }

  // --- Memory Router register/dispatch (routerOk) ---
  let router = RpcRouter::new()
  router.register("upper", Upper)
  router.register("echo", Echo)
  router.register("tag", TagPrefix)
  if !(router.contains("upper") &&
    router.contains("echo") &&
    router.contains("tag")) {
    return Err("router register missing")
  }
  if router.len() != 3 {
    return Err("router len \{router.len()}")
  }
  match router.dispatch("upper", @utf8.encode("frame")) {
    Err(e) => return Err("router dispatch upper: \{e}")
    Ok(b) =>
      if !rpc_bytes_eq(b, @utf8.encode("FRAME")) {
        return Err("router upper mismatch")
      }
  }
  match router.dispatch("missing", @utf8.encode("x")) {
    Ok(_) => return Err("router missing should fail")
    Err(e) =>
      if e.find("no handler") is None {
        return Err("router missing err: \{e}")
      }
  }
  match router.dispatch("tag", @utf8.encode("z")) {
    Err(e) => return Err("router tag: \{e}")
    Ok(b) =>
      if !rpc_bytes_eq(b, @utf8.encode("tag:z")) {
        return Err("router tag mismatch \{rpc_bytes_to_string(b)}")
      }
  }
  if router.request_count() != 2 {
    return Err("router requests \{router.request_count()}")
  }

  // --- serve + wake (serveOk / wakeOk) ---
  let served = RpcRouter::new()
  served.register("upper", Upper)
  served.register("echo", Echo)
  pipes.set_wake()
  if !pipes.wake_armed() {
    return Err("wake not armed")
  }
  let wakes_before = pipes.wake_count()
  pipes.serve("svc", served, RpcServerOptions::default())
  if !pipes.contains("svc") {
    return Err("serve did not register svc")
  }
  let hs = match pipes.open("svc") {
    Err(e) => return Err("open svc: \{e}")
    Ok(h) => h
  }
  let req = @utf8.encode("upper\nframe")
  if !pipes.send(hs, req) {
    return Err("svc send failed")
  }
  if pipes.wake_count() <= wakes_before {
    return Err("wake did not fire on serve send (\{pipes.wake_count()})")
  }
  match pipes.poll(hs, 0.0) {
    Data(b) =>
      if !rpc_bytes_eq(b, @utf8.encode("FRAME")) {
        return Err("serve upper mismatch \{rpc_bytes_to_string(b)}")
      }
    Empty => return Err("serve poll empty")
    Failed(e) => return Err(e)
    Closed => return Err("serve poll closed")
  }
  let echo_req = @utf8.encode("echo\nHi")
  if !pipes.send(hs, echo_req) {
    return Err("svc echo send failed")
  }
  match pipes.poll(hs, 0.0) {
    Data(b) =>
      if !rpc_bytes_eq(b, @utf8.encode("Hi")) {
        return Err("serve echo mismatch")
      }
    _ => return Err("serve echo poll")
  }
  // Bad framing (no LF) denied
  if pipes.send(hs, @utf8.encode("nolf")) {
    return Err("serve should reject missing LF")
  }
  // Unknown tag denied
  if pipes.send(hs, @utf8.encode("nope\nx")) {
    return Err("serve should reject unknown tag")
  }
  // waitMs still Empty after drain
  match pipes.poll(hs, 5.0) {
    Empty => ()
    Data(_) => return Err("svc should be empty")
    Failed(e) => return Err(e)
    Closed => return Err("svc should still be open")
  }
  match pipes.close(hs) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  pipes.clear_wake()
  if pipes.wake_armed() || pipes.wake_count() != 0 {
    return Err("clear_wake failed")
  }
  match pipes.close_all() {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  if !pipes.is_empty() {
    return Err("close_all leftover")
  }

  // --- Memory Effect RpcServer stream/acks (streamOk / ackOk) ---
  let server = RpcServer::new(RpcServerOptions::default())
  server.register("upper", UnaryUpper)
  server.register("chunks", StreamComma)
  server.register("once", StreamUpperOnce)
  // Unary Request → Exit(Success) with no Chunks.
  server.handle(Request("u1", "upper", @utf8.encode("frame")))
  let unary_out = server.take_outbox()
  if unary_out.length() != 1 {
    return Err("unary out len \{unary_out.length()}")
  }
  match unary_out[0] {
    Exit(rid, cause, payload) => {
      if rid != "u1" || cause != Success {
        return Err("unary exit shape")
      }
      if !rpc_bytes_eq(payload, @utf8.encode("FRAME")) {
        return Err("unary upper mismatch")
      }
    }
    _ => return Err("unary expected Exit")
  }
  // Unknown tag → Exit(Die)
  server.handle(Request("bad", "nope", @utf8.encode("x")))
  let die_out = server.take_outbox()
  if die_out.length() != 1 || !rpc_msg_is_exit(die_out[0], "bad", Die) {
    return Err("unknown tag should Die")
  }
  // Stream with acks: Chunk → Ack → Chunk → Ack → Chunk → Ack → Exit
  server.handle(Request("s1", "chunks", @utf8.encode("a,b,c")))
  let c1 = server.take_outbox()
  if c1.length() != 1 || !rpc_msg_is_chunk(c1[0], "s1", @utf8.encode("a")) {
    return Err("stream first chunk")
  }
  // No second Chunk until Ack (ack latch).
  let idle = server.take_outbox()
  if idle.length() != 0 {
    return Err("stream leaked chunk before ack")
  }
  server.handle(Ack("s1"))
  let c2 = server.take_outbox()
  if c2.length() != 1 || !rpc_msg_is_chunk(c2[0], "s1", @utf8.encode("b")) {
    return Err("stream second chunk after ack")
  }
  server.handle(Ack("s1"))
  let c3 = server.take_outbox()
  if c3.length() != 1 || !rpc_msg_is_chunk(c3[0], "s1", @utf8.encode("c")) {
    return Err("stream third chunk")
  }
  server.handle(Ack("s1"))
  let done = server.take_outbox()
  if done.length() != 1 || !rpc_msg_is_exit(done[0], "s1", Success) {
    return Err("stream exit after last ack")
  }
  let st = server.stats()
  if st.acks < 3 {
    return Err("ack stats \{st.acks}")
  }
  if st.max_unacked != 1 {
    return Err("max_unacked \{st.max_unacked} (want 1 with acks on)")
  }
  // StreamUpperOnce + Interrupt mid-flight
  server.handle(Request("s2", "once", @utf8.encode("hi")))
  let once = server.take_outbox()
  if once.length() != 1 || !rpc_msg_is_chunk(once[0], "s2", @utf8.encode("HI")) {
    return Err("once chunk")
  }
  server.handle(Interrupt("s2"))
  let interrupted = server.take_outbox()
  if interrupted.length() != 1 ||
    !rpc_msg_is_exit(interrupted[0], "s2", Interrupted) {
    return Err("interrupt mid-stream")
  }
  // Unknown Interrupt id still answers Exit(Interrupted)
  server.handle(Interrupt("ghost"))
  let ghost = server.take_outbox()
  if ghost.length() != 1 || !rpc_msg_is_exit(ghost[0], "ghost", Interrupted) {
    return Err("unknown interrupt exit")
  }
  // Ping → Pong
  server.handle(Ping)
  let pong = server.take_outbox()
  if pong.length() != 1 {
    return Err("pong missing")
  }
  match pong[0] {
    Pong => ()
    _ => return Err("expected Pong")
  }
  // Duplicate Request id ignored
  server.handle(Request("dup", "chunks", @utf8.encode("x,y")))
  let _ = server.take_outbox()
  server.handle(Request("dup", "chunks", @utf8.encode("z,w")))
  let dup_idle = server.take_outbox()
  if dup_idle.length() != 0 {
    return Err("duplicate id should be ignored")
  }
  server.handle(Interrupt("dup"))
  let _ = server.take_outbox()
  // No-ack server: all Chunks + Exit in one Request
  let noack = RpcServer::new(RpcServerOptions::no_ack())
  noack.register("chunks", StreamComma)
  noack.handle(Request("n1", "chunks", @utf8.encode("p,q")))
  let burst = noack.take_outbox()
  if burst.length() != 3 {
    return Err("no-ack burst len \{burst.length()}")
  }
  if !rpc_msg_is_chunk(burst[0], "n1", @utf8.encode("p")) {
    return Err("no-ack chunk0")
  }
  if !rpc_msg_is_chunk(burst[1], "n1", @utf8.encode("q")) {
    return Err("no-ack chunk1")
  }
  if !rpc_msg_is_exit(burst[2], "n1", Success) {
    return Err("no-ack exit")
  }
  server.close()

  // --- pthread Connection readers (threadedOk) ---
  // The endpoint spawns a reader thread that
  // drains conn.reader and writes replies; guest open/send/poll/close.
  pipes.register_memory("threaded-upper", ThreadedUpper)
  pipes.register_memory("threaded-echo", ThreadedEcho)
  let ht = match pipes.open("threaded-upper") {
    Err(e) => return Err("threaded open upper: \{e}")
    Ok(h) => h
  }
  let t_payload = @utf8.encode("frame")
  if !pipes.send(ht, t_payload) {
    return Err("threaded send failed")
  }
  // Reader thread needs a short wait (not sync-on-send).
  let t_got = match pipes.poll(ht, 200.0) {
    Data(b) => b
    Empty => return Err("threaded poll empty after send")
    Failed(e) => return Err(e)
    Closed => return Err("threaded poll closed after send")
  }
  if !rpc_bytes_eq(t_got, @utf8.encode("FRAME")) {
    return Err("threaded upper mismatch \{rpc_bytes_to_string(t_got)}")
  }
  match pipes.poll(ht, 0.0) {
    Empty => ()
    Data(_) => return Err("threaded expected empty after drain")
    Failed(e) => return Err(e)
    Closed => return Err("threaded unexpected closed")
  }
  let he = match pipes.open("threaded-echo") {
    Err(e) => return Err("threaded open echo: \{e}")
    Ok(h) => h
  }
  let hi2 = @utf8.encode("Hi")
  if !pipes.send(he, hi2) {
    return Err("threaded echo send failed")
  }
  match pipes.poll(he, 200.0) {
    Data(b) => if !rpc_bytes_eq(b, hi2) { return Err("threaded echo mismatch") }
    _ => return Err("threaded echo poll")
  }
  // Multi-chunk: two sends, two reads across the same reader thread.
  if !pipes.send(ht, @utf8.encode("ab")) {
    return Err("threaded second send failed")
  }
  if !pipes.send(ht, @utf8.encode("cd")) {
    return Err("threaded third send failed")
  }
  match pipes.poll(ht, 200.0) {
    Data(b) =>
      if !rpc_bytes_eq(b, @utf8.encode("AB")) {
        return Err("threaded multi0 \{rpc_bytes_to_string(b)}")
      }
    _ => return Err("threaded multi0 poll")
  }
  match pipes.poll(ht, 200.0) {
    Data(b) =>
      if !rpc_bytes_eq(b, @utf8.encode("CD")) {
        return Err("threaded multi1 \{rpc_bytes_to_string(b)}")
      }
    _ => return Err("threaded multi1 poll")
  }
  match pipes.close(ht) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match pipes.poll(ht, 0.0) {
    Closed => ()
    _ => return Err("threaded closed handle should poll Closed")
  }
  match pipes.close(he) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match pipes.close_all() {
    Err(e) => return Err(e)
    Ok(_) => ()
  }

  let out = StringBuilder()
  out.write_string("{\"openOk\":true,\"missingDenied\":true,\"sendOk\":true,")
  out.write_string(
    "\"pollOk\":true,\"upperOk\":true,\"echoOk\":true,\"emptyOk\":true,",
  )
  out.write_string(
    "\"closeOk\":true,\"closedPollOk\":true,\"badHandleOk\":true,",
  )
  out.write_string(
    "\"waitMsOk\":true,\"routerOk\":true,\"serveOk\":true,\"wakeOk\":true,",
  )
  out.write_string("\"streamOk\":true,\"ackOk\":true,\"threadedOk\":true,")
  // --- SchemaBinary RpcMessage wire (messageWireOk) ---
  let wire = match rpc_message_wire_smoke() {
    Err(e) => return Err("messageWire: \{e}")
    Ok(s) => s
  }
  if wire.find("\"messageWireOk\":true") is None {
    return Err("messageWireOk missing: \{wire}")
  }
  out.write_string("\"messageWireOk\":true,")
  // --- TransportConn serve + thin RpcClient (transportServeOk / client*) ---
  let conn = match rpc_transport_client_smoke() {
    Err(e) => return Err("transportClient: \{e}")
    Ok(s) => s
  }
  if conn.find("\"transportServeOk\":true") is None {
    return Err("transportServeOk missing: \{conn}")
  }
  if conn.find("\"clientRoundTripOk\":true") is None {
    return Err("clientRoundTripOk missing: \{conn}")
  }
  if conn.find("\"clientStreamOk\":true") is None {
    return Err("clientStreamOk missing: \{conn}")
  }
  out.write_string("\"transportServeOk\":true,")
  out.write_string("\"clientRoundTripOk\":true,")
  out.write_string("\"clientStreamOk\":true,")
  // --- WS :9466 transport (handshake + /registry loopback) ---
  let ws = match ws_result {
    Err(e) => return Err("ws: \{e}")
    Ok(s) => s
  }
  let ws_flags = [
    "wsAcceptKeyOk", "wsFramingOk", "wsLoopbackHandshakeOk", "wsRegistryPathOk",
  ]
  let mut wi = 0
  while wi < ws_flags.length() {
    let key = ws_flags[wi]
    if ws.find("\"\{key}\":true") is None {
      return Err("\{key} missing: \{ws}")
    }
    out.write_string("\"\{key}\":true,")
    wi = wi + 1
  }
  // Fixed :9466 — listenOk when we bound; pathOk when Upgrade worked (listen
  // or dial-into-busy-hub). Require at least one true (smoke already gates).
  let hub_listen = ws.find("\"wsHubListen9466Ok\":true") is Some(_)
  let hub_path = ws.find("\"wsHubRegistryPath9466Ok\":true") is Some(_)
  if !(hub_listen || hub_path) {
    return Err("wsHub9466 flags missing: \{ws}")
  }
  if hub_listen {
    out.write_string("\"wsHubListen9466Ok\":true,")
  } else {
    out.write_string("\"wsHubListen9466Ok\":false,")
  }
  if hub_path {
    out.write_string("\"wsHubRegistryPath9466Ok\":true,")
  } else {
    out.write_string("\"wsHubRegistryPath9466Ok\":false,")
  }
  // DevTools flags: the `rpc_smoke_probe` merges on top of this.
  out.write_string("\"handle\":\{handle}}")
  Ok(out.to_string())
}
