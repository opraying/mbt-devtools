///|
/// Stream framing parser.
/// Feeds arbitrary chunks; returns every complete frame (length prefix
/// included). Errors are fatal (`spent`).
pub(all) struct FrameParser {
  mut buf : Array[Byte]
  mut start : Int32
  max_frame_size : Int32?
  mut spent : Bool
}

///|
pub fn FrameParser::new(max_frame_size : Int32?) -> FrameParser {
  { buf: [], start: 0, max_frame_size, spent: false, }
}

///|
pub fn FrameParser::default() -> FrameParser {
  FrameParser::new(Some(schema_binary_default_max_frame))
}

///|
fn FrameParser::fail(
  self : FrameParser,
  expected : String,
) -> Result[Array[Bytes], String] {
  self.spent = true
  self.buf = []
  self.start = 0
  Err("Expected \{expected}")
}

///|
fn FrameParser::avail(self : FrameParser) -> Bytes {
  transport_bytes_slice(
    Bytes::from_array(self.buf[:]),
    self.start,
    self.buf.length(),
  )
}

///|
/// Feed a chunk; returns every complete frame (length prefix included).
pub fn FrameParser::feed(
  self : FrameParser,
  chunk : Bytes,
) -> Result[Array[Bytes], String] {
  if self.spent {
    return Err("parser is spent")
  }
  let mut i = 0
  while i < chunk.length() {
    self.buf.push(chunk[i])
    i = i + 1
  }
  let out : Array[Bytes] = []
  while true {
    let avail_len = self.buf.length() - self.start
    if avail_len <= 0 {
      break
    }
    let avail = self.avail()
    let mut len = 0
    let mut header : Int32? = None
    let mut hi = 0
    while hi < 10 && hi < avail.length() {
      let b = avail[hi].to_int()
      len = len.lor(b.land(0x7f) << (7 * hi))
      if b.land(0x80) == 0 {
        header = Some(hi + 1)
        break
      }
      hi = hi + 1
    }
    match header {
      None => {
        if avail.length() >= 10 {
          return self.fail("uvarint")
        }
        break
      }
      Some(header_n) => {
        if len == 0 {
          return self.fail("nonzero frame length")
        }
        match self.max_frame_size {
          None => ()
          Some(max) =>
            if len > max {
              return self.fail("frame length at most \{max}")
            }
        }
        let total = header_n + len
        if avail.length() < total {
          break
        }
        out.push(transport_bytes_slice(avail, 0, total))
        self.start = self.start + total
      }
    }
  }
  if self.start == self.buf.length() {
    self.buf = []
    self.start = 0
  } else if self.start > 65536 {
    let kept : Array[Byte] = []
    let mut j = self.start
    while j < self.buf.length() {
      kept.push(self.buf[j])
      j = j + 1
    }
    self.buf = kept
    self.start = 0
  }
  Ok(out)
}

///|
/// One end of a Memory in-process byte pipe (sync queue; no pthread).
struct MemoryEndpoint {
  mut open : Bool
  mut inbox : Array[Bytes]
}

///|
fn MemoryEndpoint::new() -> MemoryEndpoint {
  { open: true, inbox: [], }
}

///|
fn MemoryEndpoint::push(self : MemoryEndpoint, chunk : Bytes) -> Bool {
  if !self.open {
    return false
  }
  self.inbox.push(chunk)
  true
}

///|
fn MemoryEndpoint::take(self : MemoryEndpoint) -> Bytes? {
  if self.inbox.length() == 0 {
    return None
  }
  let first = self.inbox[0]
  let kept : Array[Bytes] = []
  let mut i = 1
  while i < self.inbox.length() {
    kept.push(self.inbox[i])
    i = i + 1
  }
  self.inbox = kept
  Some(first)
}

///|
/// Memory `ByteRead`/`ByteWrite` pair (mirrors ChannelRead/ChannelWrite without
/// blocking threads — empty inbox while open yields Empty; closed+empty = EOF).
#derive(Debug)
pub(all) enum TransportPoll {
  Data(Bytes)
  Empty
  Eof
}

///|
/// Memory pipe vs OS socket / WebSocket behind the same `TransportConn` methods.
#derive(Debug, Eq)
pub enum TransportKind {
  Memory
  ByteStream
  /// RFC 6455 over an OS TCP fd (`ws.mbt`); `write_frames`/`poll_chunk` are
  /// WS binary messages (RPC frames ride inside).
  Ws
}

///|
pub(all) struct TransportConn {
  peer : String
  mut reader_open : Bool
  mut writer_open : Bool
  kind : TransportKind
  /// Shared inbox this conn reads from (peer's writes land here). Memory only.
  read_ep : MemoryEndpoint
  /// Shared inbox peer reads from (this conn's writes land here). Memory only.
  write_ep : MemoryEndpoint
  /// Exactly one owned byte backend. Memory endpoints have no native backend.
  bytes : &ByteTransport?
  /// WS: client masks outgoing frames.
  mut ws_mask : Bool
  /// WS: fragmented message accumulator.
  mut ws_fragments : Bytes
  /// WS: leftover TCP bytes awaiting a complete frame.
  mut ws_buf : Bytes
  /// WS: close completed.
  mut ws_closed : Bool
}

///|
pub fn TransportConn::peer(self : TransportConn) -> String {
  self.peer
}

///|
pub fn TransportConn::kind(self : TransportConn) -> TransportKind {
  self.kind
}

