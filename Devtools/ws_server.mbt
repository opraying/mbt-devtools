///|
/// Real loopback TCP + RFC 6455 WebSocket server/client for `UiHostDevtools`.
/// Runs end-to-end SchemaBinary DevTools RPC (`devtools.hub` / `devtools.app`)
/// without requiring any JS host or Rust daemon.

///|
fn ws_rotl32(v : UInt32, bits : Int32) -> UInt32 {
  (v << bits) | (v >> (32 - bits))
}

///|
fn ws_read_be32(b : Bytes, off : Int32) -> UInt32 {
  let b0 = b[off].to_uint() << 24
  let b1 = b[off + 1].to_uint() << 16
  let b2 = b[off + 2].to_uint() << 8
  let b3 = b[off + 3].to_uint()
  b0 | b1 | b2 | b3
}

///|
fn ws_read_arr_be32(b : Array[Byte], off : Int32) -> UInt32 {
  let b0 = b[off].to_uint() << 24
  let b1 = b[off + 1].to_uint() << 16
  let b2 = b[off + 2].to_uint() << 8
  let b3 = b[off + 3].to_uint()
  b0 | b1 | b2 | b3
}

///|
fn ws_sha1_compress(state : Array[UInt32], w : Array[UInt32]) -> Unit {
  for i in 16..<80 {
    w[i] = ws_rotl32(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1)
  }
  let mut a = state[0]
  let mut b = state[1]
  let mut c = state[2]
  let mut d = state[3]
  let mut e = state[4]
  for i in 0..<80 {
    let (f, k) = if i < 20 {
      ((b & c) ^ ((b ^ 0xffffffffU) & d), 0x5a827999U)
    } else if i < 40 {
      (b ^ c ^ d, 0x6ed9eba1U)
    } else if i < 60 {
      ((b & c) | (b & d) | (c & d), 0x8f1bbcdcU)
    } else {
      (b ^ c ^ d, 0xca62c1d6U)
    }
    let temp = ws_rotl32(a, 5) + f + e + k + w[i]
    e = d
    d = c
    c = ws_rotl32(b, 30)
    b = a
    a = temp
  }
  state[0] = state[0] + a
  state[1] = state[1] + b
  state[2] = state[2] + c
  state[3] = state[3] + d
  state[4] = state[4] + e
}

///|
/// RFC 3174 SHA-1 digest used for RFC 6455 `Sec-WebSocket-Accept`.
pub fn ws_sha1(data : Bytes) -> Result[Bytes, String] {
  let state : Array[UInt32] = [
    0x67452301U, 0xefcdab89U, 0x98badcfeU, 0x10325476U, 0xc3d2e1f0U,
  ]
  let len = data.length()
  let w : Array[UInt32] = Array::make(80, 0U)
  let mut off = 0
  while off + 64 <= len {
    for i in 0..<16 {
      w[i] = ws_read_be32(data, off + i * 4)
    }
    ws_sha1_compress(state, w)
    off = off + 64
  }
  let rem = len - off
  let blocks = if rem >= 56 { 2 } else { 1 }
  let tail : Array[Byte] = Array::make(blocks * 64, b'\x00')
  for i in 0..<rem {
    tail[i] = data[off + i]
  }
  tail[rem] = b'\x80'
  let bit_len = len.to_uint64() * 8UL
  let len_off = blocks * 64 - 8
  for i in 0..<8 {
    let shift = 56 - i * 8
    tail[len_off + i] = ((bit_len >> shift) & 0xffUL).to_int().to_byte()
  }
  for blk in 0..<blocks {
    for i in 0..<16 {
      w[i] = ws_read_arr_be32(tail, blk * 64 + i * 4)
    }
    ws_sha1_compress(state, w)
  }
  let out : Array[Byte] = Array::make(20, b'\x00')
  for i in 0..<5 {
    let word = state[i]
    out[i * 4] = ((word >> 24) & 0xffU).reinterpret_as_int().to_byte()
    out[i * 4 + 1] = ((word >> 16) & 0xffU).reinterpret_as_int().to_byte()
    out[i * 4 + 2] = ((word >> 8) & 0xffU).reinterpret_as_int().to_byte()
    out[i * 4 + 3] = (word & 0xffU).reinterpret_as_int().to_byte()
  }
  Ok(Bytes::from_array(out[:]))
}

