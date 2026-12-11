///|
/// RFC 6455 WebSocket transport (client dial + server accept) → `TransportConn`.
/// Binary messages carry SchemaBinary RPC frames
/// (one write = one WS message). Ping→Pong; Close ends the stream.
/// Product `wss://` TLS is L1 (owned TLS backend in posix/tcp); this
/// file stays framing-only. Hub links remain loopback (`ws://`).
///
/// Probe flags: `wsAcceptKeyOk`, `wsFramingOk`, `wsLoopbackHandshakeOk`,
/// `wsRegistryPathOk`, `wsHubListen9466Ok`, `wsHubRegistryPath9466Ok`
/// — see `rpc_ws_smoke`.

///|
let ws_guid : String = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

///|
/// Upper bound for one incoming message (Effect default max frame + 16).
pub let ws_max_message : Int32 = 16 * 1024 * 1024 + 16

///|
/// A WebSocket upgrade request accepted by `ws_accept` (Rust `Upgrade`).
pub(all) struct WsUpgrade {
  path : String
  /// Lowercased header names as `"name:value"` rows (smoke / hub routing).
  headers : Array[String]
}

///|
fn ws_base64(input : Bytes) -> String {
  let table = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
  let out = StringBuilder()
  let n = input.length()
  let mut i = 0
  while i < n {
    let remain = n - i
    let b0 = input[i].to_uint()
    let b1 = if remain > 1 { input[i + 1].to_uint() } else { 0U }
    let b2 = if remain > 2 { input[i + 2].to_uint() } else { 0U }
    let packed = (b0 << 16).lor(b1 << 8).lor(b2)
    let s0 = (packed >> 18).land(63U).reinterpret_as_int()
    let s1 = (packed >> 12).land(63U).reinterpret_as_int()
    let s2 = (packed >> 6).land(63U).reinterpret_as_int()
    let s3 = packed.land(63U).reinterpret_as_int()
    out.write_view(table[s0:s0 + 1])
    out.write_view(table[s1:s1 + 1])
    if remain > 1 {
      out.write_view(table[s2:s2 + 1])
    } else {
      out.write_char('=')
    }
    if remain > 2 {
      out.write_view(table[s3:s3 + 1])
    } else {
      out.write_char('=')
    }
    i = i + 3
  }
  out.to_string()
}

///|
/// `Sec-WebSocket-Accept` = base64(SHA-1(key + GUID)).
pub fn ws_accept_key(
  key : String,
  sha1 : (Bytes) -> Result[Bytes, String],
) -> Result[String, String] {
  let data = @utf8.encode(key + ws_guid)
  match sha1(data) {
    Err(e) => Err(e)
    Ok(digest) => {
      if digest.length() != 20 {
        return Err("ws accept sha1 len \{digest.length()}")
      }
      Ok(ws_base64(digest))
    }
  }
}

///|
pub fn ws_parse_port(s : String) -> Int32? {
  let mut val = 0
  let mut any = false
  for c in s {
    if !c.is_digit(10U) {
      return None
    }
    any = true
    val = val * 10 + (c.to_int() - '0'.to_int())
  }
  if any {
    Some(val)
  } else {
    None
  }
}

///|
fn ws_random_bytes(n : Int32) -> Bytes {
  let arr : Array[Byte] = Array::make(n, b'\x00')
  let mut seed = 0x9E3779B9U
  let mut i = 0
  while i < n {
    seed = seed * 1103515245U + 12345U
    arr[i] = seed.land(0xffU).to_byte()
    i = i + 1
  }
  let mix = n.reinterpret_as_uint().lxor(seed)
  if n > 0 {
    let x = arr[0]
      .to_int()
      .lxor(mix.land(0xffU).reinterpret_as_int())
      .land(0xff)
    arr[0] = x.to_byte()
  }
  Bytes::from_array(arr[:])
}

///|
fn ws_split_lines(head : String) -> Array[String] {
  let out : Array[String] = []
  for part in head.split("\r\n") {
    out.push(part.to_owned())
  }
  out
}

///|
fn ws_split_spaces(line : String) -> Array[String] {
  let out : Array[String] = []
  for part in line.split(" ") {
    out.push(part.to_owned())
  }
  out
}

