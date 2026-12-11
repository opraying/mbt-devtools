///|
/// RPC Phase B5/B6 — product `devtools.hub` / `devtools.app` Memory path +
/// wake→guest turn + in-process Hub Registry (ListApps) + AppDevtools Hello.
/// SchemaBinary holes use Effect Exit layouts (not Memory 1-byte exit).
/// Guest-turn wake latch (`@rpc.rpc_note_product_wake`).
/// Host backends (FrameSource, live trees, CDP) plug traits from host/*-host.

///|
/// Guest endpoint name of the hub Registry (`HUB_ENDPOINT`).
pub let rpc_hub_endpoint : String = "devtools.hub"

///|
/// Guest endpoint of the typed panel server (`PANEL_ENDPOINT`).
pub let rpc_panel_endpoint : String = "devtools.app"

///|
pub let rpc_session_header : String = "holt-session"

///|
pub let rpc_target_header : String = "holt-target"

///|
pub let rpc_devtools_protocol_version : Int32 = 1

///|
/// Wake latch: @rpc.rpc_note_product_wake / @rpc.rpc_product_wake_pending.

///|
/// One registered Memory app (Registry AppInfo subset).
pub(all) struct DevtoolsAppInfo {
  app_id : String
  app_name : String
  platform : String
  contract_fingerprint : String
  session_id : String
  capabilities : Array[String]
}

///|
/// In-process DevTools hub (Registry) — Memory stand-in for the host hub.
pub(all) struct DevtoolsHub {
  mut apps : Array[DevtoolsAppInfo]
  mut next_session : Int32
  /// Hello peer identity for AppDevtools conformance-shaped replies.
  mut hello_peer : String
  mut diagnostics : &Diagnostics?
  mut extended_handler : ((String, Bytes) -> Result[Bytes, String]?)?
}

///|
pub fn DevtoolsHub::new() -> DevtoolsHub {
  {
    apps: [],
    next_session: 1,
    hello_peer: "holt-devtools-hub/0.1.0",
    diagnostics: None,
    extended_handler: None,
  }
}

///|
pub fn DevtoolsHub::set_diagnostics(
  self : DevtoolsHub,
  diag : &Diagnostics?,
) -> Unit {
  self.diagnostics = diag
}

///|
pub fn DevtoolsHub::set_extended_handler(
  self : DevtoolsHub,
  handler : ((String, Bytes) -> Result[Bytes, String]?)?,
) -> Unit {
  self.extended_handler = handler
}

///|
/// Seed one fake app (conformance / Memory agent registration).
pub fn DevtoolsHub::register_app(
  self : DevtoolsHub,
  app_id : String,
  app_name : String,
  platform : String,
  contract_fingerprint : String,
  capabilities : Array[String],
) -> String {
  let sid = "s\{self.next_session}"
  self.next_session = self.next_session + 1
  self.apps.push({
    app_id,
    app_name,
    platform,
    contract_fingerprint,
    session_id: sid,
    capabilities,
  })
  sid
}

///|
fn devtools_app_info_layout() -> @rpc.SchemaBinaryLayout {
  // APP_INFO field ids — platform is plain String here.
  @rpc.SchemaBinaryLayout::Struct([
    { id: 691317607, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 709505714, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 1175939329, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 1508557503,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Array(@rpc.SchemaBinaryLayout::Str),
    },
    { id: 1765866786, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 2037008455, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2139599045, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 2839884955,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Struct([]),
    },
    { id: 3190137690, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
fn devtools_list_apps_response_layout() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 3551317645,
      optional: false,
      layout: Array(devtools_app_info_layout()),
    },
  ])
}

