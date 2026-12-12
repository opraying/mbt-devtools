///|
/// A refused non-blocking connect must surface as an error from the stream
/// (write_step / poll) instead of reporting "would block" forever.
test "tcp connect to a closed port fails instead of polling forever" {
  let listener = match TcpListener::bind("127.0.0.1", 0) {
    Ok(l) => l
    Err(e) => fail("bind failed: \{e}")
  }
  let port = listener.local_port()
  listener.close()
  match TcpStream::connect("127.0.0.1", port) {
    Err(_) => () // refused synchronously
    Ok(stream) => {
      let payload = b"ping"
      let mut outcome : Result[Int32, String]? = None
      for i in 0..<2_000_000 {
        match ByteTransport::write_step(stream, payload) {
          Err(e) => {
            outcome = Some(Err(e))
            break
          }
          Ok(Some(n)) => {
            outcome = Some(Ok(n))
            break
          }
          Ok(None) => ignore(i)
        }
      }
      stream.close()
      guard outcome is Some(Err(_)) else {
        fail(
          "expected a connect failure, the write succeeded or never resolved",
        )
      }
    }
  }
}

///|
test "tcp loopback connect, write and read" {
  let listener = match TcpListener::bind("127.0.0.1", 0) {
    Ok(l) => l
    Err(e) => fail("bind failed: \{e}")
  }
  let client = match TcpStream::connect("127.0.0.1", listener.local_port()) {
    Ok(s) => s
    Err(e) => fail("connect failed: \{e}")
  }
  let mut server : TcpStream? = None
  for _ in 0..<2_000_000 {
    match listener.accept() {
      Ok(Some(s)) => {
        server = Some(s)
        break
      }
      Ok(None) => ()
      Err(e) => fail("accept failed: \{e}")
    }
  }
  guard server is Some(srv) else { fail("no connection accepted") }
  let mut sent = 0
  for _ in 0..<2_000_000 {
    match ByteTransport::write_step(client, b"hello") {
      Ok(Some(n)) => {
        sent = n
        break
      }
      Ok(None) => ()
      Err(e) => fail("write failed: \{e}")
    }
  }
  assert_eq(sent, 5)
  let got = StringBuilder()
  for _ in 0..<2_000_000 {
    match ByteTransport::poll(srv, 64) {
      Data(bs) => {
        for i in 0..<bs.length() {
          got.write_char(bs[i].to_int().unsafe_to_char())
        }
        if got.to_string().length() >= 5 {
          break
        }
      }
      Empty => ()
      Eof => break
    }
  }
  assert_eq(got.to_string(), "hello")
  client.close()
  srv.close()
  listener.close()
}