///|
priv struct OutboundWriteQueue {
  frames : Array[Bytes]
  mut head_off : Int32
}

///|
fn OutboundWriteQueue::new() -> OutboundWriteQueue {
  { frames: [], head_off: 0, }
}

///|
fn OutboundWriteQueue::push(self : OutboundWriteQueue, frame : Bytes) -> Unit {
  if frame.length() > 0 {
    self.frames.push(frame)
  }
}

///|
fn OutboundWriteQueue::pending_bytes(self : OutboundWriteQueue) -> Int32 {
  let mut total = 0
  let mut i = 0
  while i < self.frames.length() {
    let len = self.frames[i].length()
    let used = if i == 0 { self.head_off } else { 0 }
    if len > used {
      total = total + (len - used)
    }
    i = i + 1
  }
  total
}

///|
fn OutboundWriteQueue::drain(
  self : OutboundWriteQueue,
  conn : @rpc.TransportConn,
) -> Result[Int32, String] {
  let mut completed = 0
  let mut steps = 0
  while self.frames.length() > 0 && steps < 128 {
    steps = steps + 1
    let head = self.frames[0]
    let rem = head.length() - self.head_off
    if rem <= 0 {
      ignore(self.frames.remove(0))
      self.head_off = 0
      completed = completed + 1
      continue
    }
    let slice_len = if rem > 65536 { 65536 } else { rem }
    let chunk = @rpc.transport_bytes_slice(
      head,
      self.head_off,
      self.head_off + slice_len,
    )
    match @rpc.ws_conn_byte_write_step(conn, chunk) {
      Ok(Some(n)) => {
        if n <= 0 {
          break
        }
        self.head_off = self.head_off + n
        if self.head_off >= head.length() {
          ignore(self.frames.remove(0))
          self.head_off = 0
          completed = completed + 1
        }
      }
      Ok(None) => break
      Err(e) => return Err(e)
    }
  }
  Ok(completed)
}

///|
struct WsDevtoolsPeer {
  mut handshake : @rpc.WsServerHandshake?
  mut conn : @rpc.TransportConn?
  parser : @rpc.FrameParser
  outbound : OutboundWriteQueue
  mut path : String
  mut push_subscribed : Bool
  topics : Map[String, Bool]
  mut credit_mode : Bool
  mut push_credits : Int32
  mut coalesced_frame_reason : String?
  mut dropped_push_count : Int32
  mut closed : Bool
}

///|
fn parse_ws_push_params(path : String) -> (Bool, Array[String], Bool, Int32) {
  let q_idx = match path.find("?") {
    Some(i) => i
    None => return (false, [], false, 0)
  }
  let query = path.clamped_view(start=q_idx + 1, end=path.length()).to_owned()
  let mut push = false
  let topics : Array[String] = []
  let mut credits = 0
  for part in query.split("&") {
    let kv = part.to_owned()
    if kv == "push=1" || kv == "push=true" {
      push = true
    } else if kv.has_prefix("topics=") {
      let raw_t = kv.clamped_view(start=7, end=kv.length()).to_owned()
      for t in raw_t.split(",") {
        let trimmed = t.to_owned().trim().to_owned()
        if trimmed != "" {
          topics.push(trimmed)
        }
      }
    } else if kv.has_prefix("credits=") {
      let raw_c = kv.clamped_view(start=8, end=kv.length()).to_owned()
      let parsed = parse_ws_positive_int(raw_c)
      if parsed > 0 {
        credits = parsed
        push = true
      }
    }
  }
  (push, topics, credits > 0, credits)
}

