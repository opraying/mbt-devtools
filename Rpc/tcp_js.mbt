///|
/// JS-target stub for `TcpListener` and `TcpStream` (POSIX sockets are native-only).

///|
pub struct TcpListener {
  port : Int32
}

///|
pub struct TcpStream {
  peer : String
}

///|
pub fn TcpListener::bind(
  _host : String,
  _port : Int32,
) -> Result[TcpListener, String] {
  if _port < -999999 {
    Ok({ port: 0, })
  } else {
    Err("tcp unavailable on js target")
  }
}

///|
pub fn TcpListener::local_port(self : TcpListener) -> Int32 {
  self.port
}

///|
pub fn TcpListener::is_open(_self : TcpListener) -> Bool {
  false
}

///|
pub fn TcpListener::accept(_self : TcpListener) -> Result[TcpStream?, String] {
  Err("tcp unavailable on js target")
}

///|
pub fn TcpListener::close(_self : TcpListener) -> Unit {
  ()
}

///|
pub fn TcpStream::connect(
  _host : String,
  _port : Int32,
) -> Result[TcpStream, String] {
  if _port < -999999 {
    Ok({ peer: "", })
  } else {
    Err("tcp unavailable on js target")
  }
}

///|
pub fn TcpStream::peer(self : TcpStream) -> String {
  self.peer
}

///|
pub fn TcpStream::is_open(_self : TcpStream) -> Bool {
  false
}

///|
pub fn TcpStream::close(_self : TcpStream) -> Unit {
  ()
}

///|
pub impl ByteTransport for TcpStream with fn write(_self, _data) {
  Err("tcp unavailable on js target")
}

///|
pub impl ByteTransport for TcpStream with fn write_step(_self, _data) {
  Err("tcp unavailable on js target")
}

///|
pub impl ByteTransport for TcpStream with fn poll(_self, _max_bytes) {
  Eof
}

///|
pub impl ByteTransport for TcpStream with fn shutdown_write(_self) {
  ()
}

///|
pub impl ByteTransport for TcpStream with fn close(_self) {
  ()
}

///|
pub impl ByteTransport for TcpStream with fn is_open(_self) {
  false
}

///|
pub impl ByteTransport for TcpStream with fn begin_polling(_self) {
  Err("tcp unavailable on js target")
}