///|
fn devtools_list_apps_exit_layout() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    devtools_list_apps_response_layout(),
    @rpc.SchemaBinaryLayout::Never,
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
fn devtools_encode_app_info(app : DevtoolsAppInfo) -> @rpc.SchemaBinaryValue {
  let caps : Array[@rpc.SchemaBinaryValue] = []
  let mut i = 0
  while i < app.capabilities.length() {
    caps.push(Str(app.capabilities[i]))
    i = i + 1
  }
  @rpc.SchemaBinaryValue::Rec([
    (691317607, @rpc.SchemaBinaryValue::Int(rpc_devtools_protocol_version)),
    (709505714, @rpc.SchemaBinaryValue::Str(app.platform)),
    (1175939329, @rpc.SchemaBinaryValue::Str(app.app_id)),
    (1508557503, Arr(caps)),
    (2037008455, @rpc.SchemaBinaryValue::Str(app.app_name)),
    (2139599045, @rpc.SchemaBinaryValue::Str(app.contract_fingerprint)),
    (3190137690, @rpc.SchemaBinaryValue::Str(app.session_id)),
  ])
}

///|
fn DevtoolsHub::list_apps_exit_hole(
  self : DevtoolsHub,
) -> Result[Bytes, String] {
  let items : Array[@rpc.SchemaBinaryValue] = []
  let mut i = 0
  while i < self.apps.length() {
    items.push(devtools_encode_app_info(self.apps[i]))
    i = i + 1
  }
  let value = @rpc.SchemaBinaryValue::Rec([(3551317645, Arr(items))])
  @rpc.schema_binary_encode_layout(
    devtools_list_apps_exit_layout(),
    @rpc.SchemaBinaryValue::ExitOk(value),
  )
}

///|
/// Conformance-shaped Hello reply (platform headless, appName = "moon:" + peer).
fn DevtoolsHub::hello_exit_hole(
  _self : DevtoolsHub,
  payload : Bytes,
) -> Result[Bytes, String] {
  let req_layout = devtools_hello_request_layout()
  let decoded = match @rpc.schema_binary_decode_layout(req_layout, payload) {
    Err(e) => return Err("Hello payload: \{e}")
    Ok(v) => v
  }
  let peer = match decoded {
    @rpc.SchemaBinaryValue::Rec(pairs) =>
      match @rpc.schema_binary_rec_get(pairs, 3088387913) {
        Some(@rpc.SchemaBinaryValue::Str(s)) => s
        _ => "unknown"
      }
    _ => "unknown"
  }
  let caps = match decoded {
    @rpc.SchemaBinaryValue::Rec(pairs) =>
      match @rpc.schema_binary_rec_get(pairs, 1508557503) {
        Some(Arr(items)) => items
        _ => []
      }
    _ => []
  }
  let fp = match decoded {
    @rpc.SchemaBinaryValue::Rec(pairs) =>
      match @rpc.schema_binary_rec_get(pairs, 2139599045) {
        Some(@rpc.SchemaBinaryValue::Str(s)) => s
        _ => "0"
      }
    _ => "0"
  }
  let success = @rpc.SchemaBinaryValue::Rec([
    (691317607, @rpc.SchemaBinaryValue::Int(rpc_devtools_protocol_version)),
    (709505714, @rpc.SchemaBinaryValue::Str("headless")),
    (1175939329, @rpc.SchemaBinaryValue::Str("conformance")),
    (1508557503, Arr(caps)),
    (2037008455, @rpc.SchemaBinaryValue::Str("moon:\{peer}")),
    (2139599045, @rpc.SchemaBinaryValue::Str(fp)),
  ])
  @rpc.schema_binary_encode_layout(
    devtools_hello_exit_layout(),
    @rpc.SchemaBinaryValue::ExitOk(success),
  )
}

///|
/// @rpc.SchemaWireHandler — @rpc.RpcPipes SchemaServe dispatch.
pub impl @rpc.SchemaWireHandler for DevtoolsHub with fn handle_wire_frame(
  self,
  frame,
) {
  DevtoolsHub::dispatch_wire_frame(self, frame)
}