///|
fn parse_ws_positive_int(raw : String) -> Int32 {
  let trimmed = raw.trim().to_owned()
  if trimmed == "" {
    return 0
  }
  let mut acc = 0
  for i in 0..<trimmed.length() {
    let c = trimmed.code_unit_at(i).to_int()
    if c < 48 || c > 57 {
      return 0
    }
    acc = acc * 10 + (c - 48)
    if acc > 64 {
      return 64
    }
  }
  acc
}

///|
fn peer_accepts_topic(p : WsDevtoolsPeer, topic : String) -> Bool {
  if p.topics.is_empty() {
    true
  } else {
    p.topics.get(topic).unwrap_or(false)
  }
}

///|
fn decode_ws_control_json(payload : Bytes) -> Map[String, Json] {
  let s = match
    @rpc.schema_binary_decode_layout(@rpc.SchemaBinaryLayout::Str, payload) {
    Ok(@rpc.SchemaBinaryValue::Str(text)) => text
    _ => @utf8.decode_lossy(payload[:])
  }
  match (@json.parse(s.trim().to_owned()) catch { _ => Json::null() }) {
    Object(m) => m
    _ => Map([])
  }
}

///|
fn iosurface_stats_snapshot() -> (String, String, String) {
  let entries = protocol_stats_sample().entries
  let mut sid = ""
  let mut ssz = ""
  let mut sseed = ""
  for pair in entries {
    match pair.0 {
      "iosurface_id" => sid = pair.1
      "iosurface_size" => ssz = pair.1
      "iosurface_seed" => sseed = pair.1
      _ => ()
    }
  }
  (sid, ssz, sseed)
}

///|
/// Non-blocking loopback TCP + RFC 6455 WebSocket DevTools server wrapping a
/// `UiHostDevtools[Node]` agent. Accepts `/registry` & `/devtools` clients and
/// dispatches SchemaBinary wire frames through `agent.hub()`.
pub struct WsDevtoolsServer[Node] {
  agent : UiHostDevtools[Node]
  listener : @rpc.TcpListener
  mut peers : Array[WsDevtoolsPeer]
  mut last_broadcast_frame : Int64
  mut last_broadcast_iosurface_seed : String
  mut last_broadcast_env_version : Int32
}

///|
pub fn[Node] WsDevtoolsServer::bind(
  agent : UiHostDevtools[Node],
  host~ : String = "127.0.0.1",
  port~ : Int32 = 9466,
) -> Result[WsDevtoolsServer[Node], String] {
  let listener = match @rpc.TcpListener::bind(host, port) {
    Err(e) => return Err(e)
    Ok(l) => l
  }
  let (_, _, sseed) = iosurface_stats_snapshot()
  Ok({
    agent,
    listener,
    peers: [],
    last_broadcast_frame: agent.frame_seq,
    last_broadcast_iosurface_seed: sseed,
    last_broadcast_env_version: agent.env_version,
  })
}

///|
pub fn[Node] WsDevtoolsServer::local_port(
  self : WsDevtoolsServer[Node],
) -> Int32 {
  self.listener.local_port()
}

///|
pub fn[Node] WsDevtoolsServer::client_count(
  self : WsDevtoolsServer[Node],
) -> Int32 {
  self.peers.length()
}

///|
pub fn[Node] WsDevtoolsServer::agent(
  self : WsDevtoolsServer[Node],
) -> UiHostDevtools[Node] {
  self.agent
}

///|
pub fn[Node] WsDevtoolsServer::peer_paths(
  self : WsDevtoolsServer[Node],
) -> Array[String] {
  self.peers.map(fn(p) { p.path })
}

///|
pub fn[Node] WsDevtoolsServer::pending_outbound_bytes(
  self : WsDevtoolsServer[Node],
) -> Int32 {
  let mut total = 0
  for p in self.peers {
    total = total + p.outbound.pending_bytes()
  }
  total
}

