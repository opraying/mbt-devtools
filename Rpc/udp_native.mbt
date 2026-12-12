///|
/// Native non-blocking UDP / IPv4 multicast socket for LAN discovery beacons.

///|
#borrow(group_b)
extern "C" fn c_udp_open_rx(
  group_b : Bytes,
  group_len : Int32,
  port : Int32,
) -> Int32 = "devtools_udp_open_rx"

///|
extern "C" fn c_udp_open_tx() -> Int32 = "devtools_udp_open_tx"

///|
extern "C" fn c_udp_local_port(fd : Int32) -> Int32 = "devtools_udp_local_port"

///|
#borrow(host_b, buf)
extern "C" fn c_udp_sendto(
  fd : Int32,
  host_b : Bytes,
  host_len : Int32,
  port : Int32,
  buf : Bytes,
  len : Int32,
) -> Int32 = "devtools_udp_sendto"

///|
#borrow(out_buf, ip_out)
extern "C" fn c_udp_recvfrom(
  fd : Int32,
  out_buf : FixedArray[Byte],
  cap : Int32,
  ip_out : FixedArray[Byte],
  ip_cap : Int32,
) -> Int32 = "devtools_udp_recvfrom"

///|
extern "C" fn c_udp_close(fd : Int32) -> Unit = "devtools_udp_close"

///|
/// Non-blocking UDP socket supporting IPv4 multicast reception and sending.
pub struct UdpSocket {
  mut fd : Int32
  port : Int32
  mut open : Bool
}

///|
pub fn UdpSocket::bind_multicast(
  group~ : String = "239.255.87.87",
  port~ : Int32 = 8799,
) -> Result[UdpSocket, String] {
  let gb = @utf8.encode(group)
  let fd = c_udp_open_rx(gb, gb.length(), port)
  if fd < 0 {
    return Err("udp bind_multicast failed (\{fd})")
  }
  let actual = c_udp_local_port(fd)
  Ok({ fd, port: if actual > 0 { actual } else { port }, open: true, })
}

///|
pub fn UdpSocket::open_tx() -> Result[UdpSocket, String] {
  let fd = c_udp_open_tx()
  if fd < 0 {
    return Err("udp open_tx failed (\{fd})")
  }
  Ok({ fd, port: 0, open: true, })
}

///|
pub fn UdpSocket::local_port(self : UdpSocket) -> Int32 {
  self.port
}

///|
pub fn UdpSocket::is_open(self : UdpSocket) -> Bool {
  self.open && self.fd >= 0
}

///|
pub fn UdpSocket::send_to(
  self : UdpSocket,
  host : String,
  port : Int32,
  data : Bytes,
) -> Result[Int32, String] {
  if !self.is_open() {
    return Err("udp socket closed")
  }
  let hb = @utf8.encode(host)
  let n = c_udp_sendto(self.fd, hb, hb.length(), port, data, data.length())
  if n >= 0 {
    Ok(n)
  } else if n == -1 {
    Ok(0)
  } else {
    Err("udp send_to failed (\{n})")
  }
}

///|
pub fn UdpSocket::recv_from(
  self : UdpSocket,
  max_bytes~ : Int32 = 1024,
) -> Result[(Bytes, String)?, String] {
  if !self.is_open() {
    return Err("udp socket closed")
  }
  let cap = if max_bytes <= 0 { 1024 } else { max_bytes }
  let out_buf : FixedArray[Byte] = FixedArray::make(cap, b'\x00')
  let ip_buf : FixedArray[Byte] = FixedArray::make(64, b'\x00')
  let n = c_udp_recvfrom(self.fd, out_buf, cap, ip_buf, 64)
  if n == -1 {
    return Ok(None)
  }
  if n < 0 {
    return Err("udp recv_from failed (\{n})")
  }
  let pkt = Bytes::from_array(out_buf[:n])
  let mut ip_end = 0
  while ip_end < 64 && ip_buf[ip_end] != b'\x00' {
    ip_end = ip_end + 1
  }
  let sender_ip = @utf8.decode_lossy(Bytes::from_array(ip_buf[:ip_end])[:])
  Ok(Some((pkt, sender_ip)))
}

///|
pub fn UdpSocket::close(self : UdpSocket) -> Unit {
  if self.fd >= 0 {
    c_udp_close(self.fd)
    self.fd = -1
  }
  self.open = false
}
