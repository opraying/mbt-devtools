///|
/// Explicit execution responsibility for threaded readers, not protocol/queues.
pub(open) trait RpcConnections {
  fn connect(Self, upper : Bool) -> Result[&RpcConnection, String]
}

///|
pub(open) trait RpcConnection {
  fn send(Self, bytes : Bytes) -> Bool
  fn poll(Self, wait_ms : Int32) -> RpcPoll
  /// Failure retains this owner; retry must not release a reused native slot.
  fn close(Self) -> Result[Unit, String]
}