///|
pub fn[Node] WsDevtoolsServer::backpressure_stats(
  self : WsDevtoolsServer[Node],
) -> (Int32, Int32) {
  let mut pending = 0
  let mut dropped = 0
  for p in self.peers {
    pending = pending + p.outbound.pending_bytes()
    dropped = dropped + p.dropped_push_count
  }
  (pending, dropped)
}

///|
/// Accept pending TCP connections, advance non-blocking RFC 6455 upgrades, and
/// dispatch inbound SchemaBinary RPC wire frames via `agent.hub()`.
/// Returns total RPC request/control frames processed on this poll.
pub fn[Node] WsDevtoolsServer::poll(self : WsDevtoolsServer[Node]) -> Int32 {
  if !self.listener.is_open() {
    return 0
  }
  let mut accepts = 0
  while accepts < 32 {
    accepts = accepts + 1
    match self.listener.accept() {
      Ok(Some(stream)) =>
        match @rpc.WsServerHandshake::new(stream, stream.peer(), ws_sha1) {
          Ok(hs) =>
            self.peers.push({
              handshake: Some(hs),
              conn: None,
              parser: @rpc.FrameParser::default(),
              outbound: OutboundWriteQueue::new(),
              path: "/",
              push_subscribed: false,
              topics: Map([]),
              credit_mode: false,
              push_credits: 0,
              coalesced_frame_reason: None,
              dropped_push_count: 0,
              closed: false,
            })
          Err(_) => stream.close()
        }
      Ok(None) | Err(_) => break
    }
  }
  let mut processed = 0
  let mut i = 0
  while i < self.peers.length() {
    let p = self.peers[i]
    if !p.closed && p.conn is None {
      match p.handshake {
        Some(hs) =>
          match hs.poll() {
            Ok(Some((c, upg))) => {
              p.conn = Some(c)
              p.path = upg.path
              let (push_sub, topic_list, credit_mode, push_credits) = parse_ws_push_params(
                upg.path,
              )
              p.push_subscribed = push_sub
              p.topics.clear()
              for t in topic_list {
                p.topics[t] = true
              }
              p.credit_mode = credit_mode
              p.push_credits = push_credits
              p.handshake = None
            }
            Ok(None) => ()
            Err(_) => {
              hs.cancel()
              p.handshake = None
              p.closed = true
            }
          }
        None => p.closed = true
      }
    }
    if !p.closed {
      match p.conn {
        Some(c) => {
          match p.outbound.drain(c) {
            Ok(_) => ()
            Err(_) => {
              c.abort()
              p.closed = true
            }
          }
          let mut reads = 0
          while reads < 64 && !p.closed {
            reads = reads + 1
            match c.poll_chunk() {
              Empty => break
              Eof => {
                c.close()
                c.abort()
                p.closed = true
              }
              Data(chunk) =>
                match p.parser.feed(chunk) {
                  Err(_) => {
                    c.abort()
                    p.closed = true
                  }
                  Ok(frames) => {
                    let mut k = 0
                    while k < frames.length() {
                      let frame = frames[k]
                      match @rpc.RpcWireMessage::decode(frame) {
                        Ok(@rpc.RpcWireMessage::Request(req)) =>
                          if req.tag == "SubscribePush" {
                            p.push_subscribed = true
                          } else if req.tag == "SubscribeTopics" {
                            p.push_subscribed = true
                            let obj = decode_ws_control_json(req.payload)
                            match obj.get("topics") {
                              Some(Array(arr)) => {
                                p.topics.clear()
                                for item in arr {
                                  if item is String(t) && t != "" {
                                    p.topics[t] = true
                                  }
                                }
                              }
                              _ => ()
                            }
                            match obj.get("credits") {
                              Some(Number(n, ..)) => {
                                let cr = n.to_int()
                                if cr > 0 {
                                  p.credit_mode = true
                                  p.push_credits = cr.min(64)
                                }
                              }
                              _ => ()
                            }
                          } else if req.tag == "PushAck" {
                            let obj = decode_ws_control_json(req.payload)
                            let grant = match obj.get("credits") {
                              Some(Number(n, ..)) => n.to_int().max(1)
                              _ => 1
                            }
                            p.credit_mode = true
                            p.push_credits = (p.push_credits + grant).min(64)
                          }
                        _ => ()
                      }
                      match
                        @rpc.SchemaWireHandler::handle_wire_frame(
                          self.agent.hub,
                          frame,
                        ) {
                        Ok(replies) => {
                          let mut ri = 0
                          while ri < replies.length() {
                            p.outbound.push(
                              @rpc.ws_encode_binary_frame(c, replies[ri]),
                            )
                            ri = ri + 1
                          }
                          match p.outbound.drain(c) {
                            Ok(_) => ()
                            Err(_) => {
                              c.abort()
                              p.closed = true
                              break
                            }
                          }
                          processed = processed + 1
                        }
                        Err(_) => ()
                      }
                      k = k + 1
                    }
                  }
                }
            }
          }
        }
        None => ()
      }
    }
    i = i + 1
  }
  let kept : Array[WsDevtoolsPeer] = []
  let mut j = 0
  while j < self.peers.length() {
    if !self.peers[j].closed {
      kept.push(self.peers[j])
    }
    j = j + 1
  }
  self.peers = kept
  let mut has_push_peer = false
  for p in self.peers {
    if p.push_subscribed {
      has_push_peer = true
      break
    }
  }
  if has_push_peer {
    let (_, _, cur_seed) = iosurface_stats_snapshot()
    if self.agent.frame_seq != self.last_broadcast_frame ||
      cur_seed != self.last_broadcast_iosurface_seed {
      ignore(self.broadcast_frame_invalidated(reason="sync"))
    } else {
      // Flush coalesced frame invalidations to peers whose credits or queue
      // capacity recovered since the skipped push.
      for p in self.peers {
        if !p.closed &&
          p.push_subscribed &&
          peer_accepts_topic(p, "frame") &&
          p.outbound.pending_bytes() < 65536 &&
          (!p.credit_mode || p.push_credits > 0) {
          match p.coalesced_frame_reason {
            Some(reason) => {
              p.coalesced_frame_reason = None
              ignore(self.send_frame_invalidated_to_peer(p, reason))
            }
            None => ()
          }
        }
      }
    }
    if self.agent.env_version != self.last_broadcast_env_version {
      self.last_broadcast_env_version = self.agent.env_version
      ignore(
        self.broadcast_notification(
          "EnvironmentChanged",
          env_state_json(self.agent.env_state, self.agent.env_version),
          topic="env",
        ),
      )
    }
  }
  processed
}