///|
fn ws_header_value(head : String, name : String) -> String? {
  let want = name.to_lower()
  for line in head.split("\r\n") {
    let colon = match line.find(":") {
      None => continue
      Some(c) => c
    }
    let key = line[:colon].trim().to_lower()
    if key == want {
      return Some(line[colon + 1:].trim().to_owned())
    }
  }
  None
}

///|
/// Read HTTP headers over L1 (`ByteTransport`) — no bare `net_read`.
struct WsHttpHead {
  acc : StringBuilder
  mut size : Int32
}

///|
fn WsHttpHead::new() -> WsHttpHead {
  { acc: StringBuilder(), size: 0, }
}

///|
/// One canonical incremental Upgrade header reader; Empty retains the prefix.
fn WsHttpHead::poll(
  self : WsHttpHead,
  bt : &ByteTransport,
) -> Result[String?, String] {
  for _ in 0..<4096 {
    if self.size >= 16 * 1024 {
      return Err("ws http head too large")
    }
    match bt.poll(1) {
      Empty => return Ok(None)
      Eof => return Err("ws http head truncated")
      Data(b) => {
        if b.length() != 1 {
          return Err("ws invalid header read")
        }
        self.acc.write_char(b[0].to_int().unsafe_to_char())
        self.size = self.size + 1
        let text = self.acc.to_string()
        if text.has_suffix("\r\n\r\n") {
          return Ok(Some(text))
        }
      }
    }
  }
  Ok(None)
}

///|
/// Server admission remains synchronous and explicit; client setup never uses it.
fn ws_read_http_head(bt : &ByteTransport) -> Result[String, String] {
  let head = WsHttpHead::new()
  while true {
    let before = head.size
    match head.poll(bt) {
      Err(e) => return Err(e)
      Ok(Some(text)) => return Ok(text)
      Ok(None) =>
        if head.size == before {
          return Err("ws server headers not ready")
        }
    }
  }
  Err("ws server headers not ready")
}

///|
fn ws_write_all(bt : &ByteTransport, bytes : Bytes) -> Result[Unit, String] {
  match bt.write(bytes) {
    Err(e) => Err("ws write: \{e}")
    Ok(_) => Ok(())
  }
}

///|
fn ws_mask_payload(payload : Bytes, key : Bytes) -> Bytes {
  let n = payload.length()
  let arr : Array[Byte] = Array::make(n, b'\x00')
  let mut i = 0
  while i < n {
    let kb = key[i.land(3)].to_int()
    arr[i] = payload[i].to_int().lxor(kb).land(0xff).to_byte()
    i = i + 1
  }
  Bytes::from_array(arr[:])
}

///|
/// Encode one WS data/control frame (FIN set). Opcode 0x2 = binary (RPC).
pub fn ws_encode_frame(opcode : Int32, payload : Bytes, mask : Bool) -> Bytes {
  let arr : Array[Byte] = []
  let head0 = opcode.land(0x0f).lor(0x80)
  arr.push(head0.to_byte())
  let mask_bit = if mask { 0x80 } else { 0 }
  let len = payload.length()
  if len < 126 {
    arr.push(mask_bit.lor(len).to_byte())
  } else if len <= 0xffff {
    arr.push(mask_bit.lor(126).to_byte())
    arr.push((len >> 8).land(0xff).to_byte())
    arr.push(len.land(0xff).to_byte())
  } else {
    arr.push(mask_bit.lor(127).to_byte())
    let len64 = len.to_int64()
    let mut s = 7
    while s >= 0 {
      let shift = s * 8
      arr.push((len64 >> shift).land(0xffL).to_int().to_byte())
      s = s - 1
    }
  }
  let mut body = payload
  if mask {
    let key = ws_random_bytes(4)
    let mut k = 0
    while k < 4 {
      arr.push(key[k])
      k = k + 1
    }
    body = ws_mask_payload(payload, key)
  }
  transport_bytes_concat(Bytes::from_array(arr[:]), body)
}

