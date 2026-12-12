///|
/// Cross-platform LAN + loopback UDP multicast discovery (`HLGO` beacon on
/// `239.255.87.87:8799`, wire-compatible with legacy Swift `DiscoveryModule` and
/// extended with optional v2 platform/WS-path metadata).

///|
pub const DISCOVERY_MAGIC : UInt32 = 0x4f474c48U

///|
pub const DISCOVERY_VERSION : Int32 = 1

///|
pub const DISCOVERY_PORT : Int32 = 8799

///|
pub const DISCOVERY_GROUP : String = "239.255.87.87"

///|
pub const DISCOVERY_FLAG_MACOS : Int32 = 1

///|
pub const DISCOVERY_FLAG_IOS : Int32 = 2

///|
pub const DISCOVERY_FLAG_WEB : Int32 = 4

///|
pub const DISCOVERY_FLAG_WINDOWS : Int32 = 8

///|
pub const DISCOVERY_FLAG_LINUX : Int32 = 16

///|
pub const DISCOVERY_FLAG_PUSH_V2 : Int32 = 32

///|
/// Discovered live DevTools server entry.
#derive(Eq, @debug.Debug)
pub(all) struct DiscoveredApp {
  name : String
  title : String
  host : String
  port : Int32
  platform : String
  ws_path : String
  supports_push : Bool
  last_seen_ms : Double
}

///|
fn platform_to_discovery_flags(
  platform : String,
  supports_push : Bool,
) -> Int32 {
  let norm = platform.trim().to_owned().to_lower()
  let mut flags = match norm {
    "macos" | "mac" => DISCOVERY_FLAG_MACOS
    "ios" | "ipados" => DISCOVERY_FLAG_IOS
    "web" => DISCOVERY_FLAG_WEB
    "windows" | "win32" => DISCOVERY_FLAG_WINDOWS
    "linux" => DISCOVERY_FLAG_LINUX
    _ => 0
  }
  if supports_push {
    flags = flags | DISCOVERY_FLAG_PUSH_V2
  }
  flags
}

///|
fn flags_to_platform(flags : Int32) -> String {
  if (flags & DISCOVERY_FLAG_MACOS) != 0 {
    "macos"
  } else if (flags & DISCOVERY_FLAG_IOS) != 0 {
    "ios"
  } else if (flags & DISCOVERY_FLAG_WEB) != 0 {
    "web"
  } else if (flags & DISCOVERY_FLAG_WINDOWS) != 0 {
    "windows"
  } else if (flags & DISCOVERY_FLAG_LINUX) != 0 {
    "linux"
  } else {
    "unknown"
  }
}

///|
fn push_capped_utf8(out : Array[Byte], text : String) -> Unit {
  let raw = @utf8.encode(text)
  let len = if raw.length() > 255 { 255 } else { raw.length() }
  out.push(len.to_byte())
  for i in 0..<len {
    out.push(raw[i])
  }
}

///|
/// Encode one `HLGO` v1+TLV discovery beacon frame.
pub fn encode_discovery_beacon(
  name~ : String,
  title~ : String,
  port~ : Int32,
  platform~ : String = "macos",
  ws_path~ : String = "/devtools?push=1",
  supports_push~ : Bool = true,
) -> Bytes {
  let out : Array[Byte] = []
  let magic = DISCOVERY_MAGIC
  out.push((magic & 0xffU).reinterpret_as_int().to_byte())
  out.push(((magic >> 8) & 0xffU).reinterpret_as_int().to_byte())
  out.push(((magic >> 16) & 0xffU).reinterpret_as_int().to_byte())
  out.push(((magic >> 24) & 0xffU).reinterpret_as_int().to_byte())
  out.push(DISCOVERY_VERSION.to_byte())
  let flags = platform_to_discovery_flags(platform, supports_push)
  out.push((flags & 0xff).to_byte())
  let clamped_port = if port < 0 {
    0
  } else if port > 65535 {
    65535
  } else {
    port
  }
  out.push((clamped_port & 0xff).to_byte())
  out.push(((clamped_port >> 8) & 0xff).to_byte())
  push_capped_utf8(out, name)
  push_capped_utf8(out, title)
  // Trailing v2 TLV extension ('V' = 0x56), ignored safely by v1 parsers.
  out.push(b'\x56')
  push_capped_utf8(out, platform)
  push_capped_utf8(out, ws_path)
  Bytes::from_array(out[:])
}