///|
fn[Node] WsDevtoolsServer::frame_invalidated_payload_json(
  self : WsDevtoolsServer[Node],
  reason : String,
) -> String {
  let (sid, ssz, sseed) = iosurface_stats_snapshot()
  let obj : Map[String, Json] = Map([])
  obj["frame"] = Json::number(self.agent.frame_seq.to_double())
  obj["nodes"] = Json::number(
    self.agent.latest_telemetry.node_count.to_double(),
  )
  obj["iosurface_id"] = Json::string(sid)
  obj["iosurface_size"] = Json::string(ssz)
  obj["iosurface_seed"] = Json::string(sseed)
  obj["reason"] = Json::string(reason)
  Json::object(obj).stringify()
}

///|
fn[Node] WsDevtoolsServer::send_frame_invalidated_to_peer(
  self : WsDevtoolsServer[Node],
  p : WsDevtoolsPeer,
  reason : String,
) -> Bool {
  let msg : @rpc.RpcWireMessage = @rpc.RpcWireMessage::Request({
    id: @rpc.RpcRequestId::Number(0.0),
    tag: "FrameInvalidated",
    payload: @utf8.encode(self.frame_invalidated_payload_json(reason)),
    headers: [],
    is_notification: true,
    trace_id: None,
    span_id: None,
    sampled: None,
  })
  let wire_bytes = match msg.encode() {
    Ok(b) => b
    Err(_) => return false
  }
  match p.conn {
    Some(c) => {
      p.outbound.push(@rpc.ws_encode_binary_frame(c, wire_bytes))
      match p.outbound.drain(c) {
        Ok(_) => {
          if p.credit_mode && p.push_credits > 0 {
            p.push_credits = p.push_credits - 1
          }
          true
        }
        Err(_) => {
          c.abort()
          p.closed = true
          false
        }
      }
    }
    None => false
  }
}

