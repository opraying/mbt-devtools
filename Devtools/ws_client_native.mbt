///|
/// Native POSIX TCP + RFC 6455 backend for `WsDevtoolsClient`.
priv struct WsClientBackend {
  mut handshake : @rpc.WsClientHandshake?
  mut conn : @rpc.TransportConn?
  parser : @rpc.FrameParser
  outbound : OutboundWriteQueue
}

///|
fn WsClientBackend::connect(
  host : String,
  port : Int32,
  path : String,
) -> Result[WsClientBackend, String] {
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
fn WsClientBackend::poll_connect(
  self : WsClientBackend,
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
fn WsClientBackend::pending_outbound_bytes(self : WsClientBackend) -> Int32 {
  self.outbound.pending_bytes()
}

///|
fn WsClientBackend::flush(self : WsClientBackend) -> Result[Unit, String] {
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
fn WsClientBackend::send_wire_frame(
  self : WsClientBackend,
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
fn WsClientBackend::poll_wire_frames(
  self : WsClientBackend,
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
fn WsClientBackend::set_on_wake(
  _self : WsClientBackend,
  cb : (() -> Unit)?,
) -> Unit {
  ignore(cb)
}

///|
fn WsClientBackend::close(self : WsClientBackend) -> Unit {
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
