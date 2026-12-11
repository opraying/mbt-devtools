///|
/// Hub / Elements / Console / Stats / Tape / Session / Log Watch* handlers
/// backed by `protocol_state.mbt`.

///|
fn protocol_encode_elements_node(row : TreeRowMem) -> @rpc.SchemaBinaryValue {
  let pairs : Array[(UInt32, @rpc.SchemaBinaryValue)] = [
    (native_fid("id"), @rpc.SchemaBinaryValue::Int(row.id.to_int())),
    (native_fid("depth"), @rpc.SchemaBinaryValue::Int(row.depth)),
    (native_fid("type"), @rpc.SchemaBinaryValue::Str(row.kind)),
  ]
  match row.name {
    None => ()
    Some(n) => pairs.push((native_fid("name"), @rpc.SchemaBinaryValue::Str(n)))
  }
  if row.box_x != 0.0 || row.box_y != 0.0 || row.box_w > 0.0 || row.box_h > 0.0 {
    pairs.push(
      (
        native_fid("box"),
        @rpc.SchemaBinaryValue::Rec([
          (native_fid("x"), @rpc.SchemaBinaryValue::Num(row.box_x)),
          (native_fid("y"), @rpc.SchemaBinaryValue::Num(row.box_y)),
          (native_fid("width"), @rpc.SchemaBinaryValue::Num(row.box_w)),
          (native_fid("height"), @rpc.SchemaBinaryValue::Num(row.box_h)),
        ]),
      ),
    )
  }
  @rpc.SchemaBinaryValue::Rec(pairs)
}

///|
fn protocol_encode_console(msg : ConsoleMsgMem) -> @rpc.SchemaBinaryValue {
  @rpc.SchemaBinaryValue::Rec([
    (native_fid("seq"), @rpc.SchemaBinaryValue::Int(msg.seq)),
    (native_fid("level"), @rpc.SchemaBinaryValue::Str(msg.level)),
    (native_fid("text"), @rpc.SchemaBinaryValue::Str(msg.text)),
    (native_fid("timestampMs"), @rpc.SchemaBinaryValue::Num(msg.timestamp_ms)),
    (native_fid("source"), @rpc.SchemaBinaryValue::Str(msg.source)),
  ])
}

///|
fn protocol_encode_stats() -> @rpc.SchemaBinaryValue {
  let s = protocol_stats_sample()
  @rpc.SchemaBinaryValue::Rec([
    (native_fid("app"), @rpc.SchemaBinaryValue::Str(s.app)),
    (native_fid("frame"), @rpc.SchemaBinaryValue::Int(s.frame)),
    (native_fid("nodes"), @rpc.SchemaBinaryValue::Int(s.nodes)),
    (native_fid("tapeLen"), @rpc.SchemaBinaryValue::Int(s.tape_len)),
    (native_fid("paused"), @rpc.SchemaBinaryValue::Bool(s.paused)),
  ])
}

///|
fn protocol_encode_session(s : ProtocolSession) -> @rpc.SchemaBinaryValue {
  @rpc.SchemaBinaryValue::Rec([
    (native_fid("key"), @rpc.SchemaBinaryValue::Str(s.id)),
    (native_fid("projectRoot"), @rpc.SchemaBinaryValue::Str(".")),
    (native_fid("projectName"), @rpc.SchemaBinaryValue::Str(s.app_name)),
    (native_fid("platform"), @rpc.SchemaBinaryValue::Str(s.platform)),
    (native_fid("target"), @rpc.SchemaBinaryValue::Str("primary")),
    (native_fid("live"), @rpc.SchemaBinaryValue::Bool(s.alive)),
    (native_fid("appSessions"), @rpc.SchemaBinaryValue::Arr([])),
  ])
}

///|
fn protocol_encode_tape_event(kind : String) -> @rpc.SchemaBinaryValue {
  let tape = protocol_tape()
  @rpc.SchemaBinaryValue::Rec([
    (native_fid("kind"), @rpc.SchemaBinaryValue::Str(kind)),
    (native_fid("frame"), @rpc.SchemaBinaryValue::Int(tape.at)),
  ])
}

///|
fn protocol_encode_log_line(
  text : String,
  seq : Int32,
) -> @rpc.SchemaBinaryValue {
  @rpc.SchemaBinaryValue::Rec([
    (native_fid("source"), @rpc.SchemaBinaryValue::Str("host")),
    (native_fid("level"), @rpc.SchemaBinaryValue::Str("info")),
    (native_fid("text"), @rpc.SchemaBinaryValue::Str(text)),
    (native_fid("seq"), @rpc.SchemaBinaryValue::Int(seq)),
    (native_fid("timestampMs"), @rpc.SchemaBinaryValue::Num(0.0)),
  ])
}