///|
/// Dispatch one SchemaBinary @rpc.RpcMessage frame for hub/agent tags.
fn DevtoolsHub::dispatch_wire_frame(
  self : DevtoolsHub,
  frame : Bytes,
) -> Result[Array[Bytes], String] {
  let msg = match @rpc.RpcWireMessage::decode(frame) {
    Err(e) => return Err("hub decode: \{e}")
    Ok(m) => m
  }
  match msg {
    @rpc.RpcWireMessage::Ping =>
      match (@rpc.RpcWireMessage::Pong : @rpc.RpcWireMessage).encode() {
        Err(e) => Err(e)
        Ok(b) => Ok([b])
      }
    @rpc.RpcWireMessage::Request(req) => {
      // Stream unaries that return Chunk* + Exit
      match native_try_stream_replies(req.id, req.tag, req.payload) {
        Some(Err(e)) => return Err(e)
        Some(Ok(replies)) => return Ok(replies)
        None => ()
      }
      let hole = match req.tag {
        "Hello" =>
          match self.hello_exit_hole(req.payload) {
            Err(e) => return Err(e)
            Ok(b) => b
          }
        "ListApps" =>
          match self.list_apps_exit_hole() {
            Err(e) => return Err(e)
            Ok(b) => b
          }
        "Highlight" =>
          match elements_highlight_exit_hole(req.payload) {
            Err(e) => return Err(e)
            Ok(b) => b
          }
        "SetPickMode" =>
          match elements_pick_mode_exit_hole(req.payload) {
            Err(e) => return Err(e)
            Ok(b) => b
          }
        "HitTest" =>
          match elements_hit_test_exit_hole(req.payload) {
            Err(e) => return Err(e)
            Ok(b) => b
          }
        "Diagnostics" =>
          match self.diagnostics_exit_hole(req.payload) {
            Err(e) => return Err(e)
            Ok(b) => b
          }
        _ => {
          let ext_reply = match self.extended_handler {
            Some(handler) => handler(req.tag, req.payload)
            None => None
          }
          match ext_reply {
            Some(Err(e)) => return Err(e)
            Some(Ok(b)) => b
            None =>
              match native_try_exit_hole(req.tag, req.payload) {
                Some(Err(e)) => return Err(e)
                Some(Ok(b)) => b
                None =>
                  // Unknown tag → Effect-shaped Fail exit.
                  match
                    @rpc.schema_binary_encode_layout(
                      @rpc.SchemaBinaryLayout::Exit(
                        @rpc.SchemaBinaryLayout::Undefined,
                        @rpc.SchemaBinaryLayout::Never,
                        @rpc.SchemaBinaryLayout::Json,
                      ),
                      @rpc.SchemaBinaryValue::ExitErr([
                        @rpc.SchemaBinaryCauseReason::Die(
                          @rpc.SchemaBinaryValue::Json(
                            "\"unknown tag \{req.tag}\"",
                          ),
                        ),
                      ]),
                    ) {
                    Err(e) => return Err(e)
                    Ok(b) => b
                  }
              }
          }
        }
      }
      let exit_msg : @rpc.RpcWireMessage = @rpc.RpcWireMessage::Exit(
        req.id,
        hole,
      )
      match exit_msg.encode() {
        Err(e) => Err(e)
        Ok(b) => Ok([b])
      }
    }
    @rpc.RpcWireMessage::Interrupt(rid) => schema_stream_interrupt(rid)
    @rpc.RpcWireMessage::Ack(rid) => schema_stream_handle_ack(rid)
    @rpc.RpcWireMessage::Chunk(_, _)
    | @rpc.RpcWireMessage::Exit(_, _)
    | @rpc.RpcWireMessage::Defect(_)
    | @rpc.RpcWireMessage::Pong
    | @rpc.RpcWireMessage::Eof => Ok([])
  }
}