///|
/// Parse one complete WS frame from `buf`. Returns `(opcode, payload, consumed)`.
pub fn ws_try_parse_frame(
  buf : Bytes,
) -> Result[(Int32, Bytes, Int32)?, String] {
  if buf.length() < 2 {
    return Ok(None)
  }
  let b0 = buf[0].to_int()
  let b1 = buf[1].to_int()
  let opcode = b0.land(0x0f)
  let masked = b1.land(0x80) != 0
  let mut len = b1.land(0x7f)
  let mut pos = 2
  if len == 126 {
    if buf.length() < 4 {
      return Ok(None)
    }
    len = (buf[2].to_int() << 8).lor(buf[3].to_int())
    pos = 4
  } else if len == 127 {
    if buf.length() < 10 {
      return Ok(None)
    }
    let mut hi_ok = true
    let mut h = 0
    while h < 4 {
      if buf[2 + h].to_int() != 0 {
        hi_ok = false
      }
      h = h + 1
    }
    if !hi_ok {
      return Err("websocket message too large")
    }
    len = (buf[6].to_int() << 24)
      .lor(buf[7].to_int() << 16)
      .lor(buf[8].to_int() << 8)
      .lor(buf[9].to_int())
    pos = 10
  }
  if len > ws_max_message {
    return Err("websocket message too large")
  }
  let key_len = if masked { 4 } else { 0 }
  let total = pos + key_len + len
  if buf.length() < total {
    return Ok(None)
  }
  let key = if masked {
    transport_bytes_slice(buf, pos, pos + 4)
  } else {
    Bytes::make(0, b'\x00')
  }
  pos = pos + key_len
  let mut payload = transport_bytes_slice(buf, pos, pos + len)
  if masked {
    payload = ws_mask_payload(payload, key)
  }
  Ok(Some((opcode, payload, total)))
}

///|
/// WS over an already-owned L1 backend ref (ios/linux custom dials / tests).
pub fn transport_ws_with(
  backend : &ByteTransport,
  peer : String,
  client~ : Bool = true,
) -> TransportConn {
  {
    peer,
    reader_open: true,
    writer_open: true,
    kind: Ws,
    read_ep: MemoryEndpoint::new(),
    write_ep: MemoryEndpoint::new(),
    bytes: Some(backend),
    ws_mask: client,
    ws_fragments: Bytes::make(0, b'\x00'),
    ws_buf: Bytes::make(0, b'\x00'),
    ws_closed: false,
  }
}

///|
/// Owned nonblocking client Upgrade. Pending writes keep the same remaining
/// Bytes on WAIT. Success transfers the sole transport; cancel is idempotent.
pub struct WsClientHandshake {
  bt : &ByteTransport
  expected_accept : String
  peer : String
  head : WsHttpHead
  mut request : Bytes
  mut settled : Bool
}

///|
pub fn WsClientHandshake::new(
  bt : &ByteTransport,
  authority : String,
  path : String,
  peer : String,
  sha1 : (Bytes) -> Result[Bytes, String],
) -> Result[WsClientHandshake, String] {
  match bt.begin_polling() {
    Err(e) => {
      bt.close()
      return Err(e)
    }
    Ok(_) => ()
  }
  let key = ws_base64(ws_random_bytes(16))
  let expected_accept = match ws_accept_key(key, sha1) {
    Err(e) => {
      bt.close()
      return Err(e)
    }
    Ok(v) => v
  }
  let req = "GET \{path} HTTP/1.1\r\nHost: \{authority}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: \{key}\r\nSec-WebSocket-Version: 13\r\n\r\n"
  Ok({
    bt,
    expected_accept,
    peer,
    head: WsHttpHead::new(),
    request: @utf8.encode(req),
    settled: false,
  })
}

///|
pub fn WsClientHandshake::cancel(self : WsClientHandshake) -> Unit {
  if !self.settled {
    self.settled = true
    self.bt.close()
  }
}