///|
pub fn native_notify_console(msg : ConsoleMsgMem) -> Unit {
  let ids = schema_stream_live_ids("WatchMessages")
  let mut i = 0
  while i < ids.length() {
    let rid = ids[i]
    match
      schema_stream_encode_items_chunk(rid, console_watch_messages_chunk(), [
        protocol_encode_console(msg),
      ]) {
      Err(_) => ()
      Ok(frame) => {
        let _ = schema_stream_push_chunk(rid, frame)
        @rpc.rpc_note_product_wake()
      }
    }
    i = i + 1
  }
}

///|
pub fn native_notify_stats() -> Unit {
  let ids = schema_stream_live_ids("WatchStats")
  let mut i = 0
  while i < ids.length() {
    let rid = ids[i]
    match
      schema_stream_encode_items_chunk(rid, stats_watch_stats_chunk(), [
        protocol_encode_stats(),
      ]) {
      Err(_) => ()
      Ok(frame) => {
        let _ = schema_stream_push_chunk(rid, frame)
        @rpc.rpc_note_product_wake()
      }
    }
    i = i + 1
  }
}

///|
pub fn native_notify_tape(kind : String) -> Unit {
  let ids = schema_stream_live_ids("WatchTape")
  let mut i = 0
  while i < ids.length() {
    let rid = ids[i]
    match
      schema_stream_encode_items_chunk(rid, tapes_watch_tape_chunk(), [
        protocol_encode_tape_event(kind),
      ]) {
      Err(_) => ()
      Ok(frame) => {
        let _ = schema_stream_push_chunk(rid, frame)
        @rpc.rpc_note_product_wake()
      }
    }
    i = i + 1
  }
}

///|
pub fn native_notify_log(line : String) -> Unit {
  let ids = schema_stream_live_ids("WatchLog")
  let mut i = 0
  while i < ids.length() {
    let rid = ids[i]
    match
      schema_stream_encode_items_chunk(rid, session_watch_log_chunk(), [
        protocol_encode_log_line(line, i),
      ]) {
      Err(_) => ()
      Ok(frame) => {
        let _ = schema_stream_push_chunk(rid, frame)
        @rpc.rpc_note_product_wake()
      }
    }
    i = i + 1
  }
}

///|
pub fn native_notify_reveal(path : String) -> Unit {
  let ids = schema_stream_live_ids("WatchReveal")
  let mut i = 0
  while i < ids.length() {
    // Reveal stream item shape varies; push a minimal Str-bearing wake.
    let _ = path
    @rpc.rpc_note_product_wake()
    i = i + 1
  }
}

///|
fn protocol_watch_tree_replies(
  req_id : @rpc.RpcRequestId,
  _payload : Bytes,
) -> Result[Array[Bytes], String] {
  let snap = match native_serve_bind.trees {
    None => None
    Some(t) =>
      match t.snapshot("primary", "layout") {
        Ok(s) => s
        Err(_) => None
      }
  }
  let empty : Array[TreeRowMem] = []
  let (frame, rows) = match snap {
    None => (0, empty)
    Some(s) => (s.frame.to_int(), s.rows)
  }
  let nodes : Array[@rpc.SchemaBinaryValue] = []
  let mut i = 0
  while i < rows.length() {
    nodes.push(protocol_encode_elements_node(rows[i]))
    i = i + 1
  }
  protocol_stats_note_frame(frame, nodes.length())
  let chunk = @rpc.SchemaBinaryValue::Rec([
    (native_fid("revision"), @rpc.SchemaBinaryValue::Int(1)),
    (native_fid("frame"), @rpc.SchemaBinaryValue::Int(frame)),
    (native_fid("offset"), @rpc.SchemaBinaryValue::Int(0)),
    (native_fid("total"), @rpc.SchemaBinaryValue::Int(nodes.length())),
    (native_fid("nodes"), @rpc.SchemaBinaryValue::Arr(nodes)),
  ])
  native_chunk_then_exit(req_id, elements_watch_tree_chunk(), [chunk])
}

///|
fn protocol_watch_apps_replies(
  req_id : @rpc.RpcRequestId,
) -> Result[Array[Bytes], String] {
  let app = @rpc.SchemaBinaryValue::Rec([
    (native_fid("appId"), @rpc.SchemaBinaryValue::Str("moon.primary")),
    (native_fid("appName"), @rpc.SchemaBinaryValue::Str("moon:primary")),
    (native_fid("platform"), @rpc.SchemaBinaryValue::Str("macos")),
    (native_fid("protocolVersion"), @rpc.SchemaBinaryValue::Int(1)),
    (native_fid("contractFingerprint"), @rpc.SchemaBinaryValue::Str("memory")),
  ])
  let response = @rpc.SchemaBinaryValue::Rec([
    (native_fid("apps"), @rpc.SchemaBinaryValue::Arr([app])),
  ])
  match
    schema_stream_encode_items_chunk(req_id, registry_watch_apps_chunk(), [
      response,
    ]) {
    Err(e) => return Err(e)
    Ok(first) =>
      schema_stream_begin(
        req_id,
        "WatchApps",
        first_chunk=Some(first),
        live=true,
      )
  }
}