///|
/// B4/B5: AppDevtools.Hello Memory round-trip over TransportConn with Effect Exit.
pub fn devtools_hello_roundtrip_smoke() -> Result[String, String] {
  let hub = DevtoolsHub::new()
  let (client_conn, server_conn) = @rpc.transport_in_process()
  let payload = match
    @rpc.schema_binary_encode_layout(
      devtools_hello_request_layout(),
      @rpc.SchemaBinaryValue::Rec([
        (691317607, @rpc.SchemaBinaryValue::Int(1)),
        (
          1508557503,
          @rpc.SchemaBinaryValue::Arr([
            @rpc.SchemaBinaryValue::Str("logs"),
            @rpc.SchemaBinaryValue::Str("eval"),
          ]),
        ),
        (2139599045, @rpc.SchemaBinaryValue::Str("deadbeef")),
        (3088387913, @rpc.SchemaBinaryValue::Str("moon-client")),
      ]),
    ) {
    Err(e) => return Err("hello rt payload: \{e}")
    Ok(b) => b
  }
  let req : @rpc.RpcWireMessage = @rpc.RpcWireMessage::Request({
    id: @rpc.RpcRequestId::Number(1.0),
    tag: "Hello",
    payload,
    headers: [],
    is_notification: false,
    trace_id: None,
    span_id: None,
    sampled: None,
  })
  let req_frame = match req.encode() {
    Err(e) => return Err("hello rt encode req: \{e}")
    Ok(b) => b
  }
  match client_conn.write_frames(req_frame) {
    Err(e) => return Err("hello rt write: \{e}")
    Ok(_) => ()
  }
  let chunk = match server_conn.poll_chunk() {
    Data(c) => c
    Empty => return Err("hello rt server empty")
    @rpc.Eof => return Err("hello rt server eof")
  }
  let parser = @rpc.FrameParser::default()
  let frames = match parser.feed(chunk) {
    Err(e) => return Err("hello rt parse: \{e}")
    Ok(fs) => fs
  }
  if frames.length() < 1 {
    return Err("hello rt no request frame")
  }
  let reply = match DevtoolsHub::dispatch_wire_frame(hub, frames[0]) {
    Err(e) => return Err(e)
    Ok(replies) => {
      if replies.length() < 1 {
        return Err("hello rt no reply")
      }
      replies[0]
    }
  }
  match server_conn.write_frames(reply) {
    Err(e) => return Err("hello rt reply write: \{e}")
    Ok(_) => ()
  }
  @rpc.rpc_note_product_wake()
  let out_chunk = match client_conn.poll_chunk() {
    Data(c) => c
    Empty => return Err("hello rt client empty")
    @rpc.Eof => return Err("hello rt client eof")
  }
  let out_parser = @rpc.FrameParser::default()
  let out_frames = match out_parser.feed(out_chunk) {
    Err(e) => return Err("hello rt out parse: \{e}")
    Ok(fs) => fs
  }
  if out_frames.length() < 1 {
    return Err("hello rt no exit frame")
  }
  match @rpc.RpcWireMessage::decode(out_frames[0]) {
    Err(e) => return Err("hello rt exit decode: \{e}")
    Ok(@rpc.RpcWireMessage::Exit(_, hole)) =>
      match
        @rpc.schema_binary_decode_layout(devtools_hello_exit_layout(), hole) {
        Err(e) => return Err("hello rt exit hole: \{e}")
        Ok(@rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Rec(pairs))) => {
          match @rpc.schema_binary_rec_get(pairs, 2037008455) {
            Some(@rpc.SchemaBinaryValue::Str("moon:moon-client")) => ()
            Some(@rpc.SchemaBinaryValue::Str(other)) =>
              return Err("hello rt appName \{other}")
            _ => return Err("hello rt appName missing")
          }
          match @rpc.schema_binary_rec_get(pairs, 709505714) {
            Some(@rpc.SchemaBinaryValue::Str("headless")) => ()
            _ => return Err("hello rt platform")
          }
          match @rpc.schema_binary_rec_get(pairs, 1175939329) {
            Some(@rpc.SchemaBinaryValue::Str("conformance")) => ()
            _ => return Err("hello rt appId")
          }
        }
        Ok(_) => return Err("hello rt expected ExitOk record")
      }
    Ok(_) => return Err("hello rt expected Exit")
  }
  if !@rpc.rpc_product_wake_pending() {
    return Err("hello rt wake not pending")
  }
  client_conn.close()
  server_conn.close()
  Ok("{\"devtoolsHelloOk\":true}")
}

