///|
/// Non-blocking cross-platform RFC 6455 WebSocket DevTools RPC client (`native + js`).
/// Uses `@rpc.TcpStream` + `@rpc.WsClientHandshake` on native and browser `WebSocket` on JS.
pub struct WsDevtoolsClient {
  priv backend : WsClientBackend
}

///|
pub fn WsDevtoolsClient::connect(
  host~ : String = "127.0.0.1",
  port~ : Int32 = 9466,
  path~ : String = "/registry",
) -> Result[WsDevtoolsClient, String] {
  match WsClientBackend::connect(host, port, path) {
    Ok(backend) => Ok({ backend, })
    Err(e) => Err(e)
  }
}

///|
pub fn WsDevtoolsClient::poll_connect(
  self : WsDevtoolsClient,
) -> Result[Bool, String] {
  self.backend.poll_connect()
}

///|
pub fn WsDevtoolsClient::pending_outbound_bytes(
  self : WsDevtoolsClient,
) -> Int32 {
  self.backend.pending_outbound_bytes()
}

///|
pub fn WsDevtoolsClient::flush(self : WsDevtoolsClient) -> Result[Unit, String] {
  self.backend.flush()
}

///|
pub fn WsDevtoolsClient::send_wire_frame(
  self : WsDevtoolsClient,
  frame : Bytes,
) -> Result[Unit, String] {
  self.backend.send_wire_frame(frame)
}

///|
pub fn WsDevtoolsClient::poll_wire_frames(
  self : WsDevtoolsClient,
) -> Result[Array[Bytes], String] {
  self.backend.poll_wire_frames()
}

///|
/// Register an optional wake callback fired when browser WebSocket events arrive
/// (`onopen`, `onmessage`, `onclose`, `onerror`). No-op on native polling backends.
pub fn WsDevtoolsClient::set_on_wake(
  self : WsDevtoolsClient,
  cb : (() -> Unit)?,
) -> Unit {
  self.backend.set_on_wake(cb)
}

///|
pub fn WsDevtoolsClient::close(self : WsDevtoolsClient) -> Unit {
  self.backend.close()
}