///|
/// Decode an `HLGO` discovery beacon received from `sender_ip` at `now_ms`.
pub fn decode_discovery_beacon(
  data : Bytes,
  sender_ip : String,
  now_ms : Double,
) -> DiscoveredApp? {
  let n = data.length()
  if n < 10 {
    return None
  }
  let magic = data[0].to_uint() |
    (data[1].to_uint() << 8) |
    (data[2].to_uint() << 16) |
    (data[3].to_uint() << 24)
  if magic != DISCOVERY_MAGIC || data[4].to_int() != DISCOVERY_VERSION {
    return None
  }
  let flags = data[5].to_int()
  let port = data[6].to_int() | (data[7].to_int() << 8)
  if port <= 0 {
    return None
  }
  let name_len = data[8].to_int()
  if n < 9 + name_len + 1 {
    return None
  }
  let name = @utf8.decode_lossy(data[9:9 + name_len])
  let title_len_idx = 9 + name_len
  let title_len = data[title_len_idx].to_int()
  let title_start = title_len_idx + 1
  if n < title_start + title_len {
    return None
  }
  let title = @utf8.decode_lossy(data[title_start:title_start + title_len])
  let mut platform = flags_to_platform(flags)
  let supports_push = (flags & DISCOVERY_FLAG_PUSH_V2) != 0
  let mut ws_path = if supports_push { "/devtools?push=1" } else { "/devtools" }
  let ext_idx = title_start + title_len
  if ext_idx + 3 <= n && data[ext_idx] == b'\x56' {
    let plat_len = data[ext_idx + 1].to_int()
    let plat_start = ext_idx + 2
    if plat_start + plat_len + 1 <= n {
      let ext_plat = @utf8.decode_lossy(data[plat_start:plat_start + plat_len])
      if ext_plat != "" {
        platform = ext_plat
      }
      let path_len = data[plat_start + plat_len].to_int()
      let path_start = plat_start + plat_len + 1
      if path_start + path_len <= n {
        let ext_path = @utf8.decode_lossy(
          data[path_start:path_start + path_len],
        )
        if ext_path != "" {
          ws_path = ext_path
        }
      }
    }
  }
  let host = if sender_ip == "" || sender_ip == "0.0.0.0" {
    "127.0.0.1"
  } else {
    sender_ip
  }
  Some({
    name,
    title,
    host,
    port,
    platform,
    ws_path,
    supports_push,
    last_seen_ms: now_ms,
  })
}

///|
/// Periodically broadcasts this DevTools server's presence over UDP multicast
/// + optional loopback unicast.
pub struct DiscoveryAnnouncer {
  socket : @rpc.UdpSocket
  beacon : Bytes
  group : String
  port : Int32
  also_loopback : Bool
  interval_ms : Double
  mut last_sent_ms : Double
  mut has_sent : Bool
}