///|
/// Forward table: holt-target → last Eval source echo (Memory panel attach).
pub(all) struct DevtoolsForward {
  mut targets : Map[String, String]
}

///|
pub fn DevtoolsForward::new() -> DevtoolsForward {
  { targets: Map([]), }
}

///|
pub fn DevtoolsForward::attach(
  self : DevtoolsForward,
  target : String,
  label : String,
) -> Unit {
  self.targets.set(target, label)
}

///|
/// Memory AppEval forward: header holt-target selects guest; echoes source.
pub fn DevtoolsForward::eval(
  self : DevtoolsForward,
  target : String,
  source : String,
) -> Result[String, String] {
  match self.targets.get(target) {
    None => Err("unknown-target \{target}")
    Some(label) => Ok("\{label}:\{source}")
  }
}

///|
/// Product endpoint + hub ListApps + forward + wake smoke.
pub fn rpc_devtools_product_smoke() -> Result[String, String] {
  @rpc.rpc_clear_product_wake()
  // --- Hello Effect round-trip (devtoolsHelloOk) ---
  let hello = match devtools_hello_roundtrip_smoke() {
    Err(e) => return Err(e)
    Ok(s) => s
  }
  if hello.find("\"devtoolsHelloOk\":true") is None {
    return Err("devtoolsHelloOk missing")
  }
  // --- Hub ListApps over TransportConn ---
  let hub = DevtoolsHub::new()
  let _ = hub.register_app("dev.holt.demo", "Demo", "macos", "abc", [
    "logs", "eval",
  ])
  let (cc, ss) = @rpc.transport_in_process()
  let list_req : @rpc.RpcWireMessage = @rpc.RpcWireMessage::Request({
    id: String("list-1"),
    tag: "ListApps",
    payload: match
      @rpc.schema_binary_encode_layout(
        @rpc.SchemaBinaryLayout::Undefined,
        @rpc.SchemaBinaryValue::Undefined,
      ) {
      Err(e) => return Err("list payload: \{e}")
      Ok(b) => b
    },
    headers: [],
    is_notification: false,
    trace_id: None,
    span_id: None,
    sampled: None,
  })
  let list_frame = match list_req.encode() {
    Err(e) => return Err(e)
    Ok(b) => b
  }
  match cc.write_frames(list_frame) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let schunk = match ss.poll_chunk() {
    Data(c) => c
    _ => return Err("list server chunk")
  }
  let sparser = @rpc.FrameParser::default()
  let sframes = match sparser.feed(schunk) {
    Err(e) => return Err(e)
    Ok(fs) => fs
  }
  let list_reply = match DevtoolsHub::dispatch_wire_frame(hub, sframes[0]) {
    Err(e) => return Err(e)
    Ok(replies) => {
      if replies.length() < 1 {
        return Err("list no reply")
      }
      replies[0]
    }
  }
  match ss.write_frames(list_reply) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  @rpc.rpc_note_product_wake()
  let lchunk = match cc.poll_chunk() {
    Data(c) => c
    _ => return Err("list client chunk")
  }
  let lparser = @rpc.FrameParser::default()
  let lframes = match lparser.feed(lchunk) {
    Err(e) => return Err(e)
    Ok(fs) => fs
  }
  match @rpc.RpcWireMessage::decode(lframes[0]) {
    Err(e) => return Err(e)
    Ok(@rpc.RpcWireMessage::Exit(_, hole)) =>
      match
        @rpc.schema_binary_decode_layout(devtools_list_apps_exit_layout(), hole) {
        Err(e) => return Err("list exit: \{e}")
        Ok(@rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Rec(pairs))) =>
          match @rpc.schema_binary_rec_get(pairs, 3551317645) {
            Some(Arr(apps)) =>
              if apps.length() < 1 {
                return Err("list apps empty")
              }
            _ => return Err("list apps field")
          }
        Ok(_) => return Err("list not ExitOk")
      }
    Ok(_) => return Err("list expected Exit")
  }
  cc.close()
  ss.close()
  // --- Named endpoints on @rpc.RpcPipes ---
  let pipes = guest_rpc_endpoints(true, 1)
  if !pipes.contains(rpc_hub_endpoint) {
    return Err("missing hub endpoint")
  }
  if !pipes.contains(rpc_panel_endpoint) {
    return Err("missing app endpoint")
  }
  let hub_h = match pipes.open(rpc_hub_endpoint) {
    Err(e) => return Err("open hub: \{e}")
    Ok(h) => h
  }
  let app_h = match pipes.open(rpc_panel_endpoint) {
    Err(e) => return Err("open app: \{e}")
    Ok(h) => h
  }
  // SchemaServe ListApps through pipes send/poll
  let wakes_before = pipes.wake_count()
  if !pipes.send(hub_h, list_frame) {
    return Err("pipes hub send failed")
  }
  match pipes.poll(hub_h, 0.0) {
    Data(bytes) => {
      let p = @rpc.FrameParser::default()
      let fs = match p.feed(bytes) {
        Err(e) => return Err("pipes poll parse: \{e}")
        Ok(f) => f
      }
      if fs.length() < 1 {
        return Err("pipes hub empty frames")
      }
      match @rpc.RpcWireMessage::decode(fs[0]) {
        Ok(@rpc.RpcWireMessage::Exit(_, _)) => ()
        Ok(_) => return Err("pipes hub expected Exit")
        Err(e) => return Err("pipes hub decode: \{e}")
      }
    }
    Empty => return Err("pipes hub poll empty")
    Closed => return Err("pipes hub poll closed")
    Failed(e) => return Err("pipes hub poll failed: \{e}")
  }
  if pipes.wake_count() <= wakes_before {
    return Err("product wake_count did not advance")
  }
  if !@rpc.rpc_product_wake_pending() {
    return Err("product wake pending clear")
  }
  let script = @rpc.rpc_take_product_wake_script()
  if script.find("wakeReaders") is None {
    return Err("wakeReaders script missing")
  }
  // --- Forward holt-target ---
  let fwd = DevtoolsForward::new()
  fwd.attach("1", "guest-a")
  let echoed = match fwd.eval("1", "1+1") {
    Err(e) => return Err(e)
    Ok(s) => s
  }
  if echoed != "guest-a:1+1" {
    return Err("forward echo \{echoed}")
  }
  match fwd.eval("99", "x") {
    Ok(_) => return Err("forward should deny unknown target")
    Err(e) =>
      if e.find("unknown-target") is None {
        return Err("forward err \{e}")
      }
  }
  match pipes.close(hub_h) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match pipes.close(app_h) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match pipes.close_all() {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  @rpc.rpc_clear_product_wake()
  Ok(
    "{\"devtoolsHelloOk\":true,\"devtoolsHubOpenOk\":true,\"devtoolsAppOpenOk\":true,\"devtoolsRegistryOk\":true,\"devtoolsForwardOk\":true,\"productWakeOk\":true,\"devtoolsAgentOk\":true}",
  )
}

///|
/// Mount product endpoints on fresh Memory pipes (`guest_endpoints` subset).
/// `hub`: register `devtools.hub` SchemaServe. `target != 0`: register
/// `devtools.app` attach endpoint (Memory echo panel).
pub fn guest_rpc_endpoints(hub : Bool, target : Int32) -> @rpc.RpcPipes {
  let pipes = @rpc.RpcPipes::new()
  pipes.set_wake()
  let state = DevtoolsHub::new()
  let _ = state.register_app(
    "dev.holt.memory",
    "MemoryAgent",
    "headless",
    "tip",
    ["logs", "eval", "tape"],
  )
  if hub {
    pipes.serve_schema(rpc_hub_endpoint, state)
  }
  if target != 0 {
    // Panel endpoint: SchemaServe with same hub handlers for Hello smoke;
    // real panel groups stay guest-served (forward attaches clients).
    pipes.serve_schema(rpc_panel_endpoint, DevtoolsHub::new())
  }
  pipes
}
