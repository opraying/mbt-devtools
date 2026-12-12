///|
/// Native panel SchemaServe handlers — Network / Performance / Observe /
/// Debugger / Screenshot / Trees. Memory backends; Watch* emit history
/// Chunk then Exit (no live follow / Ack latch yet).

///|
fn native_void_exit_hole() -> Result[Bytes, String] {
  @rpc.schema_binary_encode_layout(
    elements_watch_tree_exit(),
    @rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Undefined),
  )
}

///|
pub fn native_fid(name : String) -> UInt32 {
  @rpc.schema_binary_field_id_from_name(name)
}

///|
/// Process-wide Memory backends for SchemaServe native tags.
struct NativeServeBind {
  mut panels : NativePanels?
  mut cdp : MemoryCdpBridge?
  mut frames : FakeFrames?
  mut serve_frames : &ServeFrameSource?
  mut trees : MemoryCoreTrees?
  /// macOS / product dbg target for `DbgTargetBus` bridge (0 = unset).
  mut dbg_target : Int64
  /// Mounted Effect UI component-instance provider for the guest
  /// `"effect-ui"` Trees kind (`None` = no Effect UI root mounted).
  mut effect_ui : (() -> Array[EffectUiNodeSnapshot])?
  /// Last published kernel-tree frame (chunk `frame` for guest tree kinds
  /// such as `"effect-ui"` that have no box source of their own).
  mut trees_frame : Int32
  /// Current presented frame sequence matching `serve_frames` / `frames`.
  mut capture_seq : UInt64
  /// Single-flight encoded chunk cache keyed by `"{format}:{chunk_size}"`.
  capture_chunk_cache : Map[String, (UInt64, Array[Bytes])]
  /// Single-flight encoded tree chunk cache keyed by `kind`.
  trees_chunk_cache : Map[String, (Int32, Array[Bytes])]
}

///|
let native_serve_bind : NativeServeBind = {
  panels: None,
  cdp: None,
  frames: None,
  serve_frames: None,
  trees: None,
  dbg_target: 0L,
  effect_ui: None,
  trees_frame: 0,
  capture_seq: 0UL,
  capture_chunk_cache: Map([]),
  trees_chunk_cache: Map([]),
}

///|
/// Bind Memory native backends used by SchemaServe.
pub fn bind_native_serve(
  panels : NativePanels,
  cdp~ : MemoryCdpBridge = MemoryCdpBridge::new(),
  frames~ : FakeFrames = FakeFrames::new(),
  trees~ : MemoryCoreTrees = MemoryCoreTrees::new(),
  dbg_target~ : Int64 = 0L,
  serve_frames~ : &ServeFrameSource? = None,
  effect_ui~ : (() -> Array[EffectUiNodeSnapshot])? = None,
) -> Unit {
  native_serve_bind.panels = Some(panels)
  native_serve_bind.cdp = Some(cdp)
  native_serve_bind.frames = Some(frames)
  native_serve_bind.serve_frames = serve_frames
  native_serve_bind.trees = Some(trees)
  native_serve_bind.dbg_target = dbg_target
  native_serve_bind.effect_ui = effect_ui
  native_serve_bind.capture_seq = 0UL
  native_serve_bind.capture_chunk_cache.clear()
  native_serve_bind.trees_chunk_cache.clear()
}

///|
pub fn unbind_native_serve() -> Unit {
  native_serve_bind.panels = None
  native_serve_bind.cdp = None
  native_serve_bind.frames = None
  native_serve_bind.serve_frames = None
  native_serve_bind.trees = None
  native_serve_bind.dbg_target = 0L
  native_serve_bind.effect_ui = None
  native_serve_bind.trees_frame = 0
  native_serve_bind.capture_seq = 0UL
  native_serve_bind.capture_chunk_cache.clear()
  native_serve_bind.trees_chunk_cache.clear()
  schema_stream_clear()
}

///|
/// Dual-write publish for macOS `publish_core_trees` → SchemaServe trees.
pub fn native_trees_publish(
  target : String,
  layout : TreeSnapshotMem,
  draw : TreeSnapshotMem,
) -> Unit {
  native_serve_bind.trees_frame = layout.frame.to_int()
  native_serve_bind.trees_chunk_cache.clear()
  match native_serve_bind.trees {
    None => ()
    Some(t) => t.publish(target, layout, draw)
  }
}

///|
/// Present once per display frame (AppKit ServeFrameSource or FakeFrames).
pub fn native_frames_present() -> Unit {
  let next_seq = match native_serve_bind.serve_frames {
    Some(sf) => sf.present()
    None =>
      match native_serve_bind.frames {
        None => native_serve_bind.capture_seq
        Some(f) => f.present()
      }
  }
  native_serve_bind.capture_seq = next_seq
  native_serve_bind.capture_chunk_cache.clear()
}

///|
pub fn native_dbg_target() -> Int64 {
  native_serve_bind.dbg_target
}