///|
pub fn DiscoveryAnnouncer::start(
  name~ : String,
  title~ : String,
  service_port~ : Int32,
  platform~ : String = "macos",
  ws_path~ : String = "/devtools?push=1",
  supports_push~ : Bool = true,
  group~ : String = DISCOVERY_GROUP,
  discovery_port~ : Int32 = DISCOVERY_PORT,
  also_loopback~ : Bool = true,
  interval_ms~ : Double = 1000.0,
) -> Result[DiscoveryAnnouncer, String] {
  let socket = match @rpc.UdpSocket::open_tx() {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let beacon = encode_discovery_beacon(
    name~,
    title~,
    port=service_port,
    platform~,
    ws_path~,
    supports_push~,
  )
  Ok({
    socket,
    beacon,
    group,
    port: discovery_port,
    also_loopback,
    interval_ms,
    last_sent_ms: 0.0,
    has_sent: false,
  })
}

///|
pub fn DiscoveryAnnouncer::tick(
  self : DiscoveryAnnouncer,
  now_ms : Double,
  force~ : Bool = false,
) -> Bool {
  if !self.socket.is_open() {
    return false
  }
  if !force && self.has_sent && now_ms - self.last_sent_ms < self.interval_ms {
    return false
  }
  self.last_sent_ms = now_ms
  self.has_sent = true
  let mut sent_any = false
  if self.group != "" {
    if self.socket.send_to(self.group, self.port, self.beacon) is Ok(n) && n > 0 {
      sent_any = true
    }
  }
  if self.also_loopback {
    if self.socket.send_to("127.0.0.1", self.port, self.beacon) is Ok(n) &&
      n > 0 {
      sent_any = true
    }
  }
  sent_any
}

///|
pub fn DiscoveryAnnouncer::close(self : DiscoveryAnnouncer) -> Unit {
  self.socket.close()
}

///|
/// Non-blocking UDP multicast discovery listener collecting active DevTools servers.
pub struct DiscoveryBrowser {
  socket : @rpc.UdpSocket
  sessions : Map[String, DiscoveredApp]
  stale_ms : Double
}

///|
pub fn DiscoveryBrowser::start(
  group~ : String = DISCOVERY_GROUP,
  port~ : Int32 = DISCOVERY_PORT,
  stale_ms~ : Double = 4000.0,
) -> Result[DiscoveryBrowser, String] {
  let socket = match @rpc.UdpSocket::bind_multicast(group~, port~) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  Ok({ socket, sessions: Map([]), stale_ms, })
}

///|
pub fn DiscoveryBrowser::local_port(self : DiscoveryBrowser) -> Int32 {
  self.socket.local_port()
}

///|
pub fn DiscoveryBrowser::poll(self : DiscoveryBrowser, now_ms : Double) -> Bool {
  if !self.socket.is_open() {
    return false
  }
  let mut changed = false
  let mut reads = 0
  while reads < 64 {
    reads = reads + 1
    match self.socket.recv_from(max_bytes=512) {
      Ok(Some((pkt, sender_ip))) =>
        match decode_discovery_beacon(pkt, sender_ip, now_ms) {
          Some(app) => {
            let key = "\{app.name}:\{app.port}"
            let resolved_host = match self.sessions.get(key) {
              Some(prev) =>
                if prev.host == "127.0.0.1" && app.host != "127.0.0.1" {
                  "127.0.0.1"
                } else {
                  app.host
                }
              None => app.host
            }
            let merged : DiscoveredApp = { ..app, host: resolved_host, }
            match self.sessions.get(key) {
              Some(prev) =>
                if prev.title != merged.title ||
                  prev.host != merged.host ||
                  prev.platform != merged.platform ||
                  prev.ws_path != merged.ws_path ||
                  prev.supports_push != merged.supports_push {
                  changed = true
                }
              None => changed = true
            }
            self.sessions[key] = merged
          }
          None => ()
        }
      Ok(None) | Err(_) => break
    }
  }
  let expired : Array[String] = []
  for k, v in self.sessions {
    if now_ms - v.last_seen_ms > self.stale_ms {
      expired.push(k)
    }
  }
  for k in expired {
    self.sessions.remove(k)
    changed = true
  }
  changed
}

///|
pub fn DiscoveryBrowser::apps(self : DiscoveryBrowser) -> Array[DiscoveredApp] {
  let list : Array[DiscoveredApp] = []
  for _, v in self.sessions {
    list.push(v)
  }
  list.sort_by(fn(a, b) {
    if a.title != b.title {
      a.title.compare(b.title)
    } else if a.name != b.name {
      a.name.compare(b.name)
    } else {
      a.port.compare(b.port)
    }
  })
  list
}

///|
pub fn DiscoveryBrowser::close(self : DiscoveryBrowser) -> Unit {
  self.socket.close()
}
