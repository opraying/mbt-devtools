///|
/// SchemaBinary serve handler plugged into `RpcPipes` (`SchemaServe`).
/// DevTools `DevtoolsHub` implements this; the engine
/// package never names hub/agent types.

///|
pub(open) trait SchemaWireHandler {
  /// One inbound RpcMessage frame → zero or more outbound frames
  /// (unary: one Exit; stream: Chunk* then Exit). Each element is a full
  /// length-prefixed fingerprint frame (`RpcWireMessage::encode`).
  fn handle_wire_frame(Self, frame : Bytes) -> Result[Array[Bytes], String]
}

///|
/// Fallback when `SchemaServe` opens without a registered handler.
pub(all) struct NoopSchemaHandler {
  _pad : Int32
}

///|
pub fn NoopSchemaHandler::new() -> NoopSchemaHandler {
  { _pad: 0, }
}

///|
pub impl SchemaWireHandler for NoopSchemaHandler with fn handle_wire_frame(_, _) {
  Err("rpc: SchemaServe has no handler")
}

///|
let noop_schema_handler : NoopSchemaHandler = NoopSchemaHandler::new()

///|
/// SchemaServe → guest turn latch (stand-in for cdp::wake_guests +
/// RpcPipe.wakeReaders). Generic: any SchemaWireHandler path can arm it.
struct SchemaGuestWake {
  mut pending : Bool
  mut script : String
}

///|
let schema_guest_wake : SchemaGuestWake = { pending: false, script: "", }

///|
/// Alias kept for hermes guest_schedule / existing smokes.
pub fn rpc_product_wake_pending() -> Bool {
  schema_guest_wake.pending
}

///|
pub fn rpc_clear_product_wake() -> Unit {
  schema_guest_wake.pending = false
  schema_guest_wake.script = ""
}

///|
pub fn rpc_take_product_wake_script() -> String {
  let s = schema_guest_wake.script
  schema_guest_wake.script = ""
  s
}

///|
pub fn rpc_note_product_wake() -> Unit {
  schema_guest_wake.pending = true
  schema_guest_wake.script = "try{if(globalThis.rpc&&typeof globalThis.rpc.wakeReaders===\"function\")globalThis.rpc.wakeReaders()}catch(_e){}"
}
