///|
/// Full RPC + DevTools smoke JSON for hermes-frame.
/// Pipe/WS core; this package appends DevTools flags.

///|
fn smoke_insert_before_handle(base : String, flags : String) -> String {
  match base.find("\"handle\":") {
    None => base + flags
    Some(at) => base[0:at].to_owned() + flags + base[at:].to_owned()
  }
}

///|
pub fn rpc_smoke_probe(
  ws_result : Result[String, String],
  connections : &@rpc.RpcConnections,
) -> Result[String, String] {
  let base = match @rpc.rpc_smoke_probe(ws_result, connections) {
    Err(e) => return Err(e)
    Ok(s) => s
  }
  let flags = StringBuilder()
  let devtools = match devtools_hello_layout_smoke() {
    Err(e) => return Err("devtoolsLayout: \{e}")
    Ok(s) => s
  }
  if devtools.find("\"devtoolsLayoutOk\":true") is None {
    return Err("devtoolsLayoutOk missing: \{devtools}")
  }
  flags.write_string("\"devtoolsLayoutOk\":true,")
  let product = match rpc_devtools_product_smoke() {
    Err(e) => return Err("devtoolsProduct: \{e}")
    Ok(s) => s
  }
  let product_flags = [
    "devtoolsHelloOk", "devtoolsHubOpenOk", "devtoolsAppOpenOk", "devtoolsRegistryOk",
    "devtoolsForwardOk", "productWakeOk", "devtoolsAgentOk",
  ]
  let mut pi = 0
  while pi < product_flags.length() {
    let key = product_flags[pi]
    if product.find("\"\{key}\":true") is None {
      return Err("\{key} missing: \{product}")
    }
    flags.write_string("\"\{key}\":true,")
    pi = pi + 1
  }
  let native = match rpc_devtools_native_smoke() {
    Err(e) => return Err("devtoolsNative: \{e}")
    Ok(s) => s
  }
  let native_flags = [
    "devtoolsNativeCapsOk", "devtoolsNativeIngestOk", "devtoolsScreenshotCapAbsentOk",
    "devtoolsNativeLayoutOk", "devtoolsScreenshotFakeCaptureOk", "devtoolsDebuggerCdpRoundTripOk",
    "devtoolsDebuggerIngestOk",
  ]
  let mut ni = 0
  while ni < native_flags.length() {
    let key = native_flags[ni]
    if native.find("\"\{key}\":true") is None {
      return Err("\{key} missing: \{native}")
    }
    flags.write_string("\"\{key}\":true,")
    ni = ni + 1
  }
  let trees = match rpc_devtools_trees_smoke() {
    Err(e) => return Err("devtoolsTrees: \{e}")
    Ok(s) => s
  }
  let trees_flags = [
    "devtoolsTreesKindsNoSourceOk", "devtoolsTreesLayoutUnsupportedOk", "devtoolsTreesLayoutOk",
    "devtoolsTreesFixedSourceOk", "devtoolsTreesRenderRelayOk",
  ]
  let mut ti = 0
  while ti < trees_flags.length() {
    let key = trees_flags[ti]
    if trees.find("\"\{key}\":true") is None {
      return Err("\{key} missing: \{trees}")
    }
    flags.write_string("\"\{key}\":true,")
    ti = ti + 1
  }
  // Elements bind + Highlight clear round-trip (no NodeFrames → rect None).
  let overlay = MemoryInspectOverlay::new()
  bind_elements(overlay, MemoryNodeFrames::new())
  set_dbg_active(true)
  match
    elements_highlight_exit_hole(
      match
        @rpc.schema_binary_encode_layout(
          highlight_request(),
          @rpc.SchemaBinaryValue::Rec([
            (404624056U, @rpc.SchemaBinaryValue::Int(0)),
          ]),
        ) {
        Err(e) => return Err("elements encode: \{e}")
        Ok(b) => b
      },
    ) {
    Err(e) => return Err("elements Highlight: \{e}")
    Ok(_) => flags.write_string("\"devtoolsElementsHighlightOk\":true,")
  }
  unbind_elements()
  // Native unaries + streams + dbg CDP bridge
  let panels = NativePanels::new(true)
  let cdp = MemoryCdpBridge::new()
  cdp.seed_script("1", "file:///guest.js", "export const x = 1\n")
  let frames = FakeFrames::new()
  let _ = frames.present()
  bind_native_serve(panels, cdp~, frames~)
  match native_try_exit_hole("ClearRequests", Bytes::make(0, b'\x00')) {
    Some(Ok(_)) => flags.write_string("\"devtoolsNativeClearOk\":true,")
    Some(Err(e)) => return Err("ClearRequests: \{e}")
    None => return Err("ClearRequests not handled")
  }
  match native_try_exit_hole("DebugPause", Bytes::make(0, b'\x00')) {
    Some(Ok(_)) => flags.write_string("\"devtoolsNativePauseOk\":true,")
    Some(Err(e)) => return Err("DebugPause: \{e}")
    None => return Err("DebugPause not handled")
  }
  match native_try_exit_hole("ListTreeKinds", Bytes::make(0, b'\x00')) {
    Some(Ok(_)) => flags.write_string("\"devtoolsListTreeKindsOk\":true,")
    Some(Err(e)) => return Err("ListTreeKinds: \{e}")
    None => return Err("ListTreeKinds not handled")
  }
  // SetBreakpoint / GetProperties
  let bp_payload = match
    @rpc.schema_binary_encode_layout(
      source_location(),
      @rpc.SchemaBinaryValue::Rec([
        (native_fid("url"), @rpc.SchemaBinaryValue::Str("file:///guest.js")),
        (native_fid("line"), @rpc.SchemaBinaryValue::Int(1)),
      ]),
    ) {
    Err(e) => return Err("SetBreakpoint payload: \{e}")
    Ok(b) => b
  }
  match native_try_exit_hole("SetBreakpoint", bp_payload) {
    Some(Ok(_)) => flags.write_string("\"devtoolsSetBreakpointOk\":true,")
    Some(Err(e)) => return Err("SetBreakpoint: \{e}")
    None => return Err("SetBreakpoint not handled")
  }
  let props_payload = match
    @rpc.schema_binary_encode_layout(
      get_properties_request(),
      @rpc.SchemaBinaryValue::Rec([
        (native_fid("objectId"), @rpc.SchemaBinaryValue::Str("1")),
      ]),
    ) {
    Err(e) => return Err("GetProperties payload: \{e}")
    Ok(b) => b
  }
  match native_try_exit_hole("GetProperties", props_payload) {
    Some(Ok(_)) => flags.write_string("\"devtoolsGetPropertiesOk\":true,")
    Some(Err(e)) => return Err("GetProperties: \{e}")
    None => return Err("GetProperties not handled")
  }
  // dbg bridge: guest send → ingest; hub CDP → __dbgPoll inbox
  set_dbg_active(true)
  dbg_send(
    "{\"method\":\"Network.requestWillBeSent\",\"requestId\":\"r1\",\"url\":\"https://example.test/\",\"request\":{\"method\":\"GET\"}}",
  )
  if panels.entries_for("primary").length() < 1 {
    return Err("dbg_send did not ingest Network entry")
  }
  let polled = dbg_poll()
  if polled.length() == 0 {
    return Err("dbg_poll empty after native CDP")
  }
  flags.write_string("\"devtoolsDbgBridgeOk\":true,")
  let watch_payload = match
    @rpc.schema_binary_encode_layout(
      watch_history_request(),
      @rpc.SchemaBinaryValue::Rec([
        (1248952799U, @rpc.SchemaBinaryValue::Bool(true)),
      ]),
    ) {
    Err(e) => return Err("WatchHistory payload: \{e}")
    Ok(b) => b
  }
  fn expect_stream(tag : String, payload : Bytes) -> Result[Unit, String] {
    match
      native_try_stream_replies(@rpc.RpcRequestId::Number(7.0), tag, payload) {
      Some(Ok(replies)) =>
        if replies.length() >= 1 {
          Ok(())
        } else {
          Err("\{tag} empty replies")
        }
      Some(Err(e)) => Err("\{tag}: \{e}")
      None => Err("\{tag} not handled")
    }
  }
  match expect_stream("WatchRequests", watch_payload) {
    Err(e) => return Err(e)
    Ok(_) => flags.write_string("\"devtoolsWatchRequestsOk\":true,")
  }
  match expect_stream("WatchPerformance", watch_payload) {
    Err(e) => return Err(e)
    Ok(_) => flags.write_string("\"devtoolsWatchPerfOk\":true,")
  }
  match expect_stream("WatchTelemetry", watch_payload) {
    Err(e) => return Err(e)
    Ok(_) => flags.write_string("\"devtoolsWatchTelemetryOk\":true,")
  }
  match expect_stream("WatchDebugger", watch_payload) {
    Err(e) => return Err(e)
    Ok(_) => flags.write_string("\"devtoolsWatchDebuggerOk\":true,")
  }
  let capture_payload = match
    @rpc.schema_binary_encode_layout(
      screenshot_request(),
      @rpc.SchemaBinaryValue::Rec([
        (native_fid("format"), @rpc.SchemaBinaryValue::Str("rgba")),
        (native_fid("chunkSize"), @rpc.SchemaBinaryValue::Int(4)),
      ]),
    ) {
    Err(e) => return Err("Capture payload: \{e}")
    Ok(b) => b
  }
  match expect_stream("Capture", capture_payload) {
    Err(e) => return Err(e)
    Ok(_) => flags.write_string("\"devtoolsCaptureOk\":true,")
  }
  let src_payload = match
    @rpc.schema_binary_encode_layout(
      script_source_request(),
      @rpc.SchemaBinaryValue::Rec([
        (native_fid("scriptId"), @rpc.SchemaBinaryValue::Str("1")),
      ]),
    ) {
    Err(e) => return Err("GetScriptSource payload: \{e}")
    Ok(b) => b
  }
  match expect_stream("GetScriptSource", src_payload) {
    Err(e) => return Err(e)
    Ok(_) => flags.write_string("\"devtoolsGetScriptSourceOk\":true,")
  }
  // Seed a Core-shaped Memory tree for WatchTrees non-empty nodes.
  native_trees_publish(
    "primary",
    {
      frame: 1L,
      rows: [
        {
          id: 1L,
          parent_id: 0L,
          depth: 0,
          kind: "view",
          name: Some("root"),
          box_x: 0.0,
          box_y: 0.0,
          box_w: 100.0,
          box_h: 40.0,
        },
      ],
    },
    {
      frame: 1L,
      rows: [
        {
          id: 1L,
          parent_id: 0L,
          depth: 0,
          kind: "view",
          name: Some("root"),
          box_x: 0.0,
          box_y: 0.0,
          box_w: 100.0,
          box_h: 40.0,
        },
      ],
    },
  )
  let trees_layout_payload = match
    @rpc.schema_binary_encode_layout(
      watch_trees_request(),
      @rpc.SchemaBinaryValue::Rec([
        (native_fid("kind"), @rpc.SchemaBinaryValue::Str("layout")),
      ]),
    ) {
    Err(e) => return Err("WatchTrees layout payload: \{e}")
    Ok(b) => b
  }
  match expect_stream("WatchTrees", trees_layout_payload) {
    Err(e) => return Err(e)
    Ok(_) => flags.write_string("\"devtoolsWatchTreesOk\":true,")
  }
  // Live WatchRequests: Ack releases Exit after end_live (Clear already ended).
  match schema_stream_handle_ack(@rpc.RpcRequestId::Number(7.0)) {
    Err(e) => return Err("WatchRequests Ack: \{e}")
    Ok(_) => flags.write_string("\"devtoolsWatchAckOk\":true,")
  }
  match expect_stream("WatchTree", Bytes::make(0, b'\x00')) {
    Err(e) => return Err(e)
    Ok(_) => flags.write_string("\"devtoolsWatchTreeOk\":true,")
  }
  match expect_stream("WatchSessions", Bytes::make(0, b'\x00')) {
    Err(e) => return Err(e)
    Ok(_) => flags.write_string("\"devtoolsWatchSessionsOk\":true,")
  }
  match expect_stream("WatchApps", Bytes::make(0, b'\x00')) {
    Err(e) => return Err(e)
    Ok(_) => flags.write_string("\"devtoolsWatchAppsOk\":true,")
  }
  match native_try_exit_hole("Evaluate", Bytes::make(0, b'\x00')) {
    Some(Ok(_)) => flags.write_string("\"devtoolsEvaluateOk\":true,")
    Some(Err(e)) => return Err("Evaluate: \{e}")
    None => return Err("Evaluate not handled")
  }
  let _ = protocol_console_push("log", "hello protocol", source="console")
  let hist_payload = match
    @rpc.schema_binary_encode_layout(
      watch_history_request(),
      @rpc.SchemaBinaryValue::Rec([
        (1248952799U, @rpc.SchemaBinaryValue::Bool(true)),
      ]),
    ) {
    Err(e) => return Err("WatchMessages payload: \{e}")
    Ok(b) => b
  }
  match expect_stream("WatchMessages", hist_payload) {
    Err(e) => return Err(e)
    Ok(_) => flags.write_string("\"devtoolsWatchMessagesOk\":true,")
  }
  match expect_stream("WatchStats", Bytes::make(0, b'\x00')) {
    Err(e) => return Err(e)
    Ok(_) => flags.write_string("\"devtoolsWatchStatsOk\":true,")
  }
  match native_try_exit_hole("TapePause", Bytes::make(0, b'\x00')) {
    Some(Ok(_)) => flags.write_string("\"devtoolsTapePauseOk\":true,")
    Some(Err(e)) => return Err("TapePause: \{e}")
    None => return Err("TapePause not handled")
  }
  match native_try_exit_hole("DevStats", Bytes::make(0, b'\x00')) {
    Some(Ok(_)) => flags.write_string("\"devtoolsDevStatsOk\":true,")
    Some(Err(e)) => return Err("DevStats: \{e}")
    None => return Err("DevStats not handled")
  }
  match native_try_exit_hole("ClearMessages", Bytes::make(0, b'\x00')) {
    Some(Ok(_)) => flags.write_string("\"devtoolsClearMessagesOk\":true,")
    Some(Err(e)) => return Err("ClearMessages: \{e}")
    None => return Err("ClearMessages not handled")
  }
  debug_pause(false)
  set_dbg_active(false)
  unbind_native_serve()
  Ok(smoke_insert_before_handle(base, flags.to_string()))
}