///|
pub fn TransportConn::is_open(self : TransportConn) -> Bool {
  match self.bytes {
    Some(t) => t.is_open()
    None =>
      match self.kind {
        Memory => self.reader_open
        _ => false
      }
  }
}

///|
fn TransportConn::byte_write(
  self : TransportConn,
  data : Bytes,
) -> Result[Unit, String] {
  match self.bytes {
    Some(t) => t.write(data)
    None => Err("no byte backend")
  }
}

///|
fn TransportConn::byte_poll(
  self : TransportConn,
  max_bytes : Int32,
) -> TransportPoll {
  match self.bytes {
    Some(t) => t.poll(max_bytes)
    None => Eof
  }
}

///|
fn TransportConn::byte_shutdown_write(self : TransportConn) -> Unit {
  match self.bytes {
    Some(t) => t.shutdown_write()
    None => ()
  }
}

///|
fn TransportConn::byte_close(self : TransportConn) -> Unit {
  match self.bytes {
    Some(t) => t.close()
    None => ()
  }
}

///|
pub fn TransportConn::write_frames(
  self : TransportConn,
  bytes : Bytes,
) -> Result[Unit, String] {
  if !self.writer_open {
    return Err("closed")
  }
  match self.kind {
    Memory =>
      if self.write_ep.push(bytes) {
        Ok(())
      } else {
        Err("in-process peer closed")
      }
    ByteStream => self.byte_write(bytes)
    Ws => ws_transport_write(self, bytes)
  }
}

///|
pub fn TransportConn::close(self : TransportConn) -> Unit {
  match self.kind {
    Memory => {
      self.writer_open = false
      self.write_ep.open = false
    }
    ByteStream => {
      self.writer_open = false
      self.byte_shutdown_write()
    }
    Ws => ws_transport_close(self)
  }
}

///|
pub fn TransportConn::abort(self : TransportConn) -> Unit {
  // Abort is terminal disposal, not a graceful protocol write. A failed frame
  // may already have a prefix on the wire or an OpenSSL retry buffer pending.
  self.writer_open = false
  self.reader_open = false
  self.ws_closed = true
  match self.kind {
    Memory => {
      self.write_ep.open = false
      self.read_ep.open = false
    }
    ByteStream | Ws => self.byte_close()
  }
}

///|
/// Memory: non-blocking inbox poll. OS TCP: `ByteTransport::poll` (0-length /
/// error after peer close → Eof; data ready after write_frames in smoke).
pub fn TransportConn::poll_chunk(self : TransportConn) -> TransportPoll {
  match self.kind {
    Memory =>
      match self.read_ep.take() {
        Some(b) => Data(b)
        None => if self.reader_open && self.read_ep.open { Empty } else { Eof }
      }
    ByteStream => {
      if !self.reader_open {
        return Eof
      }
      self.byte_poll(65536)
    }
    Ws => ws_transport_poll(self)
  }
}

///|
/// Shared Memory duplex (two connected endpoints). Bytes are real SchemaBinary
/// frames; `peer_a` / `peer_b` label each end (in-process / tcp / stdio).
fn transport_duplex(
  peer_a : String,
  peer_b : String,
) -> (TransportConn, TransportConn) {
  let a_inbox = MemoryEndpoint::new()
  let b_inbox = MemoryEndpoint::new()
  let a : TransportConn = {
    peer: peer_a,
    reader_open: true,
    writer_open: true,
    kind: Memory,
    read_ep: b_inbox,
    write_ep: a_inbox,
    bytes: None,
    ws_mask: false,
    ws_fragments: Bytes::make(0, b'\x00'),
    ws_buf: Bytes::make(0, b'\x00'),
    ws_closed: false,
  }
  let b : TransportConn = {
    peer: peer_b,
    reader_open: true,
    writer_open: true,
    kind: Memory,
    read_ep: a_inbox,
    write_ep: b_inbox,
    bytes: None,
    ws_mask: false,
    ws_fragments: Bytes::make(0, b'\x00'),
    ws_buf: Bytes::make(0, b'\x00'),
    ws_closed: false,
  }
  (a, b)
}

///|
/// Two connected in-process endpoints (headless hosts / tests). Bytes are
/// still real SchemaBinary frames, so the path exercises the wire format.
pub fn transport_in_process() -> (TransportConn, TransportConn) {
  transport_duplex("in-process", "in-process")
}

///|
/// Memory stand-in for Rust `tcp(stream)` — duplex pair with TCP peer labels.
/// No OS socket; same SchemaBinary frame wire as a real TcpStream Connection.
pub fn transport_tcp_memory(peer : String) -> (TransportConn, TransportConn) {
  transport_duplex(peer, peer)
}

///|
/// Memory stand-in for Rust `stdio()` — process end peer `"stdio"`, host feeder
/// peer `"stdio-host"` (injects stdin / drains stdout without touching OS fd).
pub fn transport_stdio_memory() -> (TransportConn, TransportConn) {
  transport_duplex("stdio", "stdio-host")
}

///|
/// Inject a host/test `ByteTransport` as an OS TCP `TransportConn`.
/// `backend` must outlive the connection (same rule as CapProviders).
pub fn transport_stream(
  backend : &ByteTransport,
  peer : String,
) -> TransportConn {
  {
    peer,
    reader_open: true,
    writer_open: true,
    kind: ByteStream,
    read_ep: MemoryEndpoint::new(),
    write_ep: MemoryEndpoint::new(),
    bytes: Some(backend),
    ws_mask: false,
    ws_fragments: Bytes::make(0, b'\x00'),
    ws_buf: Bytes::make(0, b'\x00'),
    ws_closed: false,
  }
}
