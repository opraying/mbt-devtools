///|
/// Byte pipe behind RPC `TransportConn` (architecture/io-transports.md).
/// Protocol / framing stay in the neutral RPC model; OS sockets go through this trait so
/// `TransportConn` does not call `net_write` / `net_read` directly.

///|
pub(open) trait ByteTransport {
  /// Write the full buffer (short write / nonblocking wait → Err).
  /// Err can follow partial wire progress: the caller must hard-close rather
  /// than retry a new frame. Polling mode never waits for socket writability.
  fn write(Self, data : Bytes) -> Result[Unit, String]
  /// Incremental setup: None = typed WAIT; Some(n) = accepted prefix.
  /// Retain identical remaining bytes on WAIT (including SSL retry identity).
  fn write_step(Self, data : Bytes) -> Result[Int32?, String]
  /// Read up to `max_bytes`. `Empty` is for non-blocking backends; OS TCP
  /// blocking reads surface as `Data` / `Eof` (never `Empty` today).
  fn poll(Self, max_bytes : Int32) -> TransportPoll
  /// Half-close the write side (TCP shutdown WR).
  fn shutdown_write(Self) -> Unit
  /// Full close (TCP close). Idempotent.
  fn close(Self) -> Unit
  /// Whether the single owned backend is still open.
  fn is_open(Self) -> Bool
  /// Switch to nonblocking tick polling before any protocol setup.
  fn begin_polling(Self) -> Result[Unit, String]
}