///|
/// Broadcast one SchemaBinary notification wire frame (`is_notification=true`)
/// to every push-subscribed peer matching `topic` with outbound queue + credit
/// backpressure.
pub fn[Node] WsDevtoolsServer::broadcast_notification(
  self : WsDevtoolsServer[Node],
  tag : String,
  payload_json : String,
  topic~ : String = "frame",
) -> Int32 {
  if self.peers.is_empty() {
    return 0
  }
  let msg : @rpc.RpcWireMessage = @rpc.RpcWireMessage::Request({
    id: @rpc.RpcRequestId::Number(0.0),
    tag,
    payload: @utf8.encode(payload_json),
    headers: [],
    is_notification: true,
    trace_id: None,
    span_id: None,
    sampled: None,
  })
  let wire_bytes = match msg.encode() {
    Ok(b) => b
    Err(_) => return 0
  }
  let mut sent = 0
  let mut i = 0
  while i < self.peers.length() {
    let p = self.peers[i]
    if !p.closed && p.push_subscribed && peer_accepts_topic(p, topic) {
      let over_budget = (p.credit_mode && p.push_credits <= 0) ||
        p.outbound.pending_bytes() >= 131072
      if over_budget {
        p.dropped_push_count = p.dropped_push_count + 1
        if tag == "FrameInvalidated" {
          p.coalesced_frame_reason = Some("coalesced")
        }
      } else {
        match p.conn {
          Some(c) => {
            p.outbound.push(@rpc.ws_encode_binary_frame(c, wire_bytes))
            match p.outbound.drain(c) {
              Ok(_) => {
                if p.credit_mode && p.push_credits > 0 {
                  p.push_credits = p.push_credits - 1
                }
                if tag == "FrameInvalidated" {
                  p.coalesced_frame_reason = None
                }
                sent = sent + 1
              }
              Err(_) => {
                c.abort()
                p.closed = true
              }
            }
          }
          None => ()
        }
      }
    }
    i = i + 1
  }
  sent
}

///|
/// Push a lightweight `FrameInvalidated` notification carrying the current
/// `frame_seq`, `nodes`, and latest `IOSurface` metadata to all connected peers.
pub fn[Node] WsDevtoolsServer::broadcast_frame_invalidated(
  self : WsDevtoolsServer[Node],
  reason~ : String = "flush",
) -> Int32 {
  let (_, _, sseed) = iosurface_stats_snapshot()
  self.last_broadcast_frame = self.agent.frame_seq
  self.last_broadcast_iosurface_seed = sseed
  self.broadcast_notification(
    "FrameInvalidated",
    self.frame_invalidated_payload_json(reason),
    topic="frame",
  )
}

///|
/// Close all active peer sockets, close the TCP listener, and detach the agent.
pub fn[Node] WsDevtoolsServer::close(self : WsDevtoolsServer[Node]) -> Unit {
  let mut i = 0
  while i < self.peers.length() {
    let p = self.peers[i]
    match p.handshake {
      Some(hs) => hs.cancel()
      None => ()
    }
    match p.conn {
      Some(c) => {
        c.close()
        c.abort()
      }
      None => ()
    }
    p.closed = true
    i = i + 1
  }
  self.peers = []
  self.listener.close()
  self.agent.detach()
}

