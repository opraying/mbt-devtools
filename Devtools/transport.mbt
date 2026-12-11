///|
/// Process-wide DevTools line transport for `ui.__dbgPoll` / `ui.__dbgSend`
/// when `dbg_active` (stand-in for host↔shim JSON bus).

///|
struct DbgTransport {
  mut inbox : Array[String]
  mut outbox : Array[String]
}

///|
let dbg_transport : DbgTransport = { inbox: [], outbox: [], }

///|
/// Host → shim line (queued for `__dbgPoll`).
pub fn dbg_push_inbox(line : String) -> Unit {
  dbg_transport.inbox.push(line)
}

///|
/// Shim → host line (`__dbgSend`). Immediately drains into native CDP +
/// Network ingest when SchemaServe is bound.
pub fn dbg_send(line : String) -> Unit {
  dbg_transport.outbox.push(line)
  // Memory CDP / Network ingest.
  native_drain_dbg_outbox()
  dbg_append_line_to_native(native_dbg_target(), line)
}

///|
/// Guest poll: one line or empty.
pub fn dbg_poll() -> String {
  if dbg_transport.inbox.length() == 0 {
    return ""
  }
  let line = dbg_transport.inbox[0]
  let rest : Array[String] = []
  let mut i = 1
  while i < dbg_transport.inbox.length() {
    rest.push(dbg_transport.inbox[i])
    i = i + 1
  }
  dbg_transport.inbox = rest
  line
}

///|
pub fn dbg_outbox_take() -> Array[String] {
  let out = dbg_transport.outbox
  dbg_transport.outbox = []
  out
}

///|
pub fn dbg_transport_clear() -> Unit {
  dbg_transport.inbox = []
  dbg_transport.outbox = []
}