///|
pub fn WsClientHandshake::poll(
  self : WsClientHandshake,
) -> Result[TransportConn?, String] {
  if self.settled {
    return Err("ws handshake already settled")
  }
  if self.request.length() > 0 {
    match self.bt.write_step(self.request) {
      Err(e) => {
        self.cancel()
        return Err(e)
      }
      Ok(None) => return Ok(None)
      Ok(Some(n)) => {
        if n <= 0 || n > self.request.length() {
          self.cancel()
          return Err("ws invalid setup write progress")
        }
        self.request = transport_bytes_slice(
          self.request,
          n,
          self.request.length(),
        )
        return Ok(None)
      }
    }
  }
  let head = match self.head.poll(self.bt) {
    Err(e) => {
      self.cancel()
      return Err(e)
    }
    Ok(None) => return Ok(None)
    Ok(Some(v)) => v
  }
  let lines = ws_split_lines(head)
  let status_parts = ws_split_spaces(
    if lines.length() > 0 {
      lines[0]
    } else {
      ""
    },
  )
  let status_ok = status_parts.length() >= 2 && status_parts[1] == "101"
  let expect = self.expected_accept
  let accept_ok = match ws_header_value(head, "sec-websocket-accept") {
    Some(v) => v == expect
    None => false
  }
  if !(status_ok && accept_ok) {
    self.cancel()
    return Err("websocket handshake refused")
  }
  self.settled = true
  Ok(Some(transport_ws_with(self.bt, self.peer, client=true)))
}

///|
/// Complete the server handshake on an owned L1 stream.
pub fn ws_accept_stream(
  stream : &ByteTransport,
  sha1 : (Bytes) -> Result[Bytes, String],
) -> Result[(TransportConn, WsUpgrade), String] {
  let head = match ws_read_http_head(stream) {
    Err(e) => {
      stream.close()
      return Err(e)
    }
    Ok(h) => h
  }
  let lines = ws_split_lines(head)
  let request_line = if lines.length() > 0 { lines[0] } else { "" }
  let parts = ws_split_spaces(request_line)
  let http_method = if parts.length() > 0 { parts[0] } else { "" }
  let path = if parts.length() > 1 { parts[1] } else { "/" }
  let key = ws_header_value(head, "sec-websocket-key")
  let upgrade_ok = match ws_header_value(head, "upgrade") {
    Some(v) => v.to_lower() == "websocket"
    None => false
  }
  if http_method != "GET" || !upgrade_ok {
    let _ = ws_write_all(
      stream,
      @utf8.encode(
        "HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
      ),
    )
    stream.close()
    return Err("not a websocket upgrade")
  }
  let k = match key {
    None => {
      let _ = ws_write_all(
        stream,
        @utf8.encode(
          "HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
        ),
      )
      stream.close()
      return Err("not a websocket upgrade")
    }
    Some(v) => v
  }
  let accept = match ws_accept_key(k, sha1) {
    Err(e) => {
      stream.close()
      return Err(e)
    }
    Ok(a) => a
  }
  let resp = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \{accept}\r\n\r\n"
  match ws_write_all(stream, @utf8.encode(resp)) {
    Err(e) => {
      stream.close()
      return Err(e)
    }
    Ok(_) => ()
  }
  let headers : Array[String] = []
  let mut i = 1
  while i < lines.length() {
    let line = lines[i]
    if line.length() == 0 {
      break
    }
    let colon = match line.find(":") {
      None => {
        i = i + 1
        continue
      }
      Some(c) => c
    }
    let name = line[:colon].trim().to_lower().to_owned()
    let v = line[colon + 1:].trim().to_owned()
    headers.push(name + ":" + v)
    i = i + 1
  }
  Ok((transport_ws_with(stream, "ws", client=false), { path, headers, }))
}

///|
/// Non-blocking incremental server Upgrade handshake over an owned `ByteTransport`.
/// Safe to poll interleaved on a single thread with `WsClientHandshake::poll`.
pub struct WsServerHandshake {
  bt : &ByteTransport
  peer : String
  sha1 : (Bytes) -> Result[Bytes, String]
  head : WsHttpHead
  mut settled : Bool
}

///|
pub fn WsServerHandshake::new(
  bt : &ByteTransport,
  peer : String,
  sha1 : (Bytes) -> Result[Bytes, String],
) -> Result[WsServerHandshake, String] {
  match bt.begin_polling() {
    Err(e) => {
      bt.close()
      return Err(e)
    }
    Ok(_) => ()
  }
  Ok({ bt, peer, sha1, head: WsHttpHead::new(), settled: false, })
}

///|
pub fn WsServerHandshake::cancel(self : WsServerHandshake) -> Unit {
  if !self.settled {
    self.settled = true
    self.bt.close()
  }
}