///|
/// Non-blocking RFC 6455 WebSocket DevTools RPC client over native TCP.
pub struct WsDevtoolsClient {
  mut handshake : @rpc.WsClientHandshake?
  mut conn : @rpc.TransportConn?
  parser : @rpc.FrameParser
  priv outbound : OutboundWriteQueue
}

///|
pub fn WsDevtoolsClient::connect(
  host~ : String = "127.0.0.1",
  port~ : Int32 = 9466,
  path~ : String = "/registry",
) -> Result[WsDevtoolsClient, String] {
  let stream = match @rpc.TcpStream::connect(host, port) {
    Err(e) => return Err(e)
    Ok(s) => s
  }
  let hs = match
    @rpc.WsClientHandshake::new(
      stream,
      "\{host}:\{port}",
      path,
      stream.peer(),
      ws_sha1,
    ) {
    Err(e) => return Err(e)
    Ok(h) => h
  }
  Ok({
    handshake: Some(hs),
    conn: None,
    parser: @rpc.FrameParser::default(),
    outbound: OutboundWriteQueue::new(),
  })
}

///|
pub fn WsDevtoolsClient::poll_connect(
  self : WsDevtoolsClient,
) -> Result[Bool, String] {
  if self.conn is Some(_) {
    return Ok(true)
  }
  match self.handshake {
    None => Err("ws client closed")
    Some(hs) =>
      match hs.poll() {
        Err(e) => {
          hs.cancel()
          self.handshake = None
          Err(e)
        }
        Ok(None) => Ok(false)
        Ok(Some(c)) => {
          self.conn = Some(c)
          self.handshake = None
          Ok(true)
        }
      }
  }
}

///|
pub fn WsDevtoolsClient::pending_outbound_bytes(
  self : WsDevtoolsClient,
) -> Int32 {
  self.outbound.pending_bytes()
}

///|
pub fn WsDevtoolsClient::flush(self : WsDevtoolsClient) -> Result[Unit, String] {
  match self.conn {
    None => Err("ws client not connected")
    Some(c) =>
      match self.outbound.drain(c) {
        Ok(_) => Ok(())
        Err(e) => {
          c.abort()
          Err(e)
        }
      }
  }
}

///|
pub fn WsDevtoolsClient::send_wire_frame(
  self : WsDevtoolsClient,
  frame : Bytes,
) -> Result[Unit, String] {
  match self.conn {
    None => Err("ws client not connected")
    Some(c) => {
      self.outbound.push(@rpc.ws_encode_binary_frame(c, frame))
      self.flush()
    }
  }
}

///|
pub fn WsDevtoolsClient::poll_wire_frames(
  self : WsDevtoolsClient,
) -> Result[Array[Bytes], String] {
  let c = match self.conn {
    None => return Err("ws client not connected")
    Some(v) => v
  }
  match self.outbound.drain(c) {
    Ok(_) => ()
    Err(e) => {
      c.abort()
      return Err(e)
    }
  }
  let out : Array[Bytes] = []
  let mut reads = 0
  while reads < 64 {
    reads = reads + 1
    match c.poll_chunk() {
      Empty => break
      Eof => {
        if out.length() > 0 {
          return Ok(out)
        }
        return Err("ws client connection closed")
      }
      Data(chunk) =>
        match self.parser.feed(chunk) {
          Err(e) => return Err("ws client frame parse: \{e}")
          Ok(frames) => {
            let mut k = 0
            while k < frames.length() {
              out.push(frames[k])
              k = k + 1
            }
          }
        }
    }
  }
  Ok(out)
}

///|
pub fn WsDevtoolsClient::close(self : WsDevtoolsClient) -> Unit {
  match self.handshake {
    Some(hs) => {
      hs.cancel()
      self.handshake = None
    }
    None => ()
  }
  match self.conn {
    Some(c) => {
      c.close()
      c.abort()
      self.conn = None
    }
    None => ()
  }
}
