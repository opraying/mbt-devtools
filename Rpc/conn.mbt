///|
/// RPC Phase B2 — Serve on `TransportConn` + thin Memory `RpcClient`.
/// Drives Memory `RpcServer` from SchemaBinary framed `RpcWireMessage`
/// Request/Ack/Interrupt/Ping bytes; emits Chunk/Exit/Pong on the connection
/// (sync poll; threads later). Thin `RpcClient` mirrors the thin client
/// unary/stream + ack backpressure for a Memory round-trip probe (B3 thin
/// slice in this cut). Full Exit SchemaBinary / RpcMethod / DevTools deferred.
/// Probe flags: `transportServeOk`, `clientRoundTripOk`, `clientStreamOk`.

///|
/// Hashable pending key for `RpcRequestId` (mirrors Rust `RequestId::key`).
pub fn rpc_request_id_key(id : RpcRequestId) -> String {
  match id {
    Number(n) => "n:" + n.reinterpret_as_uint64().to_string()
    String(s) => "s:" + s
  }
}

///|
/// Memory-only Exit hole: 1-byte cause tag + raw payload (not Effect exitSchema).
fn rpc_memory_encode_exit(cause : RpcExitCause, payload : Bytes) -> Bytes {
  let tag : Byte = match cause {
    Success => b'\x00'
    Fail => b'\x01'
    Die => b'\x02'
    Interrupted => b'\x03'
  }
  let n = 1 + payload.length()
  let arr : Array[Byte] = Array::make(n, b'\x00')
  arr[0] = tag
  let mut i = 0
  while i < payload.length() {
    arr[1 + i] = payload[i]
    i = i + 1
  }
  Bytes::from_array(arr[:])
}

///|
fn rpc_memory_decode_exit(
  hole : Bytes,
) -> Result[(RpcExitCause, Bytes), String] {
  if hole.length() < 1 {
    return Err("empty memory exit hole")
  }
  let cause = match hole[0] {
    b'\x00' => Success
    b'\x01' => Fail
    b'\x02' => Die
    b'\x03' => Interrupted
    _ => return Err("bad memory exit cause tag")
  }
  Ok((cause, rpc_bytes_slice(hole, 1, hole.length())))
}

///|
/// Resolve a Memory typed id string back to a wire `RpcRequestId`.
fn rpc_request_id_from_memory(
  id : String,
  ids : Map[String, RpcRequestId],
) -> RpcRequestId {
  match ids.get(id) {
    Some(rid) => rid
    None =>
      // Bare Memory probe ids (no wire map) travel as String.
      String(id)
  }
}

///|
/// Wire envelope → Memory typed `RpcMessage` (Request/Ack/Interrupt/Ping).
fn rpc_wire_to_typed(
  msg : RpcWireMessage,
  ids : Map[String, RpcRequestId],
) -> Result[RpcMessage, String] {
  match msg {
    Request(req) => {
      let key = rpc_request_id_key(req.id)
      ids.set(key, req.id)
      Ok(Request(key, req.tag, req.payload))
    }
    Ack(rid) => {
      let key = rpc_request_id_key(rid)
      ids.set(key, rid)
      Ok(Ack(key))
    }
    Interrupt(rid) => {
      let key = rpc_request_id_key(rid)
      ids.set(key, rid)
      Ok(Interrupt(key))
    }
    Ping => Ok(Ping)
    Eof => Err("eof") // serve loop handles close
    Chunk(_, _) | Exit(_, _) | Defect(_) | Pong =>
      Err("server received client-only envelope")
  }
}

///|
/// Memory typed outbox → wire envelope (Chunk/Exit/Pong/Defect).
fn rpc_typed_to_wire(
  msg : RpcMessage,
  ids : Map[String, RpcRequestId],
) -> Result[RpcWireMessage, String] {
  match msg {
    Chunk(id, values) => {
      let rid = rpc_request_id_from_memory(id, ids)
      Ok(Chunk(rid, values))
    }
    Exit(id, cause, payload) => {
      let rid = rpc_request_id_from_memory(id, ids)
      Ok(Exit(rid, rpc_memory_encode_exit(cause, payload)))
    }
    Pong => Ok(Pong)
    Defect(s) => Ok(Defect(@utf8.encode(s)))
    Request(_, _, _) | Ack(_) | Interrupt(_) | Ping =>
      Err("client received server-only envelope")
  }
}

