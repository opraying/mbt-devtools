///|
priv struct MemBytePipeEnd {
  inbound : Array[Bytes]
  outbound : Array[Bytes]
  inbound_eof : Array[Bool]
  outbound_eof : Array[Bool]
}

///|
impl ByteTransport for MemBytePipeEnd with fn write(self, chunk) {
  if self.outbound_eof[0] {
    return Err("pipe closed")
  }
  if chunk.length() > 0 {
    self.outbound.push(chunk)
  }
  Ok(())
}

///|
impl ByteTransport for MemBytePipeEnd with fn write_step(self, chunk) {
  match ByteTransport::write(self, chunk) {
    Ok(_) => Ok(Some(chunk.length()))
    Err(e) => Err(e)
  }
}

///|
impl ByteTransport for MemBytePipeEnd with fn poll(self, _max) {
  if self.inbound.length() > 0 {
    Data(self.inbound.remove(0))
  } else if self.inbound_eof[0] {
    Eof
  } else {
    Empty
  }
}

///|
impl ByteTransport for MemBytePipeEnd with fn shutdown_write(self) {
  self.outbound_eof[0] = true
}

///|
impl ByteTransport for MemBytePipeEnd with fn close(self) {
  self.outbound_eof[0] = true
}

///|
impl ByteTransport for MemBytePipeEnd with fn is_open(self) {
  !self.outbound_eof[0]
}

///|
impl ByteTransport for MemBytePipeEnd with fn begin_polling(_self) {
  Ok(())
}

///|
test "SchemaBinary and RpcWireMessage roundtrip and transport smoke" {
  assert_true(rpc_message_wire_smoke() is Ok(_))
  assert_true(rpc_transport_client_smoke() is Ok(_))
  assert_eq(ws_framing_smoke(), Ok(()))
  let c_to_s : Array[Bytes] = []
  let s_to_c : Array[Bytes] = []
  let c_closed : Array[Bool] = [false]
  let s_closed : Array[Bool] = [false]
  let oc = transport_stream(
    (
      {
        inbound: s_to_c,
        outbound: c_to_s,
        inbound_eof: s_closed,
        outbound_eof: c_closed,
      } : MemBytePipeEnd),
    "127.0.0.1:49152",
  )
  let os = transport_stream(
    (
      {
        inbound: c_to_s,
        outbound: s_to_c,
        inbound_eof: c_closed,
        outbound_eof: s_closed,
      } : MemBytePipeEnd),
    "127.0.0.1:49152",
  )
  match transport_smoke_probe(Ok((oc, os))) {
    Ok(_) => ()
    Err(e) => fail("transport_smoke_probe failed: \{e}")
  }
}