///|
/// Drain guest `__dbgSend` outbox into CDP + Network ingest (Memory bridge).
pub fn native_drain_dbg_outbox() -> Unit {
  let lines = dbg_outbox_take()
  let mut i = 0
  while i < lines.length() {
    let line = lines[i]
    match native_serve_bind.cdp {
      None => ()
      Some(bus) => CdpBus::ingest(bus, line)
    }
    match native_serve_bind.panels {
      None => ()
      Some(p) => p.ingest("primary", line)
    }
    protocol_ingest_bus_line(line)
    i = i + 1
  }
}

///|
fn native_cdp(cdp_method : String, params : String) -> Result[String, String] {
  match native_serve_bind.cdp {
    None => Err("native: no CdpBus")
    Some(bus) => {
      let r = CdpBus::cdp(bus, 0L, cdp_method, params)
      // Hub → guest: push CDP command lines for `__dbgPoll`.
      let outs = bus.take_outbound()
      let mut i = 0
      while i < outs.length() {
        dbg_push_inbox(outs[i])
        i = i + 1
      }
      r
    }
  }
}

///|
fn native_exit_msg(
  req_id : @rpc.RpcRequestId,
  hole : Bytes,
) -> Result[Bytes, String] {
  let exit_msg : @rpc.RpcWireMessage = @rpc.RpcWireMessage::Exit(req_id, hole)
  exit_msg.encode()
}

///|
fn native_chunk_then_exit(
  req_id : @rpc.RpcRequestId,
  chunk_layout : @rpc.SchemaBinaryLayout,
  items : Array[@rpc.SchemaBinaryValue],
) -> Result[Array[Bytes], String] {
  let encoded : Array[Bytes] = []
  if items.length() > 0 {
    let values = match
      @rpc.schema_binary_encode_layout(
        chunk_layout,
        @rpc.SchemaBinaryValue::Arr(items),
      ) {
      Err(e) => return Err("chunk encode: \{e}")
      Ok(b) => b
    }
    encoded.push(values)
  }
  wrap_cached_chunks_then_exit(req_id, encoded)
}

///|
fn wrap_cached_chunks_then_exit(
  req_id : @rpc.RpcRequestId,
  encoded_chunks : Array[Bytes],
) -> Result[Array[Bytes], String] {
  let replies : Array[Bytes] = []
  let mut i = 0
  while i < encoded_chunks.length() {
    let chunk_msg : @rpc.RpcWireMessage = @rpc.RpcWireMessage::Chunk(
      req_id,
      encoded_chunks[i],
    )
    match chunk_msg.encode() {
      Err(e) => return Err(e)
      Ok(b) => replies.push(b)
    }
    i = i + 1
  }
  let hole = match native_void_exit_hole() {
    Err(e) => return Err(e)
    Ok(b) => b
  }
  match native_exit_msg(req_id, hole) {
    Err(e) => return Err(e)
    Ok(b) => replies.push(b)
  }
  Ok(replies)
}

///|
fn native_history_flag(payload : Bytes) -> Bool {
  match @rpc.schema_binary_decode_layout(watch_history_request(), payload) {
    Ok(@rpc.SchemaBinaryValue::Rec(pairs)) =>
      match @rpc.schema_binary_rec_get(pairs, 1248952799U) {
        Some(@rpc.SchemaBinaryValue::Bool(b)) => b
        _ => true
      }
    _ => true
  }
}

///|
fn native_encode_network_entry(
  e : NativeNetworkEntry,
) -> @rpc.SchemaBinaryValue {
  @rpc.SchemaBinaryValue::Rec([
    (native_fid("requestId"), @rpc.SchemaBinaryValue::Str(e.request_id)),
    (native_fid("method"), @rpc.SchemaBinaryValue::Str(e.http_method)),
    (native_fid("url"), @rpc.SchemaBinaryValue::Str(e.url)),
    (native_fid("done"), @rpc.SchemaBinaryValue::Bool(false)),
  ])
}

///|
fn native_watch_requests_replies(
  req_id : @rpc.RpcRequestId,
  payload : Bytes,
) -> Result[Array[Bytes], String] {
  let history = native_history_flag(payload)
  let entries = match native_serve_bind.panels {
    None => []
    Some(p) => p.entries_for("primary")
  }
  let items : Array[@rpc.SchemaBinaryValue] = []
  if history {
    let mut i = 0
    while i < entries.length() {
      items.push(native_encode_network_entry(entries[i]))
      i = i + 1
    }
  }
  let first : Bytes? = if items.length() > 0 {
    match
      schema_stream_encode_items_chunk(
        req_id,
        network_watch_requests_chunk(),
        items,
      ) {
      Err(e) => return Err(e)
      Ok(b) => Some(b)
    }
  } else {
    None
  }
  // Live follow: stay open for ingest-driven Chunks.
  schema_stream_begin(req_id, "WatchRequests", first_chunk=first, live=true)
}

