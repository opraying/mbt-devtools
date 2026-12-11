///|
/// Native non-blocking POSIX TCP listener and stream implementing `ByteTransport`.

///|
#borrow(host_b)
extern "C" fn c_tcp_listen(
  host_b : Bytes,
  host_len : Int32,
  port : Int32,
) -> Int32 = "devtools_tcp_listen"

///|
extern "C" fn c_tcp_local_port(fd : Int32) -> Int32 = "devtools_tcp_local_port"

///|
extern "C" fn c_tcp_accept(fd : Int32) -> Int32 = "devtools_tcp_accept"

///|
#borrow(host_b)
extern "C" fn c_tcp_connect(
  host_b : Bytes,
  host_len : Int32,
  port : Int32,
) -> Int32 = "devtools_tcp_connect"

///|
#borrow(buf)
extern "C" fn c_tcp_write(
  fd : Int32,
  buf : Bytes,
  offset : Int32,
  len : Int32,
) -> Int32 = "devtools_tcp_write"

///|
#borrow(out)
extern "C" fn c_tcp_read(
  fd : Int32,
  out : FixedArray[Byte],
  cap : Int32,
) -> Int32 = "devtools_tcp_read"

///|
extern "C" fn c_tcp_shutdown_write(fd : Int32) -> Unit = "devtools_tcp_shutdown_write"

///|
extern "C" fn c_tcp_close(fd : Int32) -> Unit = "devtools_tcp_close"

///|
/// Non-blocking IPv4 TCP listener bound to `host:port`.
pub struct TcpListener {
  mut fd : Int32
  port : Int32
}

///|
/// Non-blocking TCP stream implementing `ByteTransport`.
pub struct TcpStream {
  mut fd : Int32
  peer : String
  mut open : Bool
}

///|
pub fn TcpListener::bind(
  host : String,
  port : Int32,
) -> Result[TcpListener, String] {
  let host_b = @utf8.encode(host)
  let fd = c_tcp_listen(host_b, host_b.length(), port)
  if fd < 0 {
    return Err("tcp listen failed (\{fd})")
  }
  let actual = c_tcp_local_port(fd)
  if actual <= 0 {
    c_tcp_close(fd)
    return Err("tcp local_port failed")
  }
  Ok({ fd, port: actual, })
}

///|
pub fn TcpListener::local_port(self : TcpListener) -> Int32 {
  self.port
}

///|
pub fn TcpListener::is_open(self : TcpListener) -> Bool {
  self.fd >= 0
}

///|
pub fn TcpListener::accept(self : TcpListener) -> Result[TcpStream?, String] {
  if self.fd < 0 {
    return Err("tcp listener closed")
  }
  let cfd = c_tcp_accept(self.fd)
  if cfd == -1 {
    return Ok(None)
  }
  if cfd < 0 {
    return Err("tcp accept failed (\{cfd})")
  }
  Ok(Some({ fd: cfd, peer: "tcp", open: true, }))
}

///|
pub fn TcpListener::close(self : TcpListener) -> Unit {
  if self.fd >= 0 {
    c_tcp_close(self.fd)
    self.fd = -1
  }
}

///|
pub fn TcpStream::connect(
  host : String,
  port : Int32,
) -> Result[TcpStream, String] {
  let host_b = @utf8.encode(host)
  let fd = c_tcp_connect(host_b, host_b.length(), port)
  if fd < 0 {
    return Err("tcp connect failed (\{fd})")
  }
  Ok({ fd, peer: "\{host}:\{port}", open: true, })
}

///|
pub fn TcpStream::peer(self : TcpStream) -> String {
  self.peer
}

///|
pub fn TcpStream::is_open(self : TcpStream) -> Bool {
  self.open && self.fd >= 0
}

///|
pub fn TcpStream::close(self : TcpStream) -> Unit {
  if self.fd >= 0 {
    c_tcp_close(self.fd)
    self.fd = -1
  }
  self.open = false
}

///|
pub impl ByteTransport for TcpStream with fn write(self, data) {
  if !self.is_open() {
    return Err("tcp socket closed")
  }
  let total = data.length()
  let mut off = 0
  let mut wait_spins = 0
  while off < total {
    let n = c_tcp_write(self.fd, data, off, total - off)
    if n > 0 {
      off = off + n
      wait_spins = 0
    } else if n == -1 {
      wait_spins = wait_spins + 1
      if wait_spins > 64 {
        return Err("tcp write would block")
      }
    } else {
      return Err("tcp write failed (\{n})")
    }
  }
  Ok(())
}

///|
pub impl ByteTransport for TcpStream with fn write_step(self, data) {
  if !self.is_open() {
    return Err("tcp socket closed")
  }
  let n = c_tcp_write(self.fd, data, 0, data.length())
  if n == -1 {
    Ok(None)
  } else if n >= 0 {
    Ok(Some(n))
  } else {
    Err("tcp write failed (\{n})")
  }
}

///|
pub impl ByteTransport for TcpStream with fn poll(self, max_bytes) {
  if !self.is_open() {
    return Eof
  }
  let cap = if max_bytes <= 0 {
    1
  } else if max_bytes > 65536 {
    65536
  } else {
    max_bytes
  }
  let buf : FixedArray[Byte] = FixedArray::make(cap, b'\x00')
  let n = c_tcp_read(self.fd, buf, cap)
  if n > 0 {
    Data(Bytes::makei(n, fn(i) { buf[i] }))
  } else if n == 0 {
    Eof
  } else if n == -1 {
    Empty
  } else {
    Eof
  }
}

///|
pub impl ByteTransport for TcpStream with fn shutdown_write(self) {
  if self.fd >= 0 {
    c_tcp_shutdown_write(self.fd)
  }
}

///|
pub impl ByteTransport for TcpStream with fn close(self) {
  TcpStream::close(self)
}

///|
pub impl ByteTransport for TcpStream with fn is_open(self) {
  TcpStream::is_open(self)
}

///|
pub impl ByteTransport for TcpStream with fn begin_polling(self) {
  if self.is_open() {
    Ok(())
  } else {
    Err("tcp socket closed")
  }
}