///|
/// Sync Memory serve on one `TransportConn` end (Rust `serve` read loop without
/// handler threads — Memory `RpcServer` already stages stream Chunks).
pub(all) struct RpcTransportServe {
  conn : TransportConn
  server : RpcServer
  mut parser : FrameParser
  /// Wire id by Memory request key (for Chunk/Exit re-encode).
  mut ids : Map[String, RpcRequestId]
  mut closed : Bool
}

///|
pub fn RpcTransportServe::new(
  conn : TransportConn,
  server : RpcServer,
) -> RpcTransportServe {
  { conn, server, parser: FrameParser::default(), ids: Map([]), closed: false, }
}

///|
pub fn RpcTransportServe::server(self : RpcTransportServe) -> RpcServer {
  self.server
}

///|
pub fn RpcTransportServe::closed(self : RpcTransportServe) -> Bool {
  self.closed
}

///|
fn RpcTransportServe::flush_outbox(
  self : RpcTransportServe,
) -> Result[Unit, String] {
  let out = self.server.take_outbox()
  let mut i = 0
  while i < out.length() {
    let wire = match rpc_typed_to_wire(out[i], self.ids) {
      Err(e) => return Err("typed→wire: \{e}")
      Ok(w) => w
    }
    let frame = match wire.encode() {
      Err(e) => return Err("encode out: \{e}")
      Ok(b) => b
    }
    match self.conn.write_frames(frame) {
      Err(e) => return Err("write out: \{e}")
      Ok(_) => ()
    }
    i = i + 1
  }
  Ok(())
}