///|
/// Notify open WatchRequests streams of a new network row.
pub fn native_notify_network(entry : NativeNetworkEntry) -> Unit {
  let ids = schema_stream_live_ids("WatchRequests")
  let mut i = 0
  while i < ids.length() {
    let rid = ids[i]
    match
      schema_stream_encode_items_chunk(rid, network_watch_requests_chunk(), [
        native_encode_network_entry(entry),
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
fn native_watch_performance_replies(
  req_id : @rpc.RpcRequestId,
  payload : Bytes,
) -> Result[Array[Bytes], String] {
  let history = native_history_flag(payload)
  let items : Array[@rpc.SchemaBinaryValue] = []
  if history {
    // Synthetic Memory sample (timestamp only — required field).
    items.push(
      @rpc.SchemaBinaryValue::Rec([
        (native_fid("timestampMs"), @rpc.SchemaBinaryValue::Num(0.0)),
      ]),
    )
  }
  native_chunk_then_exit(req_id, performance_watch_performance_chunk(), items)
}

///|
fn native_watch_telemetry_replies(
  req_id : @rpc.RpcRequestId,
  payload : Bytes,
) -> Result[Array[Bytes], String] {
  let history = native_history_flag(payload)
  let items : Array[@rpc.SchemaBinaryValue] = []
  if history {
    items.push(
      @rpc.SchemaBinaryValue::Rec([
        (native_fid("spans"), @rpc.SchemaBinaryValue::Arr([])),
        (native_fid("logs"), @rpc.SchemaBinaryValue::Arr([])),
        (native_fid("metrics"), @rpc.SchemaBinaryValue::Arr([])),
      ]),
    )
  }
  native_chunk_then_exit(req_id, observe_watch_telemetry_chunk(), items)
}

///|
fn native_encode_debugger_kind(kind : String) -> @rpc.SchemaBinaryValue {
  @rpc.SchemaBinaryValue::Rec([
    (native_fid("kind"), @rpc.SchemaBinaryValue::Str(kind)),
  ])
}

///|
fn native_watch_debugger_replies(
  req_id : @rpc.RpcRequestId,
  payload : Bytes,
) -> Result[Array[Bytes], String] {
  let _ = native_cdp("Debugger.enable", "{}")
  let history = native_history_flag(payload)
  let items : Array[@rpc.SchemaBinaryValue] = []
  if history {
    match native_serve_bind.cdp {
      None => ()
      Some(bus) => {
        let scripts = bus.scripts()
        let mut i = 0
        while i < scripts.length() {
          let (sid, url, len) = scripts[i]
          items.push(
            @rpc.SchemaBinaryValue::Rec([
              (native_fid("kind"), @rpc.SchemaBinaryValue::Str("scriptParsed")),
              (
                native_fid("script"),
                @rpc.SchemaBinaryValue::Rec([
                  (native_fid("scriptId"), @rpc.SchemaBinaryValue::Str(sid)),
                  (native_fid("url"), @rpc.SchemaBinaryValue::Str(url)),
                  (native_fid("length"), @rpc.SchemaBinaryValue::Int(len)),
                ]),
              ),
            ]),
          )
          i = i + 1
        }
        let evs = bus.take_debugger_events()
        let mut j = 0
        while j < evs.length() {
          let kind = if evs[j].contains("Debugger.paused") {
            "paused"
          } else if evs[j].contains("Debugger.resumed") {
            "resumed"
          } else if evs[j].contains("Debugger.breakpointResolved") {
            "breakpointResolved"
          } else {
            "scriptParsed"
          }
          items.push(native_encode_debugger_kind(kind))
          j = j + 1
        }
      }
    }
  }
  let first : Bytes? = if items.length() > 0 {
    match
      schema_stream_encode_items_chunk(
        req_id,
        debugger_watch_debugger_chunk(),
        items,
      ) {
      Err(e) => return Err(e)
      Ok(b) => Some(b)
    }
  } else {
    None
  }
  schema_stream_begin(req_id, "WatchDebugger", first_chunk=first, live=true)
}

///|
pub fn native_notify_debugger_event(kind : String) -> Unit {
  let ids = schema_stream_live_ids("WatchDebugger")
  let mut i = 0
  while i < ids.length() {
    let rid = ids[i]
    match
      schema_stream_encode_items_chunk(rid, debugger_watch_debugger_chunk(), [
        native_encode_debugger_kind(kind),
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
fn native_encode_shot_chunk(c : ScreenshotChunkMem) -> @rpc.SchemaBinaryValue {
  @rpc.SchemaBinaryValue::Rec([
    (native_fid("seq"), @rpc.SchemaBinaryValue::Int(c.seq.to_int())),
    (native_fid("width"), @rpc.SchemaBinaryValue::Int(c.width)),
    (native_fid("height"), @rpc.SchemaBinaryValue::Int(c.height)),
    (native_fid("scale"), @rpc.SchemaBinaryValue::Num(c.scale)),
    (native_fid("format"), @rpc.SchemaBinaryValue::Str(c.format)),
    (native_fid("offset"), @rpc.SchemaBinaryValue::Int(c.offset)),
    (native_fid("total"), @rpc.SchemaBinaryValue::Int(c.total)),
    (native_fid("bytes"), @rpc.SchemaBinaryValue::Bytes(c.bytes)),
  ])
}

///|
fn native_capture_replies(
  req_id : @rpc.RpcRequestId,
  payload : Bytes,
) -> Result[Array[Bytes], String] {
  let (format, chunk_size) = match
    @rpc.schema_binary_decode_layout(screenshot_request(), payload) {
    Ok(@rpc.SchemaBinaryValue::Rec(pairs)) => {
      let fmt = match @rpc.schema_binary_rec_get(pairs, native_fid("format")) {
        Some(@rpc.SchemaBinaryValue::Str(s)) => s
        _ => native_image_rgba
      }
      let cs = match
        @rpc.schema_binary_rec_get(pairs, native_fid("chunkSize")) {
        Some(@rpc.SchemaBinaryValue::Int(n)) => if n > 0 { n } else { 65536 }
        _ => 65536
      }
      (fmt, cs)
    }
    _ => (native_image_rgba, 65536)
  }
  let target = Some(1L)
  match native_serve_bind.serve_frames {
    Some(sf) => {
      let cache_key = "\{format}:\{chunk_size}"
      match native_serve_bind.capture_chunk_cache.get(cache_key) {
        Some((seq, cached_chunks)) =>
          if seq == native_serve_bind.capture_seq {
            return wrap_cached_chunks_then_exit(req_id, cached_chunks)
          }
        None => ()
      }
      let captured = match sf.capture(target, format) {
        Err(e) => return Err(e)
        Ok(f) => f
      }
      let chunks = image_chunks(captured, chunk_size)
      let items : Array[@rpc.SchemaBinaryValue] = []
      let mut i = 0
      while i < chunks.length() {
        items.push(native_encode_shot_chunk(chunks[i]))
        i = i + 1
      }
      let encoded_chunks : Array[Bytes] = []
      if items.length() > 0 {
        let values = match
          @rpc.schema_binary_encode_layout(
            screenshot_capture_chunk(),
            @rpc.SchemaBinaryValue::Arr(items),
          ) {
          Err(e) => return Err("chunk encode: \{e}")
          Ok(b) => b
        }
        encoded_chunks.push(values)
      }
      native_serve_bind.capture_chunk_cache[cache_key] = (
        native_serve_bind.capture_seq,
        encoded_chunks,
      )
      return wrap_cached_chunks_then_exit(req_id, encoded_chunks)
    }
    None => {
      let frames = match native_serve_bind.frames {
        None => return Err("Capture: no frames")
        Some(f) => f
      }
      match capture_once(frames, target, format, chunk_size) {
        Err(e) => return Err(e)
        Ok(parts) => {
          // capture_once already chunked — encode parts directly below.
          let items0 : Array[@rpc.SchemaBinaryValue] = []
          let mut k = 0
          while k < parts.length() {
            items0.push(native_encode_shot_chunk(parts[k]))
            k = k + 1
          }
          return native_chunk_then_exit(
            req_id,
            screenshot_capture_chunk(),
            items0,
          )
        }
      }
    }
  }
}

///|
fn native_get_script_source_replies(
  req_id : @rpc.RpcRequestId,
  payload : Bytes,
) -> Result[Array[Bytes], String] {
  let (script_id, chunk_size) = match
    @rpc.schema_binary_decode_layout(script_source_request(), payload) {
    Ok(@rpc.SchemaBinaryValue::Rec(pairs)) => {
      let sid = match
        @rpc.schema_binary_rec_get(pairs, native_fid("scriptId")) {
        Some(@rpc.SchemaBinaryValue::Str(s)) => s
        _ => ""
      }
      let cs = match
        @rpc.schema_binary_rec_get(pairs, native_fid("chunkSize")) {
        Some(@rpc.SchemaBinaryValue::Int(n)) =>
          if n > 0 {
            n
          } else {
            64 * 1024
          }
        _ => 64 * 1024
      }
      (sid, cs)
    }
    _ => ("", 64 * 1024)
  }
  let source = match native_serve_bind.cdp {
    None => ""
    Some(bus) => bus.script_source(script_id)
  }
  let source = if source.length() == 0 && native_serve_bind.dbg_target > 0L {
    dbg_get_script_source(native_serve_bind.dbg_target, script_id).unwrap_or("")
  } else {
    source
  }
  // Ask Memory CDP (auto-reply) so dbg bridge sees the command.
  let params = "{\"scriptId\":\"\{script_id}\"}"
  let _ = native_cdp("Debugger.getScriptSource", params)
  let items : Array[@rpc.SchemaBinaryValue] = []
  let _ = chunk_size
  if source.length() == 0 {
    items.push(
      @rpc.SchemaBinaryValue::Rec([
        (native_fid("scriptId"), @rpc.SchemaBinaryValue::Str(script_id)),
        (native_fid("offset"), @rpc.SchemaBinaryValue::Int(0)),
        (native_fid("total"), @rpc.SchemaBinaryValue::Int(0)),
        (native_fid("text"), @rpc.SchemaBinaryValue::Str("")),
        (
          native_fid("note"),
          @rpc.SchemaBinaryValue::Str(
            "The engine kept no source text for this script.",
          ),
        ),
      ]),
    )
  } else {
    // Memory: one Chunk with the full source (chunkSize ignored).
    items.push(
      @rpc.SchemaBinaryValue::Rec([
        (native_fid("scriptId"), @rpc.SchemaBinaryValue::Str(script_id)),
        (native_fid("offset"), @rpc.SchemaBinaryValue::Int(0)),
        (native_fid("total"), @rpc.SchemaBinaryValue::Int(source.length())),
        (native_fid("text"), @rpc.SchemaBinaryValue::Str(source)),
      ]),
    )
  }
  native_chunk_then_exit(req_id, debugger_get_script_source_chunk(), items)
}

///|
fn native_encode_tree_row(
  row : TreeRowMem,
  attrs~ : Array[(String, String)] = [],
) -> @rpc.SchemaBinaryValue {
  let safe_attrs = redact_sensitive_pairs(attrs)
  let encoded_attrs : Array[@rpc.SchemaBinaryValue] = []
  for pair in safe_attrs {
    encoded_attrs.push(
      @rpc.SchemaBinaryValue::Rec([
        (native_fid("name"), @rpc.SchemaBinaryValue::Str(pair.0)),
        (
          native_fid("value"),
          @rpc.SchemaBinaryValue::Variant(
            2,
            @rpc.SchemaBinaryValue::Str(pair.1),
          ),
        ),
      ]),
    )
  }
  let pairs : Array[(UInt32, @rpc.SchemaBinaryValue)] = [
    (native_fid("id"), @rpc.SchemaBinaryValue::Int(row.id.to_int())),
    (
      native_fid("parentId"),
      @rpc.SchemaBinaryValue::Int(row.parent_id.to_int()),
    ),
    (native_fid("depth"), @rpc.SchemaBinaryValue::Int(row.depth)),
    (native_fid("kind"), @rpc.SchemaBinaryValue::Str(row.kind)),
    (native_fid("attrs"), @rpc.SchemaBinaryValue::Arr(encoded_attrs)),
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
fn native_watch_trees_replies(
  req_id : @rpc.RpcRequestId,
  payload : Bytes,
) -> Result[Array[Bytes], String] {
  let kind = match
    @rpc.schema_binary_decode_layout(watch_trees_request(), payload) {
    Ok(@rpc.SchemaBinaryValue::Rec(pairs)) =>
      match @rpc.schema_binary_rec_get(pairs, native_fid("kind")) {
        Some(@rpc.SchemaBinaryValue::Str(s)) => s
        _ => "layout"
      }
    _ => "layout"
  }
  // Guest `"effect-ui"` kind: rows come from the mounted Effect UI
  // provider, not the kernel box source. No provider -> the kind is
  // advertised unavailable and we serve an honest empty chunk instead of
  // mislabelled layout rows.
  let (frame, rows, effect_attrs) : (
    Int32,
    Array[TreeRowMem],
    Map[Int64, Array[(String, String)]]?,
  ) = if kind == "effect-ui" {
    match native_serve_bind.effect_ui {
      Some(p) => {
        let snaps = p()
        let eff_rows : Array[TreeRowMem] = []
        let eff_attrs : Map[Int64, Array[(String, String)]] = Map([])
        for n in snaps {
          eff_rows.push(effect_ui_tree_row(n))
          eff_attrs[n.id.to_int64()] = effect_ui_node_attrs(n)
        }
        (native_serve_bind.trees_frame, eff_rows, Some(eff_attrs))
      }
      None => (native_serve_bind.trees_frame, [], Some(Map([])))
    }
  } else {
    let snap_kind = if kind == "draw" { "draw" } else { "layout" }
    let snap = match native_serve_bind.trees {
      None => None
      Some(t) =>
        match t.snapshot("primary", snap_kind) {
          Ok(s) => s
          Err(_) => None
        }
    }
    match snap {
      None => (0, [], None)
      Some(s) => (s.frame.to_int(), s.rows, None)
    }
  }
  match native_serve_bind.trees_chunk_cache.get(kind) {
    Some((cached_frame, cached_chunks)) =>
      if cached_frame == frame {
        return wrap_cached_chunks_then_exit(req_id, cached_chunks)
      }
    None => ()
  }
  let total = rows.length()
  let chunk_limit = 256
  if total <= chunk_limit {
    let nodes : Array[@rpc.SchemaBinaryValue] = []
    let mut i = 0
    while i < total {
      let row = rows[i]
      let attrs = match effect_attrs {
        Some(m) =>
          match m.get(row.id) {
            Some(a) => a
            None => []
          }
        None =>
          match native_serve_bind.trees {
            Some(t) => t.row_attrs("primary", row.id)
            None => []
          }
      }
      nodes.push(native_encode_tree_row(row, attrs~))
      i = i + 1
    }
    let chunk = @rpc.SchemaBinaryValue::Rec([
      (native_fid("kind"), @rpc.SchemaBinaryValue::Str(kind)),
      (native_fid("revision"), @rpc.SchemaBinaryValue::Int(1)),
      (native_fid("frame"), @rpc.SchemaBinaryValue::Int(frame)),
      (native_fid("offset"), @rpc.SchemaBinaryValue::Int(0)),
      (native_fid("total"), @rpc.SchemaBinaryValue::Int(total)),
      (native_fid("nodes"), @rpc.SchemaBinaryValue::Arr(nodes)),
    ])
    let values = match
      @rpc.schema_binary_encode_layout(
        trees_watch_trees_chunk(),
        @rpc.SchemaBinaryValue::Arr([chunk]),
      ) {
      Err(e) => return Err("chunk encode: \{e}")
      Ok(b) => b
    }
    let encoded_chunks = [values]
    native_serve_bind.trees_chunk_cache[kind] = (frame, encoded_chunks)
    return wrap_cached_chunks_then_exit(req_id, encoded_chunks)
  }
  let encoded_chunks : Array[Bytes] = []
  let mut start = 0
  while start < total {
    let end = if start + chunk_limit < total {
      start + chunk_limit
    } else {
      total
    }
    let nodes : Array[@rpc.SchemaBinaryValue] = []
    let mut i = start
    while i < end {
      let row = rows[i]
      let attrs = match effect_attrs {
        Some(m) =>
          match m.get(row.id) {
            Some(a) => a
            None => []
          }
        None =>
          match native_serve_bind.trees {
            Some(t) => t.row_attrs("primary", row.id)
            None => []
          }
      }
      nodes.push(native_encode_tree_row(row, attrs~))
      i = i + 1
    }
    let chunk = @rpc.SchemaBinaryValue::Rec([
      (native_fid("kind"), @rpc.SchemaBinaryValue::Str(kind)),
      (native_fid("revision"), @rpc.SchemaBinaryValue::Int(1)),
      (native_fid("frame"), @rpc.SchemaBinaryValue::Int(frame)),
      (native_fid("offset"), @rpc.SchemaBinaryValue::Int(start)),
      (native_fid("total"), @rpc.SchemaBinaryValue::Int(total)),
      (native_fid("nodes"), @rpc.SchemaBinaryValue::Arr(nodes)),
    ])
    let values = match
      @rpc.schema_binary_encode_layout(
        trees_watch_trees_chunk(),
        @rpc.SchemaBinaryValue::Arr([chunk]),
      ) {
      Err(e) => return Err("chunk encode: \{e}")
      Ok(b) => b
    }
    encoded_chunks.push(values)
    start = end
  }
  native_serve_bind.trees_chunk_cache[kind] = (frame, encoded_chunks)
  wrap_cached_chunks_then_exit(req_id, encoded_chunks)
}

///|
/// Stream handlers (Chunk* + Exit). None = not a stream tag.
pub fn native_try_stream_replies(
  req_id : @rpc.RpcRequestId,
  tag : String,
  payload : Bytes,
) -> Result[Array[Bytes], String]? {
  match protocol_try_stream_replies(req_id, tag, payload) {
    Some(r) => return Some(r)
    None => ()
  }
  match tag {
    "WatchRequests" =>
      match native_watch_requests_replies(req_id, payload) {
        Err(e) => Some(Err(e))
        Ok(r) => Some(Ok(r))
      }
    "WatchPerformance" =>
      match native_watch_performance_replies(req_id, payload) {
        Err(e) => Some(Err(e))
        Ok(r) => Some(Ok(r))
      }
    "WatchTelemetry" =>
      match native_watch_telemetry_replies(req_id, payload) {
        Err(e) => Some(Err(e))
        Ok(r) => Some(Ok(r))
      }
    "WatchDebugger" =>
      match native_watch_debugger_replies(req_id, payload) {
        Err(e) => Some(Err(e))
        Ok(r) => Some(Ok(r))
      }
    "Capture" =>
      match native_capture_replies(req_id, payload) {
        Err(e) => Some(Err(e))
        Ok(r) => Some(Ok(r))
      }
    "GetScriptSource" =>
      match native_get_script_source_replies(req_id, payload) {
        Err(e) => Some(Err(e))
        Ok(r) => Some(Ok(r))
      }
    "WatchTrees" | "TreeSnapshot" =>
      match native_watch_trees_replies(req_id, payload) {
        Err(e) => Some(Err(e))
        Ok(r) => Some(Ok(r))
      }
    "WatchPicks" =>
      // Live pick stream: opens empty; SetPickMode / hit path can push later.
      match schema_stream_begin(req_id, "WatchPicks", live=true) {
        Err(e) => Some(Err(e))
        Ok(r) => Some(Ok(r))
      }
    _ => None
  }
}

///|
fn native_clear_requests_exit_hole() -> Result[Bytes, String] {
  match native_serve_bind.panels {
    None => ()
    Some(p) => p.clear_requests("")
  }
  schema_stream_end_live("WatchRequests")
  native_void_exit_hole()
}

///|
fn native_debug_pause_exit_hole() -> Result[Bytes, String] {
  debug_pause(true)
  let _ = native_cdp("Debugger.pause", "{}")
  native_void_exit_hole()
}

///|
fn native_debug_resume_exit_hole() -> Result[Bytes, String] {
  debug_pause(false)
  let _ = native_cdp("Debugger.resume", "{}")
  native_void_exit_hole()
}

///|
fn native_debug_step_exit_hole(payload : Bytes) -> Result[Bytes, String] {
  let kind = match
    @rpc.schema_binary_decode_layout(debug_step_request(), payload) {
    Err(_) => "over"
    Ok(@rpc.SchemaBinaryValue::Rec(pairs)) =>
      match @rpc.schema_binary_rec_get(pairs, 3641958979U) {
        Some(@rpc.SchemaBinaryValue::Str(s)) => s
        _ => "over"
      }
    Ok(_) => "over"
  }
  debug_step()
  let cdp_method = match kind {
    "into" => "Debugger.stepInto"
    "out" => "Debugger.stepOut"
    _ => "Debugger.stepOver"
  }
  let _ = native_cdp(cdp_method, "{}")
  native_void_exit_hole()
}

///|
fn native_encode_tree_kind(k : TreeKindInfo) -> @rpc.SchemaBinaryValue {
  let pairs : Array[(UInt32, @rpc.SchemaBinaryValue)] = [
    (native_fid("kind"), @rpc.SchemaBinaryValue::Str(k.kind)),
    (native_fid("label"), @rpc.SchemaBinaryValue::Str(k.label)),
    (native_fid("source"), @rpc.SchemaBinaryValue::Str(k.source)),
    (native_fid("available"), @rpc.SchemaBinaryValue::Bool(k.available)),
    (native_fid("fields"), @rpc.SchemaBinaryValue::Arr([])),
  ]
  match k.reason {
    None => ()
    Some(r) =>
      pairs.push((native_fid("reason"), @rpc.SchemaBinaryValue::Str(r)))
  }
  @rpc.SchemaBinaryValue::Rec(pairs)
}

///|
fn native_list_tree_kinds_exit_hole() -> Result[Bytes, String] {
  let kinds = trees_kinds_for(true)
  let items : Array[@rpc.SchemaBinaryValue] = []
  let mut i = 0
  while i < kinds.length() {
    items.push(native_encode_tree_kind(kinds[i]))
    i = i + 1
  }
  // Guest Effect UI tree: advertised honestly from the bound provider
  // (`"no Effect UI root mounted"` when none is attached).
  let effect_ui_available = match native_serve_bind.effect_ui {
    Some(_) => true
    None => false
  }
  items.push(
    native_encode_tree_kind(trees_effect_ui_kind(available=effect_ui_available)),
  )
  let success = @rpc.SchemaBinaryValue::Rec([
    (native_fid("kinds"), @rpc.SchemaBinaryValue::Arr(items)),
  ])
  @rpc.schema_binary_encode_layout(
    trees_list_tree_kinds_exit(),
    @rpc.SchemaBinaryValue::ExitOk(success),
  )
}

///|
fn native_set_breakpoint_exit_hole(payload : Bytes) -> Result[Bytes, String] {
  let (url, line) = match
    @rpc.schema_binary_decode_layout(source_location(), payload) {
    Ok(@rpc.SchemaBinaryValue::Rec(pairs)) => {
      let u = match @rpc.schema_binary_rec_get(pairs, native_fid("url")) {
        Some(@rpc.SchemaBinaryValue::Str(s)) => s
        _ => ""
      }
      let ln = match @rpc.schema_binary_rec_get(pairs, native_fid("line")) {
        Some(@rpc.SchemaBinaryValue::Int(n)) => n
        _ => 0
      }
      (u, ln)
    }
    _ => ("", 0)
  }
  match native_serve_bind.cdp {
    None => ()
    Some(bus) => bus.set_auto_result("{\"breakpointId\":\"1:0:\{line}\"}")
  }
  let params = "{\"url\":\"\{url}\",\"lineNumber\":\{line}}"
  let _ = native_cdp("Debugger.setBreakpointByUrl", params)
  let success = @rpc.SchemaBinaryValue::Rec([
    (native_fid("breakpointId"), @rpc.SchemaBinaryValue::Str("1:0:\{line}")),
  ])
  @rpc.schema_binary_encode_layout(
    debugger_set_breakpoint_exit(),
    @rpc.SchemaBinaryValue::ExitOk(success),
  )
}

///|
fn native_set_conditional_breakpoint_exit_hole(
  payload : Bytes,
) -> Result[Bytes, String] {
  let (url, line, cond) = match
    @rpc.schema_binary_decode_layout(conditional_breakpoint_request(), payload) {
    Ok(@rpc.SchemaBinaryValue::Rec(pairs)) => {
      let u = match @rpc.schema_binary_rec_get(pairs, native_fid("url")) {
        Some(@rpc.SchemaBinaryValue::Str(s)) => s
        _ => ""
      }
      let ln = match @rpc.schema_binary_rec_get(pairs, native_fid("line")) {
        Some(@rpc.SchemaBinaryValue::Int(n)) => n
        _ => 0
      }
      let c = match @rpc.schema_binary_rec_get(pairs, native_fid("condition")) {
        Some(@rpc.SchemaBinaryValue::Str(s)) => s
        _ => ""
      }
      (u, ln, c)
    }
    _ => ("", 0, "")
  }
  match native_serve_bind.cdp {
    None => ()
    Some(bus) => bus.set_auto_result("{\"breakpointId\":\"1:0:\{line}\"}")
  }
  let params = "{\"url\":\"\{url}\",\"lineNumber\":\{line},\"condition\":\"\{cond}\"}"
  let _ = native_cdp("Debugger.setBreakpointByUrl", params)
  let success = @rpc.SchemaBinaryValue::Rec([
    (native_fid("breakpointId"), @rpc.SchemaBinaryValue::Str("1:0:\{line}")),
  ])
  @rpc.schema_binary_encode_layout(
    debugger_set_breakpoint_exit(),
    @rpc.SchemaBinaryValue::ExitOk(success),
  )
}

///|
fn native_remove_breakpoint_exit_hole(payload : Bytes) -> Result[Bytes, String] {
  let id = match
    @rpc.schema_binary_decode_layout(remove_breakpoint_request(), payload) {
    Ok(@rpc.SchemaBinaryValue::Rec(pairs)) =>
      match @rpc.schema_binary_rec_get(pairs, native_fid("breakpointId")) {
        Some(@rpc.SchemaBinaryValue::Str(s)) => s
        _ => ""
      }
    _ => ""
  }
  let _ = native_cdp(
    "Debugger.removeBreakpoint",
    "{\"breakpointId\":\"\{id}\"}",
  )
  native_void_exit_hole()
}

///|
fn native_set_pause_on_exceptions_exit_hole(
  payload : Bytes,
) -> Result[Bytes, String] {
  let mode = match
    @rpc.schema_binary_decode_layout(pause_on_exceptions_request(), payload) {
    Ok(@rpc.SchemaBinaryValue::Rec(pairs)) =>
      match @rpc.schema_binary_rec_get(pairs, native_fid("mode")) {
        Some(@rpc.SchemaBinaryValue::Str(s)) => s
        _ => "none"
      }
    _ => "none"
  }
  let _ = native_cdp("Debugger.setPauseOnExceptions", "{\"state\":\"\{mode}\"}")
  native_void_exit_hole()
}

///|
fn native_get_properties_exit_hole(payload : Bytes) -> Result[Bytes, String] {
  let oid = match
    @rpc.schema_binary_decode_layout(get_properties_request(), payload) {
    Ok(@rpc.SchemaBinaryValue::Rec(pairs)) =>
      match @rpc.schema_binary_rec_get(pairs, native_fid("objectId")) {
        Some(@rpc.SchemaBinaryValue::Str(s)) => s
        _ => ""
      }
    _ => ""
  }
  let _ = native_cdp(
    "Runtime.getProperties",
    "{\"objectId\":\"\{oid}\",\"ownProperties\":true}",
  )
  let success = @rpc.SchemaBinaryValue::Rec([
    (native_fid("properties"), @rpc.SchemaBinaryValue::Arr([])),
  ])
  @rpc.schema_binary_encode_layout(
    debugger_get_properties_exit(),
    @rpc.SchemaBinaryValue::ExitOk(success),
  )
}

///|
/// Dispatch native / trees unary tags. Returns None when not handled.
pub fn native_try_exit_hole(
  tag : String,
  payload : Bytes,
) -> Result[Bytes, String]? {
  match protocol_try_exit_hole(tag, payload) {
    Some(r) => return Some(r)
    None => ()
  }
  match tag {
    "ClearRequests" =>
      match native_clear_requests_exit_hole() {
        Err(e) => Some(Err(e))
        Ok(b) => Some(Ok(b))
      }
    "DebugPause" =>
      match native_debug_pause_exit_hole() {
        Err(e) => Some(Err(e))
        Ok(b) => Some(Ok(b))
      }
    "DebugResume" =>
      match native_debug_resume_exit_hole() {
        Err(e) => Some(Err(e))
        Ok(b) => Some(Ok(b))
      }
    "DebugStep" =>
      match native_debug_step_exit_hole(payload) {
        Err(e) => Some(Err(e))
        Ok(b) => Some(Ok(b))
      }
    "RemoveBreakpoint" =>
      match native_remove_breakpoint_exit_hole(payload) {
        Err(e) => Some(Err(e))
        Ok(b) => Some(Ok(b))
      }
    "SetPauseOnExceptions" =>
      match native_set_pause_on_exceptions_exit_hole(payload) {
        Err(e) => Some(Err(e))
        Ok(b) => Some(Ok(b))
      }
    "SetBreakpoint" =>
      match native_set_breakpoint_exit_hole(payload) {
        Err(e) => Some(Err(e))
        Ok(b) => Some(Ok(b))
      }
    "SetConditionalBreakpoint" =>
      match native_set_conditional_breakpoint_exit_hole(payload) {
        Err(e) => Some(Err(e))
        Ok(b) => Some(Ok(b))
      }
    "GetProperties" =>
      match native_get_properties_exit_hole(payload) {
        Err(e) => Some(Err(e))
        Ok(b) => Some(Ok(b))
      }
    "ListTreeKinds" =>
      match native_list_tree_kinds_exit_hole() {
        Err(e) => Some(Err(e))
        Ok(b) => Some(Ok(b))
      }
    _ => None
  }
}