///|
fn protocol_watch_messages_replies(
  req_id : @rpc.RpcRequestId,
  payload : Bytes,
) -> Result[Array[Bytes], String] {
  let history = native_history_flag(payload)
  let items : Array[@rpc.SchemaBinaryValue] = []
  if history {
    let msgs = protocol_console_history()
    let mut i = 0
    while i < msgs.length() {
      items.push(protocol_encode_console(msgs[i]))
      i = i + 1
    }
  }
  let first : Bytes? = if items.length() > 0 {
    match
      schema_stream_encode_items_chunk(
        req_id,
        console_watch_messages_chunk(),
        items,
      ) {
      Err(e) => return Err(e)
      Ok(b) => Some(b)
    }
  } else {
    None
  }
  schema_stream_begin(req_id, "WatchMessages", first_chunk=first, live=true)
}

///|
fn protocol_watch_stats_replies(
  req_id : @rpc.RpcRequestId,
) -> Result[Array[Bytes], String] {
  match
    schema_stream_encode_items_chunk(req_id, stats_watch_stats_chunk(), [
      protocol_encode_stats(),
    ]) {
    Err(e) => return Err(e)
    Ok(first) =>
      schema_stream_begin(
        req_id,
        "WatchStats",
        first_chunk=Some(first),
        live=true,
      )
  }
}

///|
fn protocol_watch_sessions_replies(
  req_id : @rpc.RpcRequestId,
) -> Result[Array[Bytes], String] {
  let sessions = protocol_sessions()
  let items : Array[@rpc.SchemaBinaryValue] = []
  let mut i = 0
  while i < sessions.length() {
    items.push(protocol_encode_session(sessions[i]))
    i = i + 1
  }
  let list = @rpc.SchemaBinaryValue::Rec([
    (native_fid("sessions"), @rpc.SchemaBinaryValue::Arr(items)),
  ])
  match
    schema_stream_encode_items_chunk(req_id, session_watch_sessions_chunk(), [
      list,
    ]) {
    Err(e) => return Err(e)
    Ok(first) =>
      schema_stream_begin(
        req_id,
        "WatchSessions",
        first_chunk=Some(first),
        live=true,
      )
  }
}

///|
fn protocol_watch_log_replies(
  req_id : @rpc.RpcRequestId,
) -> Result[Array[Bytes], String] {
  let lines = protocol_log_lines()
  let items : Array[@rpc.SchemaBinaryValue] = []
  let mut i = 0
  while i < lines.length() {
    items.push(protocol_encode_log_line(lines[i], i))
    i = i + 1
  }
  let first : Bytes? = if items.length() > 0 {
    match
      schema_stream_encode_items_chunk(req_id, session_watch_log_chunk(), items) {
      Err(e) => return Err(e)
      Ok(b) => Some(b)
    }
  } else {
    None
  }
  schema_stream_begin(req_id, "WatchLog", first_chunk=first, live=true)
}

///|
fn protocol_watch_tape_replies(
  req_id : @rpc.RpcRequestId,
) -> Result[Array[Bytes], String] {
  schema_stream_begin(req_id, "WatchTape", live=true)
}

///|
fn protocol_live_empty(
  req_id : @rpc.RpcRequestId,
  tag : String,
) -> Result[Array[Bytes], String] {
  schema_stream_begin(req_id, tag, live=true)
}

///|
fn protocol_evaluate_exit_hole(payload : Bytes) -> Result[Bytes, String] {
  let source = match
    @rpc.schema_binary_decode_layout(evaluate_request(), payload) {
    Ok(@rpc.SchemaBinaryValue::Rec(pairs)) =>
      match @rpc.schema_binary_rec_get(pairs, native_fid("source")) {
        Some(@rpc.SchemaBinaryValue::Str(s)) => s
        _ => ""
      }
    _ => ""
  }
  // Memory evaluate: record as console log; return undefined.
  let _ = protocol_console_push("log", "> \{source}", source="console")
  let success = @rpc.SchemaBinaryValue::Rec([
    (native_fid("ok"), @rpc.SchemaBinaryValue::Bool(true)),
    (native_fid("text"), @rpc.SchemaBinaryValue::Str("undefined")),
    (native_fid("truncated"), @rpc.SchemaBinaryValue::Bool(false)),
  ])
  @rpc.schema_binary_encode_layout(
    console_evaluate_exit(),
    @rpc.SchemaBinaryValue::ExitOk(success),
  )
}

