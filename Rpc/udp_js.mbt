///|
/// JS-target stub for `UdpSocket` (POSIX UDP multicast sockets are native-only).

///|
pub struct UdpSocket {
  port : Int32
}

///|
pub fn UdpSocket::bind_multicast(
  group~ : String = "239.255.87.87",
  port~ : Int32 = 8799,
) -> Result[UdpSocket, String] {
  ignore(group)
  if port < -999999 {
    Ok({ port: 0, })
  } else {
    Err("udp unavailable on js target")
  }
}

///|
pub fn UdpSocket::open_tx() -> Result[UdpSocket, String] {
  Err("udp unavailable on js target")
}

///|
pub fn UdpSocket::local_port(self : UdpSocket) -> Int32 {
  self.port
}

///|
pub fn UdpSocket::is_open(_self : UdpSocket) -> Bool {
  false
}

///|
pub fn UdpSocket::send_to(
  _self : UdpSocket,
  _host : String,
  _port : Int32,
  _data : Bytes,
) -> Result[Int32, String] {
  Err("udp unavailable on js target")
}

///|
pub fn UdpSocket::recv_from(
  _self : UdpSocket,
  max_bytes~ : Int32 = 1024,
) -> Result[(Bytes, String)?, String] {
  ignore(max_bytes)
  Err("udp unavailable on js target")
}

///|
pub fn UdpSocket::close(_self : UdpSocket) -> Unit {
  ()
}