///|
pub fn WsServerHandshake::poll(
  self : WsServerHandshake,
) -> Result[(TransportConn, WsUpgrade)?, String] {
  if self.settled {
    return Err("ws server handshake already settled")
  }
  let head = match self.head.poll(self.bt) {
    Err(e) => {
      self.cancel()
      return Err(e)
    }
    Ok(None) => return Ok(None)
    Ok(Some(v)) => v
  }
  let lines = ws_split_lines(head)
  let request_line = if lines.length() > 0 { lines[0] } else { "" }
  let parts = ws_split_spaces(request_line)
  let http_method = if parts.length() > 0 { parts[0] } else { "" }
  let path = if parts.length() > 1 { parts[1] } else { "/" }
  let key = ws_header_value(head, "sec-websocket-key")
  let upgrade_ok = match ws_header_value(head, "upgrade") {
    Some(v) => v.to_lower() == "websocket"
    None => false
  }
  if http_method != "GET" || !upgrade_ok {
    let _ = ws_write_all(
      self.bt,
      @utf8.encode(
        "HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
      ),
    )
    self.cancel()
    return Err("not a websocket upgrade")
  }
  let k = match key {
    None => {
      let _ = ws_write_all(
        self.bt,
        @utf8.encode(
          "HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
        ),
      )
      self.cancel()
      return Err("not a websocket upgrade")
    }
    Some(v) => v
  }
  let accept = match ws_accept_key(k, self.sha1) {
    Err(e) => {
      self.cancel()
      return Err(e)
    }
    Ok(a) => a
  }
  let resp = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \{accept}\r\n\r\n"
  match ws_write_all(self.bt, @utf8.encode(resp)) {
    Err(e) => {
      self.cancel()
      return Err(e)
    }
    Ok(_) => ()
  }
  let headers : Array[String] = []
  let mut i = 1
  while i < lines.length() {
    let line = lines[i]
    if line.length() == 0 {
      break
    }
    let colon = match line.find(":") {
      None => {
        i = i + 1
        continue
      }
      Some(c) => c
    }
    let name = line[:colon].trim().to_lower().to_owned()
    let v = line[colon + 1:].trim().to_owned()
    headers.push(name + ":" + v)
    i = i + 1
  }
  self.settled = true
  Ok(
    Some(
      (transport_ws_with(self.bt, self.peer, client=false), { path, headers, }),
    ),
  )
}

///|
/// Raw WS byte write via injected `bytes` or owned `os_tcp`.
pub fn ws_conn_byte_write(
  conn : TransportConn,
  data : Bytes,
) -> Result[Unit, String] {
  match conn.bytes {
    Some(t) => t.write(data)
    None => Err("no byte backend")
  }
}

///|
/// Non-blocking WS byte write step: returns `Ok(Some(n))` for bytes written,
/// `Ok(None)` on `EAGAIN`/`WouldBlock`, or `Err(e)` on fatal socket failure.
pub fn ws_conn_byte_write_step(
  conn : TransportConn,
  data : Bytes,
) -> Result[Int32?, String] {
  match conn.bytes {
    Some(t) => t.write_step(data)
    None => Err("no byte backend")
  }
}

///|
/// Encode one binary WS frame using this connection's masking mode (`client` vs `server`).
pub fn ws_encode_binary_frame(conn : TransportConn, payload : Bytes) -> Bytes {
  ws_encode_frame(0x2, payload, conn.ws_mask)
}

///|
/// A control frame is full-frame-or-terminal just like application data.
/// A failed/partial write cannot be retried as a different frame or ignored.
pub fn ws_conn_control_write(
  conn : TransportConn,
  opcode : Int32,
  payload : Bytes,
) -> Result[Unit, String] {
  match
    ws_conn_byte_write(conn, ws_encode_frame(opcode, payload, conn.ws_mask)) {
    Ok(_) => Ok(())
    Err(e) => {
      conn.abort()
      Err(e)
    }
  }
}

///|
pub fn ws_conn_byte_poll(
  conn : TransportConn,
  max_bytes : Int32,
) -> TransportPoll {
  match conn.bytes {
    Some(t) => t.poll(max_bytes)
    None => Eof
  }
}

///|
pub fn ws_conn_byte_shutdown_write(conn : TransportConn) -> Unit {
  match conn.bytes {
    Some(t) => t.shutdown_write()
    None => ()
  }
}