///|
fn RpcTransportServe::handle_frame(
  self : RpcTransportServe,
  frame : Bytes,
) -> Result[Unit, String] {
  let wire = match RpcWireMessage::decode(frame) {
    Err(e) => return Err("decode: \{e}")
    Ok(m) => m
  }
  match wire {
    Eof => {
      self.server.close()
      match self.flush_outbox() {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
      self.conn.close()
      self.closed = true
      return Ok(())
    }
    _ => ()
  }
  let typed = match rpc_wire_to_typed(wire, self.ids) {
    Err(e) => return Err("wire→typed: \{e}")
    Ok(m) => m
  }
  self.server.handle(typed)
  self.flush_outbox()
}

///|
/// Non-blocking drain: read available transport chunks, decode frames, drive
/// `RpcServer`, write Chunk/Exit/Pong. Returns frames handled this call.
pub fn RpcTransportServe::poll(
  self : RpcTransportServe,
) -> Result[Int32, String] {
  if self.closed {
    return Ok(0)
  }
  let mut handled : Int32 = 0
  let mut spinning = true
  while spinning {
    match self.conn.poll_chunk() {
      Empty => spinning = false
      Eof => {
        self.server.close()
        match self.flush_outbox() {
          Err(e) => return Err(e)
          Ok(_) => ()
        }
        self.conn.close()
        self.closed = true
        spinning = false
      }
      Data(chunk) => {
        let frames = match self.parser.feed(chunk) {
          Err(e) => return Err("FrameParser: \{e}")
          Ok(fs) => fs
        }
        let mut i = 0
        while i < frames.length() {
          match self.handle_frame(frames[i]) {
            Err(e) => return Err(e)
            Ok(_) => ()
          }
          handled = handled + 1
          if self.closed {
            return Ok(handled)
          }
          i = i + 1
        }
      }
    }
  }
  Ok(handled)
}

///|
/// Thin Memory client options (`ClientOptions` subset).
pub(all) struct RpcClientOptions {
  /// Max queued stream Chunks before Ack is deferred (`stream_buffer`).
  stream_buffer : Int32
}

///|
pub fn RpcClientOptions::default() -> RpcClientOptions {
  { stream_buffer: 16, }
}

///|
pub fn RpcClientOptions::buffer(n : Int32) -> RpcClientOptions {
  { stream_buffer: n, }
}

///|
struct RpcUnarySlot {
  mut done : Bool
  mut cause : RpcExitCause
  mut payload : Bytes
}

///|
struct RpcStreamSlot {
  mut items : Array[Bytes]
  mut done : Bool
  mut cause : RpcExitCause
  mut ack_owed : Bool
  capacity : Int32
  id : RpcRequestId
}

///|
enum RpcClientPending {
  Unary(RpcUnarySlot)
  Stream(RpcStreamSlot)
}

///|
/// Thin Memory `RpcClient` — sync pump (no reader thread). Caller alternates
/// `RpcTransportServe::poll` with `RpcClient::pump` on a duplex pair.
pub(all) struct RpcClient {
  conn : TransportConn
  options : RpcClientOptions
  mut parser : FrameParser
  mut next_id : Int32
  mut pending : Map[String, RpcClientPending]
  mut closed : Bool
}

///|
pub fn RpcClient::new(
  conn : TransportConn,
  options : RpcClientOptions,
) -> RpcClient {
  {
    conn,
    options,
    parser: FrameParser::default(),
    next_id: 1,
    pending: Map([]),
    closed: false,
  }
}

///|
fn RpcClient::alloc_id(self : RpcClient) -> RpcRequestId {
  let n = self.next_id
  self.next_id = self.next_id + 1
  // String ids keep Memory RpcServer keys stable without f64 bit packing.
  String(n.to_string())
}

///|
fn RpcClient::send_wire(
  self : RpcClient,
  msg : RpcWireMessage,
) -> Result[Unit, String] {
  if self.closed {
    return Err("client closed")
  }
  let frame = match msg.encode() {
    Err(e) => return Err("client encode: \{e}")
    Ok(b) => b
  }
  match self.conn.write_frames(frame) {
    Err(e) => Err("client write: \{e}")
    Ok(_) => Ok(())
  }
}

///|
fn RpcClient::send_ack(
  self : RpcClient,
  id : RpcRequestId,
) -> Result[Unit, String] {
  self.send_wire(Ack(id))
}

///|
/// Start a unary Request; result available via `take_unary` after pumps.
pub fn RpcClient::start_unary(
  self : RpcClient,
  tag : String,
  payload : Bytes,
) -> Result[String, String] {
  let id = self.alloc_id()
  let key = rpc_request_id_key(id)
  let slot : RpcUnarySlot = {
    done: false,
    cause: Success,
    payload: Bytes::make(0, b'\x00'),
  }
  self.pending.set(key, Unary(slot))
  let req : RpcWireRequest = {
    id,
    tag,
    payload,
    headers: [],
    is_notification: false,
    trace_id: None,
    span_id: None,
    sampled: None,
  }
  match self.send_wire(Request(req)) {
    Err(e) => {
      self.pending.remove(key)
      Err(e)
    }
    Ok(_) => Ok(key)
  }
}

///|
/// Start a stream Request; drain via `stream_next` + pumps (Ack backpressure).
pub fn RpcClient::start_stream(
  self : RpcClient,
  tag : String,
  payload : Bytes,
) -> Result[String, String] {
  let id = self.alloc_id()
  let key = rpc_request_id_key(id)
  let cap = self.options.stream_buffer
  let slot : RpcStreamSlot = {
    items: [],
    done: false,
    cause: Success,
    ack_owed: false,
    capacity: cap,
    id,
  }
  self.pending.set(key, Stream(slot))
  let req : RpcWireRequest = {
    id,
    tag,
    payload,
    headers: [],
    is_notification: false,
    trace_id: None,
    span_id: None,
    sampled: None,
  }
  match self.send_wire(Request(req)) {
    Err(e) => {
      self.pending.remove(key)
      Err(e)
    }
    Ok(_) => Ok(key)
  }
}

///|
fn RpcClient::on_message(
  self : RpcClient,
  msg : RpcWireMessage,
) -> Result[Unit, String] {
  match msg {
    Chunk(rid, values) => {
      let key = rpc_request_id_key(rid)
      match self.pending.get(key) {
        None => Ok(()) // late / unknown — ignore
        Some(Unary(_)) => Err("chunk for unary \{key}")
        Some(Stream(slot)) => {
          if slot.done {
            return Ok(())
          }
          slot.items.push(values)
          let ack_now = slot.items.length() < slot.capacity
          if ack_now {
            self.send_ack(rid)
          } else {
            slot.ack_owed = true
            Ok(())
          }
        }
      }
    }
    Exit(rid, hole) => {
      let key = rpc_request_id_key(rid)
      let (cause, payload) = match rpc_memory_decode_exit(hole) {
        Err(e) => return Err(e)
        Ok(v) => v
      }
      match self.pending.get(key) {
        None => Ok(())
        Some(Unary(slot)) => {
          slot.done = true
          slot.cause = cause
          slot.payload = payload
          Ok(())
        }
        Some(Stream(slot)) => {
          slot.done = true
          slot.cause = cause
          let _ = payload
          Ok(())
        }
      }
    }
    Pong => Ok(())
    Defect(b) => Err("defect: \{rpc_bytes_to_string(b)}")
    Ping =>
      // Server should not ping in Memory sync probe; answer Pong anyway.
      self.send_wire(Pong)
    Ack(_) | Interrupt(_) | Request(_) | Eof =>
      Err("client received server-bound envelope")
  }
}

///|
/// Non-blocking: read available frames and update pending unary/stream state
/// (may write Ack for stream backpressure).
pub fn RpcClient::pump(self : RpcClient) -> Result[Int32, String] {
  if self.closed {
    return Ok(0)
  }
  let mut handled : Int32 = 0
  let mut spinning = true
  while spinning {
    match self.conn.poll_chunk() {
      Empty => spinning = false
      Eof => {
        self.closed = true
        spinning = false
      }
      Data(chunk) => {
        let frames = match self.parser.feed(chunk) {
          Err(e) => return Err("client FrameParser: \{e}")
          Ok(fs) => fs
        }
        let mut i = 0
        while i < frames.length() {
          let wire = match RpcWireMessage::decode(frames[i]) {
            Err(e) => return Err("client decode: \{e}")
            Ok(m) => m
          }
          match self.on_message(wire) {
            Err(e) => return Err(e)
            Ok(_) => ()
          }
          handled = handled + 1
          i = i + 1
        }
      }
    }
  }
  Ok(handled)
}

///|
/// `Some(payload)` when unary Exit(Success) arrived; `None` still pending.
pub fn RpcClient::take_unary(
  self : RpcClient,
  key : String,
) -> Result[Bytes?, String] {
  match self.pending.get(key) {
    None => Err("unknown unary \{key}")
    Some(Stream(_)) => Err("\{key} is a stream")
    Some(Unary(slot)) =>
      if !slot.done {
        Ok(None)
      } else {
        self.pending.remove(key)
        if slot.cause != Success {
          Err("unary exit not Success")
        } else {
          Ok(Some(slot.payload))
        }
      }
  }
}

///|
/// Pop one stream Chunk if queued; sends deferred Ack when buffer drains.
/// `None` means no item yet (caller should pump / serve.poll). When stream
/// finished with empty queue, returns `Err("stream done")` after Exit.
pub fn RpcClient::stream_next(
  self : RpcClient,
  key : String,
) -> Result[Bytes?, String] {
  match self.pending.get(key) {
    None => Err("unknown stream \{key}")
    Some(Unary(_)) => Err("\{key} is unary")
    Some(Stream(slot)) => {
      if slot.items.length() > 0 {
        let item = slot.items[0]
        let rest : Array[Bytes] = []
        let mut i = 1
        while i < slot.items.length() {
          rest.push(slot.items[i])
          i = i + 1
        }
        slot.items = rest
        if slot.ack_owed {
          slot.ack_owed = false
          match self.send_ack(slot.id) {
            Err(e) => return Err(e)
            Ok(_) => ()
          }
        }
        return Ok(Some(item))
      }
      if slot.done {
        self.pending.remove(key)
        if slot.cause != Success {
          return Err("stream exit not Success")
        }
        return Err("stream done")
      }
      Ok(None)
    }
  }
}

///|
pub fn RpcClient::close(self : RpcClient) -> Unit {
  let _ = self.send_wire(Eof)
  self.conn.close()
  self.closed = true
}

///|
/// Cooperative Memory round-trip: alternate serve.poll ↔ client.pump.
fn rpc_coop_step(
  serve : RpcTransportServe,
  client : RpcClient,
) -> Result[Unit, String] {
  match serve.poll() {
    Err(e) => return Err("serve: \{e}")
    Ok(_) => ()
  }
  match client.pump() {
    Err(e) => return Err("pump: \{e}")
    Ok(_) => ()
  }
  Ok(())
}

///|
/// B2/B3 thin probe: TransportConn serve + RpcClient unary/stream+ack.
/// Returns JSON fragment flags for `__holtRpcProbe`.
pub fn rpc_transport_client_smoke() -> Result[String, String] {
  // --- transportServeOk: framed Request → Chunk/Exit on connection ---
  let (c_conn, s_conn) = transport_in_process()
  let server = RpcServer::new(RpcServerOptions::default())
  server.register("upper", UnaryUpper)
  server.register("chunks", StreamComma)
  let serve = RpcTransportServe::new(s_conn, server)
  // Client-side raw write of SchemaBinary Request (no RpcClient yet).
  let req_id = String("t1")
  let req_msg : RpcWireMessage = Request({
    id: req_id,
    tag: "upper",
    payload: @utf8.encode("frame"),
    headers: [],
    is_notification: false,
    trace_id: None,
    span_id: None,
    sampled: None,
  })
  let req_frame = match req_msg.encode() {
    Err(e) => return Err("serve encode req: \{e}")
    Ok(b) => b
  }
  match c_conn.write_frames(req_frame) {
    Err(e) => return Err("serve write req: \{e}")
    Ok(_) => ()
  }
  match serve.poll() {
    Err(e) => return Err("serve poll unary: \{e}")
    Ok(n) => if n < 1 { return Err("serve handled 0 frames") }
  }
  // Read Exit on client end.
  let mut got_exit = false
  let mut exit_payload = Bytes::make(0, b'\x00')
  match c_conn.poll_chunk() {
    Empty => return Err("serve unary: no response chunk")
    Eof => return Err("serve unary: eof")
    Data(chunk) => {
      let parser = FrameParser::default()
      let frames = match parser.feed(chunk) {
        Err(e) => return Err("serve unary parser: \{e}")
        Ok(fs) => fs
      }
      if frames.length() < 1 {
        return Err("serve unary: no frame")
      }
      match RpcWireMessage::decode(frames[0]) {
        Err(e) => return Err("serve unary decode: \{e}")
        Ok(Exit(rid, hole)) => {
          match rid {
            String(s) => if s != "t1" { return Err("serve unary id \{s}") }
            Number(_) => return Err("serve unary expected string id")
          }
          let (cause, payload) = match rpc_memory_decode_exit(hole) {
            Err(e) => return Err(e)
            Ok(v) => v
          }
          if cause != Success {
            return Err("serve unary cause not Success")
          }
          if !rpc_bytes_eq(payload, @utf8.encode("FRAME")) {
            return Err("serve unary payload \{rpc_bytes_to_string(payload)}")
          }
          got_exit = true
          exit_payload = payload
        }
        Ok(_) => return Err("serve unary expected Exit")
      }
    }
  }
  if !got_exit || exit_payload.length() == 0 {
    return Err("serve unary missing exit")
  }
  // Stream path on same serve: Request → Chunk → Ack → Chunk → … → Exit
  let stream_req : RpcWireMessage = Request({
    id: String("t2"),
    tag: "chunks",
    payload: @utf8.encode("a,b"),
    headers: [],
    is_notification: false,
    trace_id: None,
    span_id: None,
    sampled: None,
  })
  let stream_frame = match stream_req.encode() {
    Err(e) => return Err(e)
    Ok(b) => b
  }
  match c_conn.write_frames(stream_frame) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match serve.poll() {
    Err(e) => return Err("serve stream poll: \{e}")
    Ok(_) => ()
  }
  match c_conn.poll_chunk() {
    Data(chunk) => {
      let parser = FrameParser::default()
      let frames = match parser.feed(chunk) {
        Err(e) => return Err(e)
        Ok(fs) => fs
      }
      if frames.length() != 1 {
        return Err("serve stream want 1 chunk frame, got \{frames.length()}")
      }
      match RpcWireMessage::decode(frames[0]) {
        Ok(Chunk(String("t2"), values)) =>
          if !rpc_bytes_eq(values, @utf8.encode("a")) {
            return Err("serve stream chunk0")
          }
        Ok(_) => return Err("serve stream expected Chunk a")
        Err(e) => return Err(e)
      }
    }
    _ => return Err("serve stream no chunk")
  }
  // Ack releases next Chunk.
  let ack_msg : RpcWireMessage = Ack(String("t2"))
  let ack_frame = match ack_msg.encode() {
    Err(e) => return Err(e)
    Ok(b) => b
  }
  match c_conn.write_frames(ack_frame) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match serve.poll() {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match c_conn.poll_chunk() {
    Data(chunk) => {
      let parser = FrameParser::default()
      let frames = match parser.feed(chunk) {
        Err(e) => return Err(e)
        Ok(fs) => fs
      }
      match RpcWireMessage::decode(frames[0]) {
        Ok(Chunk(String("t2"), values)) =>
          if !rpc_bytes_eq(values, @utf8.encode("b")) {
            return Err("serve stream chunk1")
          }
        Ok(_) => return Err("serve stream expected Chunk b")
        Err(e) => return Err(e)
      }
    }
    _ => return Err("serve stream no chunk1")
  }
  match c_conn.write_frames(ack_frame) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match serve.poll() {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match c_conn.poll_chunk() {
    Data(chunk) => {
      let parser = FrameParser::default()
      let frames = match parser.feed(chunk) {
        Err(e) => return Err(e)
        Ok(fs) => fs
      }
      match RpcWireMessage::decode(frames[0]) {
        Ok(Exit(String("t2"), hole)) => {
          let (cause, _) = match rpc_memory_decode_exit(hole) {
            Err(e) => return Err(e)
            Ok(v) => v
          }
          if cause != Success {
            return Err("serve stream exit cause")
          }
        }
        Ok(_) => return Err("serve stream expected Exit")
        Err(e) => return Err(e)
      }
    }
    _ => return Err("serve stream no exit")
  }
  c_conn.close()
  let _ = serve.poll()

  // --- clientRoundTripOk: thin RpcClient unary ---
  let (cc, ss) = transport_in_process()
  let server2 = RpcServer::new(RpcServerOptions::default())
  server2.register("upper", UnaryUpper)
  server2.register("chunks", StreamComma)
  let serve2 = RpcTransportServe::new(ss, server2)
  let client = RpcClient::new(cc, RpcClientOptions::default())
  let ukey = match client.start_unary("upper", @utf8.encode("hi")) {
    Err(e) => return Err("start_unary: \{e}")
    Ok(k) => k
  }
  let mut unary_payload : Bytes? = None
  let mut spins = 0
  while spins < 16 {
    match rpc_coop_step(serve2, client) {
      Err(e) => return Err("unary coop: \{e}")
      Ok(_) => ()
    }
    match client.take_unary(ukey) {
      Err(e) => return Err("take_unary: \{e}")
      Ok(Some(b)) => {
        unary_payload = Some(b)
        break
      }
      Ok(None) => spins = spins + 1
    }
  }
  match unary_payload {
    None => return Err("client unary timeout")
    Some(b) =>
      if !rpc_bytes_eq(b, @utf8.encode("HI")) {
        return Err("client unary \{rpc_bytes_to_string(b)}")
      }
  }

  // --- clientStreamOk: stream + ack backpressure (buffer=1) ---
  let (cc3, ss3) = transport_in_process()
  let server3 = RpcServer::new(RpcServerOptions::default())
  server3.register("chunks", StreamComma)
  let serve3 = RpcTransportServe::new(ss3, server3)
  let client3 = RpcClient::new(cc3, RpcClientOptions::buffer(1))
  let skey = match client3.start_stream("chunks", @utf8.encode("x,y,z")) {
    Err(e) => return Err("start_stream: \{e}")
    Ok(k) => k
  }
  let collected : Array[Bytes] = []
  let mut stream_done = false
  spins = 0
  while spins < 64 && !stream_done {
    match rpc_coop_step(serve3, client3) {
      Err(e) => return Err("stream coop: \{e}")
      Ok(_) => ()
    }
    // Extra serve.poll after client may have written Ack.
    match serve3.poll() {
      Err(e) => return Err("stream serve: \{e}")
      Ok(_) => ()
    }
    match client3.pump() {
      Err(e) => return Err("stream pump: \{e}")
      Ok(_) => ()
    }
    match client3.stream_next(skey) {
      Ok(Some(item)) => collected.push(item)
      Ok(None) => spins = spins + 1
      Err(msg) =>
        if msg == "stream done" {
          stream_done = true
        } else {
          return Err("stream_next: \{msg}")
        }
    }
  }
  if !stream_done {
    return Err("client stream timeout (got \{collected.length()})")
  }
  if collected.length() != 3 {
    return Err("client stream len \{collected.length()}")
  }
  if !rpc_bytes_eq(collected[0], @utf8.encode("x")) ||
    !rpc_bytes_eq(collected[1], @utf8.encode("y")) ||
    !rpc_bytes_eq(collected[2], @utf8.encode("z")) {
    return Err("client stream values mismatch")
  }
  // With buffer=1, server must have seen acks (max_unacked == 1).
  let st = serve3.server().stats()
  if st.max_unacked != 1 {
    return Err("client stream max_unacked \{st.max_unacked}")
  }
  if st.acks < 3 {
    return Err("client stream acks \{st.acks}")
  }
  client3.close()
  let _ = serve3.poll()

  Ok(
    "{\"transportServeOk\":true,\"clientRoundTripOk\":true,\"clientStreamOk\":true}",
  )
}