///|
fn protocol_dev_stats_exit_hole() -> Result[Bytes, String] {
  let s = protocol_stats_sample()
  let entries : Array[@rpc.SchemaBinaryValue] = []
  let mut i = 0
  while i < s.entries.length() {
    let (k, v) = s.entries[i]
    entries.push(
      @rpc.SchemaBinaryValue::Rec([
        (native_fid("key"), @rpc.SchemaBinaryValue::Str(k)),
        (native_fid("value"), @rpc.SchemaBinaryValue::Str(v)),
      ]),
    )
    i = i + 1
  }
  let success = @rpc.SchemaBinaryValue::Rec([
    (native_fid("frame"), @rpc.SchemaBinaryValue::Int(s.frame)),
    (native_fid("entries"), @rpc.SchemaBinaryValue::Arr(entries)),
  ])
  @rpc.schema_binary_encode_layout(
    stats_dev_stats_exit(),
    @rpc.SchemaBinaryValue::ExitOk(success),
  )
}

///|
fn protocol_tape_dump_exit_hole() -> Result[Bytes, String] {
  let success = @rpc.SchemaBinaryValue::Rec([
    (native_fid("tape"), @rpc.SchemaBinaryValue::Json("{}")),
  ])
  @rpc.schema_binary_encode_layout(
    tapes_tape_dump_exit(),
    @rpc.SchemaBinaryValue::ExitOk(success),
  )
}

///|
pub fn protocol_try_stream_replies(
  req_id : @rpc.RpcRequestId,
  tag : String,
  payload : Bytes,
) -> Result[Array[Bytes], String]? {
  match tag {
    "WatchTree" =>
      match protocol_watch_tree_replies(req_id, payload) {
        Err(e) => Some(Err(e))
        Ok(r) => Some(Ok(r))
      }
    "WatchApps" =>
      match protocol_watch_apps_replies(req_id) {
        Err(e) => Some(Err(e))
        Ok(r) => Some(Ok(r))
      }
    "WatchMessages" =>
      match protocol_watch_messages_replies(req_id, payload) {
        Err(e) => Some(Err(e))
        Ok(r) => Some(Ok(r))
      }
    "WatchStats" =>
      match protocol_watch_stats_replies(req_id) {
        Err(e) => Some(Err(e))
        Ok(r) => Some(Ok(r))
      }
    "WatchSessions" =>
      match protocol_watch_sessions_replies(req_id) {
        Err(e) => Some(Err(e))
        Ok(r) => Some(Ok(r))
      }
    "WatchLog" =>
      match protocol_watch_log_replies(req_id) {
        Err(e) => Some(Err(e))
        Ok(r) => Some(Ok(r))
      }
    "WatchTape" =>
      match protocol_watch_tape_replies(req_id) {
        Err(e) => Some(Err(e))
        Ok(r) => Some(Ok(r))
      }
    "WatchReveal" =>
      match protocol_live_empty(req_id, tag) {
        Err(e) => Some(Err(e))
        Ok(r) => Some(Ok(r))
      }
    _ => None
  }
}

///|
pub fn protocol_try_exit_hole(
  tag : String,
  payload : Bytes,
) -> Result[Bytes, String]? {
  match tag {
    "ClearMessages" => {
      protocol_console_clear()
      match native_void_exit_hole() {
        Err(e) => Some(Err(e))
        Ok(b) => Some(Ok(b))
      }
    }
    "Evaluate" =>
      match protocol_evaluate_exit_hole(payload) {
        Err(e) => Some(Err(e))
        Ok(b) => Some(Ok(b))
      }
    "DevStats" =>
      match protocol_dev_stats_exit_hole() {
        Err(e) => Some(Err(e))
        Ok(b) => Some(Ok(b))
      }
    "TapePause" => {
      protocol_tape_pause(true)
      match native_void_exit_hole() {
        Err(e) => Some(Err(e))
        Ok(b) => Some(Ok(b))
      }
    }
    "TapeResume" => {
      protocol_tape_pause(false)
      match native_void_exit_hole() {
        Err(e) => Some(Err(e))
        Ok(b) => Some(Ok(b))
      }
    }
    "TapeStep" => {
      protocol_tape_step()
      match native_void_exit_hole() {
        Err(e) => Some(Err(e))
        Ok(b) => Some(Ok(b))
      }
    }
    "TapeDump" =>
      match protocol_tape_dump_exit_hole() {
        Err(e) => Some(Err(e))
        Ok(b) => Some(Ok(b))
      }
    "Shutdown" | "Quit" =>
      match native_void_exit_hole() {
        Err(e) => Some(Err(e))
        Ok(b) => Some(Ok(b))
      }
    _ => None
  }
}