///|
fn ws_transport_write(
  conn : TransportConn,
  bytes : Bytes,
) -> Result[Unit, String] {
  if conn.ws_closed || !conn.writer_open {
    return Err("websocket closed")
  }
  if !conn.is_open() {
    return Err("ws fd closed")
  }
  let frame = ws_encode_frame(0x2, bytes, conn.ws_mask)
  match ws_conn_byte_write(conn, frame) {
    Ok(_) => Ok(())
    Err(e) => {
      conn.abort()
      Err(e)
    }
  }
}

///|
fn ws_transport_poll(conn : TransportConn) -> TransportPoll {
  if !conn.reader_open || !conn.is_open() || conn.ws_closed {
    return Eof
  }
  let mut steps = 0
  while steps < 64 {
    steps = steps + 1
    match ws_try_parse_frame(conn.ws_buf) {
      Err(_) => {
        conn.ws_closed = true
        return Eof
      }
      Ok(None) =>
        match ws_conn_byte_poll(conn, 65536) {
          Empty => return Empty
          Eof => {
            conn.ws_closed = true
            return Eof
          }
          Data(chunk) => {
            if chunk.length() == 0 {
              conn.ws_closed = true
              return Eof
            }
            conn.ws_buf = transport_bytes_concat(conn.ws_buf, chunk)
          }
        }
      Ok(Some((opcode, payload, consumed))) => {
        conn.ws_buf = transport_bytes_slice(
          conn.ws_buf,
          consumed,
          conn.ws_buf.length(),
        )
        if opcode == 0x8 {
          let reply_payload = if payload.length() >= 2 {
            transport_bytes_slice(payload, 0, 2)
          } else {
            Bytes::make(0, b'\x00')
          }
          match ws_conn_control_write(conn, 0x8, reply_payload) {
            Err(_) => return Eof
            Ok(_) => ()
          }
          conn.ws_closed = true
          return Eof
        } else if opcode == 0x9 {
          match ws_conn_control_write(conn, 0xA, payload) {
            Err(_) => return Eof
            Ok(_) => ()
          }
        } else if opcode == 0xA {
          ()
        } else if opcode == 0x0 || opcode == 0x1 || opcode == 0x2 {
          conn.ws_fragments = transport_bytes_concat(conn.ws_fragments, payload)
          let msg = conn.ws_fragments
          conn.ws_fragments = Bytes::make(0, b'\x00')
          if msg.length() > ws_max_message {
            conn.ws_closed = true
            return Eof
          }
          return Data(msg)
        } else {
          conn.ws_closed = true
          return Eof
        }
      }
    }
  }
  Empty
}

///|
fn ws_transport_close(conn : TransportConn) -> Unit {
  if !conn.ws_closed && conn.is_open() && conn.writer_open {
    let code = Bytes::from_array([b'\x03', b'\xe8'])
    match ws_conn_control_write(conn, 0x8, code) {
      Err(_) => return
      Ok(_) => ()
    }
    ws_conn_byte_shutdown_write(conn)
  }
  conn.writer_open = false
  conn.ws_closed = true
}

///|
pub fn ws_framing_smoke() -> Result[Unit, String] {
  let payload = @utf8.encode("schema-binary-frame")
  let masked = ws_encode_frame(0x2, payload, true)
  let unmasked = ws_encode_frame(0x2, payload, false)
  match ws_try_parse_frame(masked) {
    Err(e) => return Err("parse masked: \{e}")
    Ok(None) => return Err("parse masked incomplete")
    Ok(Some((op, body, consumed))) => {
      if op != 0x2 {
        return Err("masked opcode \{op}")
      }
      if consumed != masked.length() {
        return Err("masked consumed \{consumed}")
      }
      if body.length() != payload.length() {
        return Err("masked body len")
      }
      let mut i = 0
      while i < body.length() {
        if body[i] != payload[i] {
          return Err("masked body mismatch")
        }
        i = i + 1
      }
    }
  }
  match ws_try_parse_frame(unmasked) {
    Err(e) => return Err("parse plain: \{e}")
    Ok(None) => return Err("parse plain incomplete")
    Ok(Some((op, body, _))) =>
      if op != 0x2 || body.length() != payload.length() {
        return Err("plain frame bad")
      }
  }
  Ok(())
}
