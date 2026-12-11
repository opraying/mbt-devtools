///|
/// Tests for `[W2-P0-3]` secret redaction (`@reactive.Redacted`), expanded
/// `HostTesting` craft gates (`contrast_faults`, `unasked_frame_faults`,
/// `focus_visible_faults`), and `SizesSteadyAudit` over `UiHostDevtools` + `RpcPipes`.

///|
fn call_schema_stream(
  pipes : @rpc.RpcPipes,
  handle : Int32,
  req_id : String,
  tag : String,
  payload : Bytes,
) -> Result[Array[@rpc.RpcWireMessage], String] {
  let wire : @rpc.RpcWireMessage = @rpc.RpcWireMessage::Request({
    id: String(req_id),
    tag,
    payload,
    headers: [],
    is_notification: false,
    trace_id: None,
    span_id: None,
    sampled: None,
  })
  let frame = match wire.encode() {
    Err(e) => return Err("encode \{tag}: \{e}")
    Ok(b) => b
  }
  if !pipes.send(handle, frame) {
    return Err("send \{tag}: \{pipes.last_error()}")
  }
  let out : Array[@rpc.RpcWireMessage] = []
  let parser = @rpc.FrameParser::default()
  let mut steps = 0
  while steps < 32 {
    steps += 1
    match pipes.poll(handle, 0.0) {
      Data(bytes) => {
        let frames = match parser.feed(bytes) {
          Err(e) => return Err("feed \{tag}: \{e}")
          Ok(fs) => fs
        }
        for f in frames {
          match @rpc.RpcWireMessage::decode(f) {
            Err(e) => return Err("decode \{tag}: \{e}")
            Ok(msg) => {
              out.push(msg)
              match msg {
                @rpc.RpcWireMessage::Exit(_, _)
                | @rpc.RpcWireMessage::Defect(_) => return Ok(out)
                _ => ()
              }
            }
          }
        }
      }
      Empty => break
      Closed => return Err("closed \{tag}")
      Failed(e) => return Err("failed \{tag}: \{e}")
    }
  }
  Ok(out)
}

///|
fn call_diagnostics_rpc(
  pipes : @rpc.RpcPipes,
  hub_h : Int32,
  req_id : String,
  query_str : String,
) -> String {
  let payload = @rpc.schema_binary_encode_layout(
    @devtools.diagnostics_query_request(),
    @rpc.SchemaBinaryValue::Str(query_str),
  ).unwrap()
  let hole = encode_and_call_schema(
    pipes, hub_h, req_id, "Diagnostics", payload,
  ).unwrap()
  match
    @rpc.schema_binary_decode_layout(
      @devtools.diagnostics_snapshot_exit(),
      hole,
    ) {
    Ok(@rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Str(s))) => s
    _ => ""
  }
}

///|
test "Devtools secret redaction scrubs Diagnostics, ProtocolStats, WatchTrees, and EffectUI snapshots" {
  // 1) Pure helper checks
  assert_true(@devtools.is_sensitive_key("token"))
  assert_true(@devtools.is_sensitive_key("Authorization"))
  assert_true(@devtools.is_sensitive_key("x-api-key"))
  assert_true(@devtools.is_sensitive_key("user_PASSWORD"))
  assert_true(@devtools.is_sensitive_key("session_cookie"))
  assert_true(@devtools.is_sensitive_key("Bearer"))
  assert_true(@devtools.is_sensitive_key("credential"))
  assert_true(@devtools.is_sensitive_key("private_key"))
  assert_false(@devtools.is_sensitive_key("theme"))
  assert_false(@devtools.is_sensitive_key("node_count"))

  let scrubbed = @devtools.redact_sensitive_pairs([
    ("token", "tok_secret_aaa"),
    ("password", "pw_secret_bbb"),
    ("api_key", "key_secret_ccc"),
    ("authorization", "Bearer auth_secret_ddd"),
    ("cookie", "sid=cookie_secret_eee"),
    ("theme", "tokyo-night"),
  ])
  assert_eq(scrubbed[0].1, "[redacted]")
  assert_eq(scrubbed[1].1, "[redacted]")
  assert_eq(scrubbed[2].1, "[redacted]")
  assert_eq(scrubbed[3].1, "[redacted]")
  assert_eq(scrubbed[4].1, "[redacted]")
  assert_eq(scrubbed[5].1, "tokyo-night")

  // 2) EffectUI snapshot JSON redaction
  let eff_json = @devtools.effect_ui_tree_snapshot_json([
    {
      id: 1,
      parent_id: -1,
      depth: 0,
      path: "/auth",
      component: "AuthPanel",
      model_json: "{\"user\":\"alice\",\"token\":\"raw_eff_token\",\"api_key\":\"raw_eff_key\"}",
      last_msg: "Login",
      seq: 1,
      commands: 0,
      subscriptions: 0,
    },
  ])
  assert_false(eff_json.contains("raw_eff_token"))
  assert_false(eff_json.contains("raw_eff_key"))
  assert_true(eff_json.contains("alice"))
  assert_true(eff_json.contains("[redacted]"))

  // 3) Live UiHostDevtools + Diagnostics RPC + ProtocolStats + WatchTrees over RpcPipes
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=640.0,
    viewport_h=480.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())
  let root = kernel.create_node(VStack)
  kernel.set_class(root, "flex flex-col w-full h-full")
  let leaf = kernel.create_node(Label)
  kernel.set_prop(leaf, TestId("secret-holder"))
  kernel.set_prop(leaf, Text("Hello"))
  kernel.insert_before(kernel.root_id(), root)
  kernel.insert_before(root, leaf)
  kernel.flush()

  let agent = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.holt.redacted",
    app_name="RedactedApp",
    platform="headless",
    target="primary",
  )

  let diag = agent.diagnostics()
  diag.set_metric_entry("token", "raw_metric_tok")
  diag.set_metric_entry("fps", "60")
  diag.record_journal_entry("password", "raw_journal_pw")
  diag.record_journal_entry("authorization", "Bearer raw_journal_auth")
  diag.record_journal_entry("route", "/home")
  diag.set_config_entry("api_key", "raw_cfg_apikey")
  diag.set_config_entry("cookie", "raw_cfg_cookie")
  diag.set_config_entry("env", "staging")

  @devtools.protocol_stats_set_entry("token", "raw_stats_token")
  @devtools.protocol_stats_set_entry("safe.label", "ok-label")

  agent.set_node_attrs(leaf, [
    ("token", "raw_tree_token"),
    ("password", "raw_tree_pw"),
    ("api_key", "raw_tree_apikey"),
    ("authorization", "Bearer raw_tree_auth"),
    ("cookie", "sid=raw_tree_cookie"),
    ("role", "status"),
  ])
  agent.sync_frame(1L)

  let hub_h = agent.pipes().open(@devtools.rpc_hub_endpoint).unwrap()
  let panel_h = agent.pipes().open(@devtools.rpc_panel_endpoint).unwrap()

  // Diagnostics RPC: ExportMetrics, HostJournal, RuntimeConfiguration
  let otlp_json = call_diagnostics_rpc(agent.pipes(), hub_h, "r-otlp", "otlp")
  assert_false(otlp_json.contains("raw_metric_tok"))
  assert_true(otlp_json.contains("[redacted]"))
  assert_true(otlp_json.contains("\"fps\":\"60\""))

  let host_json = call_diagnostics_rpc(agent.pipes(), hub_h, "r-host", "host")
  assert_false(host_json.contains("raw_journal_pw"))
  assert_false(host_json.contains("raw_journal_auth"))
  assert_true(host_json.contains("[redacted]"))
  assert_true(host_json.contains("/home"))

  let cfg_json = call_diagnostics_rpc(agent.pipes(), hub_h, "r-cfg", "runtime")
  assert_false(cfg_json.contains("raw_cfg_apikey"))
  assert_false(cfg_json.contains("raw_cfg_cookie"))
  assert_true(cfg_json.contains("[redacted]"))
  assert_true(cfg_json.contains("staging"))

  // ProtocolStats DevStats RPC
  let empty_payload = @rpc.schema_binary_encode_layout(
    @rpc.SchemaBinaryLayout::Undefined,
    @rpc.SchemaBinaryValue::Undefined,
  ).unwrap()
  let stats_hole = encode_and_call_schema(
    agent.pipes(),
    hub_h,
    "r-stats",
    "DevStats",
    empty_payload,
  ).unwrap()
  let mut saw_redacted_stat = false
  let mut saw_safe_stat = false
  match
    @rpc.schema_binary_decode_layout(
      @devtools.stats_dev_stats_exit(),
      stats_hole,
    ) {
    Ok(@rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Rec(pairs))) =>
      match @rpc.schema_binary_rec_get(pairs, @devtools.native_fid("entries")) {
        Some(@rpc.SchemaBinaryValue::Arr(entries)) =>
          for e in entries {
            match e {
              @rpc.SchemaBinaryValue::Rec(ep) =>
                match
                  (
                    @rpc.schema_binary_rec_get(ep, @devtools.native_fid("key")),
                    @rpc.schema_binary_rec_get(
                      ep,
                      @devtools.native_fid("value"),
                    ),
                  ) {
                  (
                    Some(@rpc.SchemaBinaryValue::Str(k)),
                    Some(@rpc.SchemaBinaryValue::Str(v)),
                  ) => {
                    assert_false(v.contains("raw_stats_token"))
                    if k == "token" && v == "[redacted]" {
                      saw_redacted_stat = true
                    }
                    if k == "safe.label" && v == "ok-label" {
                      saw_safe_stat = true
                    }
                  }
                  _ => ()
                }
              _ => ()
            }
          }
        _ => fail("expected entries in DevStats")
      }
    _ => fail("expected ExitOk from DevStats")
  }
  assert_true(saw_redacted_stat)
  assert_true(saw_safe_stat)

  // WatchTrees RPC: node attrs redacted on wire
  let watch_payload = @rpc.schema_binary_encode_layout(
    @devtools.watch_trees_request(),
    @rpc.SchemaBinaryValue::Rec([
      (@devtools.native_fid("kind"), @rpc.SchemaBinaryValue::Str("layout")),
    ]),
  ).unwrap()
  let tree_msgs = call_schema_stream(
    agent.pipes(),
    panel_h,
    "r-trees",
    "WatchTrees",
    watch_payload,
  ).unwrap()
  let mut saw_leaf_attrs = 0
  let mut saw_role_status = false
  for msg in tree_msgs {
    match msg {
      @rpc.RpcWireMessage::Chunk(_, chunk_bytes) =>
        match
          @rpc.schema_binary_decode_layout(
            @devtools.trees_watch_trees_chunk(),
            chunk_bytes,
          ) {
          Ok(@rpc.SchemaBinaryValue::Arr(chunks)) =>
            for ch in chunks {
              match ch {
                @rpc.SchemaBinaryValue::Rec(pairs) =>
                  match
                    @rpc.schema_binary_rec_get(
                      pairs,
                      @devtools.native_fid("nodes"),
                    ) {
                    Some(@rpc.SchemaBinaryValue::Arr(nodes)) =>
                      for node in nodes {
                        match node {
                          @rpc.SchemaBinaryValue::Rec(np) =>
                            match
                              @rpc.schema_binary_rec_get(
                                np,
                                @devtools.native_fid("attrs"),
                              ) {
                              Some(@rpc.SchemaBinaryValue::Arr(attrs)) =>
                                for a in attrs {
                                  match a {
                                    @rpc.SchemaBinaryValue::Rec(ap) => {
                                      let k = match
                                        @rpc.schema_binary_rec_get(
                                          ap,
                                          @devtools.native_fid("name"),
                                        ) {
                                        Some(@rpc.SchemaBinaryValue::Str(s)) =>
                                          s
                                        _ => ""
                                      }
                                      let v = match
                                        @rpc.schema_binary_rec_get(
                                          ap,
                                          @devtools.native_fid("value"),
                                        ) {
                                        Some(
                                          @rpc.SchemaBinaryValue::Variant(
                                            2,
                                            @rpc.SchemaBinaryValue::Str(s),
                                          ),
                                        )
                                        | Some(@rpc.SchemaBinaryValue::Str(s)) =>
                                          s
                                        _ => ""
                                      }
                                      assert_false(v.contains("raw_tree_"))
                                      if k == "role" && v == "status" {
                                        saw_role_status = true
                                      }
                                      if k == "token" ||
                                        k == "password" ||
                                        k == "api_key" ||
                                        k == "authorization" ||
                                        k == "cookie" {
                                        assert_eq(v, "[redacted]")
                                        saw_leaf_attrs += 1
                                      }
                                    }
                                    _ => ()
                                  }
                                }
                              _ => ()
                            }
                          _ => ()
                        }
                      }
                    _ => ()
                  }
                _ => ()
              }
            }
          _ => fail("failed to decode WatchTrees chunk")
        }
      _ => ()
    }
  }
  assert_eq(saw_leaf_attrs, 5)
  assert_true(saw_role_status)

  agent.detach()
  kernel.dispose()
}

///|
test "UiHostDevtools surfaces contrast_faults, unasked_frame_faults, focus_visible_faults, and SizesSteadyAudit over RpcPipes" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=320.0,
    viewport_h=240.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())

  kernel.begin_batch()
  let root = kernel.create_node(VStack)
  kernel.set_class(root, "flex flex-col w-[320px] h-[240px] bg-white p-2 gap-2")

  // Deliberately low-contrast text (gray-200 on white)
  let low_lbl = kernel.create_node(Label)
  kernel.set_prop(low_lbl, TestId("low-contrast-lbl"))
  kernel.set_prop(low_lbl, Text("Faint Label"))
  kernel.set_class(low_lbl, "text-gray-200 bg-white w-[160px] h-[24px]")

  // Focusable button clipped outside an overflow-hidden ancestor
  let clip_box = kernel.create_node(VStack)
  kernel.set_class(
    clip_box, "flex flex-col w-[120px] h-[24px] overflow-hidden shrink-0",
  )
  let spacer = kernel.create_node(VStack)
  kernel.set_class(spacer, "h-[48px] shrink-0")
  let off_btn = kernel.create_node(Button)
  kernel.set_prop(off_btn, TestId("offscreen-focus-btn"))
  kernel.set_prop(off_btn, Title("Hidden Focus"))
  kernel.set_class(off_btn, "w-[80px] h-[24px] shrink-0")
  kernel.set_event_listener(off_btn, has_events=true, Some(fn(_ev) { () }))

  // Moving/jumping box for SizesSteadyAudit
  let steady_box = kernel.create_node(VStack)
  kernel.set_prop(steady_box, TestId("steady-box"))
  kernel.set_class(steady_box, "w-[100px] h-[24px] bg-blue-500")

  kernel.insert_before(kernel.root_id(), root)
  kernel.insert_before(root, low_lbl)
  kernel.insert_before(root, clip_box)
  kernel.insert_before(clip_box, spacer)
  kernel.insert_before(clip_box, off_btn)
  kernel.insert_before(root, steady_box)
  kernel.end_batch()

  // Focus the clipped offscreen button so focus_visible_faults catches it
  mock.focus(off_btn, true)

  let agent = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.holt.extended-audit",
    app_name="ExtendedAudit",
    platform="headless",
    target="primary",
  )

  // Extended craft audit catches contrast + focus_visible while unasked_faults == 0 at rest
  let ext = agent.run_extended_audit(
    min_contrast_ratio=3.0,
    highlight_first=true,
  )
  assert_true(ext.contrast_faults.length() >= 1)
  assert_true(ext.focus_visible_faults.length() >= 1)
  assert_eq(ext.unasked_faults.length(), 0)
  assert_true(ext.total_faults >= 2)
  assert_true(agent.telemetry().contrast_faults >= 1)
  assert_true(agent.telemetry().focus_visible_faults >= 1)

  // Cross-frame SizesSteadyAudit: frame 0 baseline, frame 1 stable (0 faults),
  // frame 2 sudden +60px height jump -> Jump fault detected!
  let s0 = agent.check_sizes_steady(t_ms=0.0, input_active=false)
  assert_eq(s0.total_faults, 0)
  let s1 = agent.check_sizes_steady(t_ms=16.6667, input_active=false)
  assert_eq(s1.total_faults, 0)

  kernel.set_class(steady_box, "w-[100px] h-[84px] bg-blue-500")
  kernel.flush()
  let s2 = agent.check_sizes_steady(t_ms=33.3334, input_active=false)
  assert_true(s2.latest_step_faults >= 1)
  assert_true(s2.jump_faults >= 1)
  assert_true(agent.sizes_steady_summary().total_faults >= 1)
  assert_true(agent.telemetry().sizes_steady_faults >= 1)

  // Verify Diagnostics RPC reports extended craft gates + sizesSteadyFaults
  let hub_h = agent.pipes().open(@devtools.rpc_hub_endpoint).unwrap()
  let host_json = call_diagnostics_rpc(agent.pipes(), hub_h, "e-host", "host")
  assert_true(host_json.contains("\"contrastFaults\":["))
  assert_true(host_json.contains("low-contrast-lbl"))
  assert_true(host_json.contains("\"focusVisibleFaults\":["))
  assert_true(host_json.contains("offscreen-focus-btn"))
  assert_true(host_json.contains("\"sizesSteadyFaults\":["))
  assert_true(host_json.contains("steady-box"))

  let otlp_json = call_diagnostics_rpc(agent.pipes(), hub_h, "e-otlp", "otlp")
  assert_true(otlp_json.contains("\"contrastFaults\":"))
  assert_true(otlp_json.contains("\"unaskedFaults\":"))
  assert_true(otlp_json.contains("\"focusVisibleFaults\":"))
  assert_true(otlp_json.contains("\"sizesSteadyFaults\":"))

  agent.detach()
  kernel.dispose()
}

///|
test "WatchTrees preserves non-zero (box_x, box_y) layout offsets and syncs class attributes" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=400.0,
    viewport_h=300.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())

  kernel.begin_batch()
  let root = kernel.create_node(VStack)
  kernel.set_prop(root, TestId("box-root"))
  kernel.set_class(root, "flex flex-col w-[400px] h-[300px] p-4 gap-3")

  let first = kernel.create_node(Label)
  kernel.set_prop(first, TestId("box-first"))
  kernel.set_prop(first, Text("First"))
  kernel.set_class(first, "w-[120px] h-[24px]")

  let second = kernel.create_node(Button)
  kernel.set_prop(second, TestId("box-second"))
  kernel.set_prop(second, Title("Second"))
  kernel.set_class(second, "w-[140px] h-[32px]")

  kernel.insert_before(kernel.root_id(), root)
  kernel.insert_before(root, first)
  kernel.insert_before(root, second)
  kernel.end_batch()

  let agent = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.holt.box-coords",
    app_name="BoxCoords",
    platform="headless",
    target="primary",
  )
  agent.sync_frame(1L)

  let panel_h = agent.pipes().open(@devtools.rpc_panel_endpoint).unwrap()
  let watch_payload = @rpc.schema_binary_encode_layout(
    @devtools.watch_trees_request(),
    @rpc.SchemaBinaryValue::Rec([
      (@devtools.native_fid("kind"), @rpc.SchemaBinaryValue::Str("layout")),
    ]),
  ).unwrap()
  let tree_msgs = call_schema_stream(
    agent.pipes(),
    panel_h,
    "box-trees",
    "WatchTrees",
    watch_payload,
  ).unwrap()

  let mut saw_nonzero_second = false
  let mut saw_second_class = false
  for msg in tree_msgs {
    if msg is @rpc.RpcWireMessage::Chunk(_, chunk_bytes) {
      match
        @rpc.schema_binary_decode_layout(
          @devtools.trees_watch_trees_chunk(),
          chunk_bytes,
        ) {
        Ok(@rpc.SchemaBinaryValue::Arr(chunks)) =>
          for ch in chunks {
            if ch is @rpc.SchemaBinaryValue::Rec(pairs) {
              match
                @rpc.schema_binary_rec_get(pairs, @devtools.native_fid("nodes")) {
                Some(@rpc.SchemaBinaryValue::Arr(nodes)) =>
                  for node in nodes {
                    if node is @rpc.SchemaBinaryValue::Rec(np) {
                      let name = match
                        @rpc.schema_binary_rec_get(
                          np,
                          @devtools.native_fid("name"),
                        ) {
                        Some(@rpc.SchemaBinaryValue::Str(s)) => s
                        _ => ""
                      }
                      if name == "box-second" {
                        match
                          @rpc.schema_binary_rec_get(
                            np,
                            @devtools.native_fid("box"),
                          ) {
                          Some(@rpc.SchemaBinaryValue::Rec(bp)) => {
                            let bx = match
                              @rpc.schema_binary_rec_get(
                                bp,
                                @devtools.native_fid("x"),
                              ) {
                              Some(@rpc.SchemaBinaryValue::Num(v)) => v
                              _ => 0.0
                            }
                            let by = match
                              @rpc.schema_binary_rec_get(
                                bp,
                                @devtools.native_fid("y"),
                              ) {
                              Some(@rpc.SchemaBinaryValue::Num(v)) => v
                              _ => 0.0
                            }
                            if bx > 0.0 && by > 0.0 {
                              saw_nonzero_second = true
                            }
                          }
                          _ => ()
                        }
                        match
                          @rpc.schema_binary_rec_get(
                            np,
                            @devtools.native_fid("attrs"),
                          ) {
                          Some(@rpc.SchemaBinaryValue::Arr(attrs)) =>
                            for a in attrs {
                              if a is @rpc.SchemaBinaryValue::Rec(ap) {
                                let k = match
                                  @rpc.schema_binary_rec_get(
                                    ap,
                                    @devtools.native_fid("name"),
                                  ) {
                                  Some(@rpc.SchemaBinaryValue::Str(s)) => s
                                  _ => ""
                                }
                                let v = match
                                  @rpc.schema_binary_rec_get(
                                    ap,
                                    @devtools.native_fid("value"),
                                  ) {
                                  Some(
                                    @rpc.SchemaBinaryValue::Variant(
                                      2,
                                      @rpc.SchemaBinaryValue::Str(s),
                                    ),
                                  )
                                  | Some(@rpc.SchemaBinaryValue::Str(s)) => s
                                  _ => ""
                                }
                                if k == "class" &&
                                  v.contains("w-[140px]") &&
                                  v.contains("h-[32px]") {
                                  saw_second_class = true
                                }
                              }
                            }
                          _ => ()
                        }
                      }
                    }
                  }
                _ => ()
              }
            }
          }
        _ => fail("failed to decode WatchTrees chunk")
      }
    }
  }
  assert_true(saw_nonzero_second)
  assert_true(saw_second_class)

  agent.detach()
  kernel.dispose()
}

///|
fn call_extended_json_rpc(
  pipes : @rpc.RpcPipes,
  handle : Int32,
  req_id : String,
  tag : String,
  json_body : String,
) -> String {
  let payload = @rpc.schema_binary_encode_layout(
    @devtools.diagnostics_query_request(),
    @rpc.SchemaBinaryValue::Str(json_body),
  ).unwrap()
  let hole = encode_and_call_schema(pipes, handle, req_id, tag, payload).unwrap()
  match
    @rpc.schema_binary_decode_layout(
      @devtools.diagnostics_snapshot_exit(),
      hole,
    ) {
    Ok(@rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Str(s))) => s
    _ => ""
  }
}

///|
test "WatchTrees preserves semantic node kinds, extracts text attrs, and serves RunCraftAudit/GetTelemetry/StepFrame/RemoteControl over RpcPipes" {
  let g = @reactive.Graph::new()
  g.enable_causal(capacity=32)
  let sig = g.signal(0)
  let mem = g.memo(fn() { sig.get() * 10 })
  assert_eq(mem.get(), 0)
  let wm = @fabric.WorkMeter::new(enabled=true)
  wm.begin_seg()
  wm.record_layout_frame(rebuilt=true, repainted=true)
  let _ = wm.end_seg()

  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=400.0,
    viewport_h=300.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())

  let clicks = Ref(0)
  let scrolls = Ref(0)

  kernel.begin_batch()
  let root = kernel.create_node(VStack)
  kernel.set_prop(root, TestId("sem-root"))
  kernel.set_class(root, "flex flex-col w-[400px] h-[300px] bg-white p-4 gap-2")

  let lbl = kernel.create_node(Label)
  kernel.set_prop(lbl, TestId("sem-label"))
  kernel.set_prop(lbl, Text("Hello Semantic Node"))
  kernel.set_class(lbl, "text-gray-200 bg-white w-[180px] h-[24px]")

  let btn = kernel.create_node(Button)
  kernel.set_prop(btn, TestId("sem-btn"))
  kernel.set_prop(btn, Title("Trigger"))
  kernel.set_class(btn, "w-[120px] h-[32px] bg-blue-600 text-white")
  kernel.set_event_listener(
    btn,
    has_events=true,
    Some(fn(ev) {
      if ev is Press {
        clicks.val = clicks.val + 1
        let _ = sig.set(clicks.val)
      }
    }),
  )

  let scroller = kernel.create_node(Scroll)
  kernel.set_prop(scroller, TestId("sem-scroll"))
  kernel.set_class(scroller, "w-[200px] h-[80px] shrink-0")
  kernel.set_event_listener(
    scroller,
    has_events=true,
    Some(fn(ev) { if ev is Scroll(_, _) { scrolls.val = scrolls.val + 1 } }),
  )

  kernel.insert_before(kernel.root_id(), root)
  kernel.insert_before(root, lbl)
  kernel.insert_before(root, btn)
  kernel.insert_before(root, scroller)
  kernel.end_batch()

  let agent = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.holt.sem-rpc",
    app_name="SemanticRpc",
    platform="headless",
    target="primary",
    graph=Some(g),
    causal=Some(g.causal_ring()),
    work_meter=Some(wm),
  )
  agent.sync_frame(1L)

  let panel_h = agent.pipes().open(@devtools.rpc_panel_endpoint).unwrap()
  let hub_h = agent.pipes().open(@devtools.rpc_hub_endpoint).unwrap()

  // 1) WatchTrees returns semantic kinds (root, vstack, label, button, scroll) and text attr!
  let watch_payload = @rpc.schema_binary_encode_layout(
    @devtools.watch_trees_request(),
    @rpc.SchemaBinaryValue::Rec([
      (@devtools.native_fid("kind"), @rpc.SchemaBinaryValue::Str("layout")),
    ]),
  ).unwrap()
  let tree_msgs = call_schema_stream(
    agent.pipes(),
    panel_h,
    "sem-trees",
    "WatchTrees",
    watch_payload,
  ).unwrap()
  let mut saw_vstack = false
  let mut saw_button = false
  let mut saw_label_text = false
  for msg in tree_msgs {
    if msg is @rpc.RpcWireMessage::Chunk(_, cb) {
      match
        @rpc.schema_binary_decode_layout(
          @devtools.trees_watch_trees_chunk(),
          cb,
        ) {
        Ok(@rpc.SchemaBinaryValue::Arr(chunks)) =>
          for ch in chunks {
            if ch is @rpc.SchemaBinaryValue::Rec(pairs) {
              match
                @rpc.schema_binary_rec_get(pairs, @devtools.native_fid("nodes")) {
                Some(@rpc.SchemaBinaryValue::Arr(nodes)) =>
                  for node in nodes {
                    if node is @rpc.SchemaBinaryValue::Rec(np) {
                      let knd = match
                        @rpc.schema_binary_rec_get(
                          np,
                          @devtools.native_fid("kind"),
                        ) {
                        Some(@rpc.SchemaBinaryValue::Str(s)) => s
                        _ => ""
                      }
                      assert_false(knd == "layout")
                      if knd == "vstack" {
                        saw_vstack = true
                      }
                      if knd == "button" {
                        saw_button = true
                      }
                      if knd == "label" {
                        match
                          @rpc.schema_binary_rec_get(
                            np,
                            @devtools.native_fid("attrs"),
                          ) {
                          Some(@rpc.SchemaBinaryValue::Arr(attrs)) =>
                            for a in attrs {
                              if a is @rpc.SchemaBinaryValue::Rec(ap) {
                                let ak = match
                                  @rpc.schema_binary_rec_get(
                                    ap,
                                    @devtools.native_fid("name"),
                                  ) {
                                  Some(@rpc.SchemaBinaryValue::Str(s)) => s
                                  _ => ""
                                }
                                let av = match
                                  @rpc.schema_binary_rec_get(
                                    ap,
                                    @devtools.native_fid("value"),
                                  ) {
                                  Some(
                                    @rpc.SchemaBinaryValue::Variant(
                                      2,
                                      @rpc.SchemaBinaryValue::Str(s),
                                    ),
                                  )
                                  | Some(@rpc.SchemaBinaryValue::Str(s)) => s
                                  _ => ""
                                }
                                if ak == "text" && av == "Hello Semantic Node" {
                                  saw_label_text = true
                                }
                              }
                            }
                          _ => ()
                        }
                      }
                    }
                  }
                _ => ()
              }
            }
          }
        _ => fail("failed to decode WatchTrees chunk")
      }
    }
  }
  assert_true(saw_vstack)
  assert_true(saw_button)
  assert_true(saw_label_text)

  // 2) RunCraftAudit RPC detects low-contrast label
  let audit_json = call_extended_json_rpc(
    agent.pipes(),
    hub_h,
    "sem-audit",
    "RunCraftAudit",
    "",
  )
  assert_true(audit_json.contains("\"contrast\":1"))
  assert_true(audit_json.contains("sem-label"))

  // 3) StepFrame RPC advances frames and updates layout/quiet counters
  let step_json = call_extended_json_rpc(
    agent.pipes(),
    hub_h,
    "sem-step",
    "StepFrame",
    "{\"frames\":2,\"dt_ms\":16.6667}",
  )
  assert_true(step_json.contains("\"frame\":3"))

  // 4) RemoteControl RPC: tape_start + click_node + scroll_node + tape_stop + tape_replay
  let ts_start = call_extended_json_rpc(
    agent.pipes(),
    hub_h,
    "rc-ts",
    "RemoteControl",
    "{\"action\":\"tape_start\"}",
  )
  assert_true(ts_start.contains("\"ok\":true"))

  let rc_click = call_extended_json_rpc(
    agent.pipes(),
    hub_h,
    "rc-click",
    "RemoteControl",
    "{\"action\":\"click_node\",\"node_id\":\{btn}}",
  )
  assert_true(rc_click.contains("\"ok\":true"))
  assert_eq(clicks.val, 1)

  let rc_scroll = call_extended_json_rpc(
    agent.pipes(),
    hub_h,
    "rc-scroll",
    "RemoteControl",
    "{\"action\":\"scroll_node\",\"node_id\":\{scroller},\"dx\":0,\"dy\":40}",
  )
  assert_true(rc_scroll.contains("\"ok\":true"))
  assert_eq(scrolls.val, 1)

  let ts_stop = call_extended_json_rpc(
    agent.pipes(),
    hub_h,
    "rc-stop",
    "RemoteControl",
    "{\"action\":\"tape_stop\"}",
  )
  assert_true(ts_stop.contains("\"tape_steps\":2"))

  let ts_replay = call_extended_json_rpc(
    agent.pipes(),
    hub_h,
    "rc-rep",
    "RemoteControl",
    "{\"action\":\"tape_replay\"}",
  )
  assert_true(ts_replay.contains("\"ok\":true"))
  assert_eq(clicks.val, 2)

  // 5) GetTelemetry RPC returns full telemetry + work_segments + causal_json
  let tel_json = call_extended_json_rpc(
    agent.pipes(),
    hub_h,
    "sem-tel",
    "GetTelemetry",
    "",
  )
  assert_true(tel_json.contains("\"work_segments\":"))
  assert_true(tel_json.contains("\"causal_json\":"))
  assert_true(tel_json.contains("\"layout_passes\":"))

  agent.detach()
  kernel.dispose()
}

///|
test "GetNodeStyles returns resolved Taffy box_model, computed styles, WCAG contrast, a11y, and RemoteControl set_class mutates live layout" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=480.0,
    viewport_h=320.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())

  kernel.begin_batch()
  let root = kernel.create_node(VStack)
  kernel.set_prop(root, TestId("style-root"))
  kernel.set_class(root, "flex flex-col w-[480px] h-[320px] bg-white p-4 gap-3")

  let btn = kernel.create_node(Button)
  kernel.set_prop(btn, TestId("style-btn"))
  kernel.set_prop(btn, Title("Inspect Me"))
  kernel.set_raw_prop(btn, "role", Str("button"))
  kernel.set_raw_prop(btn, "aria-label", Str("Inspect Style Button"))
  kernel.set_class(
    btn, "w-[120px] h-[32px] mt-2 px-3 py-1 bg-slate-900 text-white rounded-md border",
  )

  let sec = kernel.create_node(TextField)
  kernel.set_prop(sec, TestId("style-secret-tf"))
  kernel.set_prop(sec, Text("top_secret_pw_123"))
  kernel.set_prop(sec, CustomProp("secure", Bool(true)))
  kernel.set_class(sec, "w-[160px] h-[28px]")

  kernel.insert_before(kernel.root_id(), root)
  kernel.insert_before(root, btn)
  kernel.insert_before(root, sec)
  kernel.end_batch()

  let agent = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.holt.node-styles",
    app_name="NodeStylesApp",
    platform="headless",
    target="primary",
  )
  agent.sync_frame(1L)

  let hub_h = agent.pipes().open(@devtools.rpc_hub_endpoint).unwrap()

  // 1) Root node resolved box_model padding/gap + flex computed styles
  let root_styles_s = call_extended_json_rpc(
    agent.pipes(),
    hub_h,
    "ns-root",
    "GetNodeStyles",
    "{\"node_id\":\{root}}",
  )
  let root_json = @json.parse(root_styles_s)
  guard root_json is Object(ro) else { fail("expected root styles object") }
  assert_eq(ro.get("kind"), Some(Json::string("vstack")))
  guard ro.get("box_model") is Some(Object(rbm)) else {
    fail("expected root box_model")
  }
  assert_eq(rbm.get("padding_t"), Some(Json::number(16.0)))
  assert_eq(rbm.get("padding_l"), Some(Json::number(16.0)))
  assert_eq(rbm.get("gap"), Some(Json::number(12.0)))
  guard ro.get("computed") is Some(Object(rc)) else {
    fail("expected root computed")
  }
  assert_eq(rc.get("display"), Some(Json::string("Flex")))
  assert_eq(rc.get("flex_direction"), Some(Json::string("Column")))

  // 2) Button node: margin, padding, classes, computed colors, a11y + WCAG contrast
  let btn_styles_s = call_extended_json_rpc(
    agent.pipes(),
    hub_h,
    "ns-btn",
    "GetNodeStyles",
    "{\"node_id\":\{btn}}",
  )
  let btn_json = @json.parse(btn_styles_s)
  guard btn_json is Object(bo) else { fail("expected btn styles object") }
  assert_eq(bo.get("kind"), Some(Json::string("button")))
  assert_eq(bo.get("testid"), Some(Json::string("style-btn")))
  guard bo.get("box_model") is Some(Object(bbm)) else {
    fail("expected btn box_model")
  }
  assert_eq(bbm.get("w"), Some(Json::number(120.0)))
  assert_eq(bbm.get("h"), Some(Json::number(32.0)))
  assert_eq(bbm.get("margin_t"), Some(Json::number(8.0)))
  assert_eq(bbm.get("padding_l"), Some(Json::number(12.0)))
  assert_eq(bbm.get("padding_t"), Some(Json::number(4.0)))
  guard bo.get("classes") is Some(Array(cls)) else {
    fail("expected btn classes")
  }
  assert_true(cls.contains(Json::string("w-[120px]")))
  assert_true(cls.contains(Json::string("bg-slate-900")))
  guard bo.get("a11y") is Some(Object(ba)) else { fail("expected btn a11y") }
  assert_eq(ba.get("role"), Some(Json::string("button")))
  assert_eq(ba.get("aria_label"), Some(Json::string("Inspect Style Button")))
  assert_eq(ba.get("focusable"), Some(Json::boolean(true)))
  assert_eq(ba.get("pressable"), Some(Json::boolean(true)))
  match ba.get("wcag_contrast") {
    Some(Number(r, ..)) => assert_true(r > 10.0)
    _ => fail("expected high WCAG contrast ratio on white/slate-900 button")
  }

  // 3) Secure TextField auto-redacts text in GetNodeStyles
  let sec_styles_s = call_extended_json_rpc(
    agent.pipes(),
    hub_h,
    "ns-sec",
    "GetNodeStyles",
    "{\"node_id\":\{sec}}",
  )
  assert_false(sec_styles_s.contains("top_secret_pw_123"))
  assert_true(sec_styles_s.contains("[redacted]"))

  // 4) RemoteControl("set_class") updates node size & GetNodeStyles reflects new layout immediately
  let set_cls_s = call_extended_json_rpc(
    agent.pipes(),
    hub_h,
    "ns-set",
    "RemoteControl",
    "{\"action\":\"set_class\",\"node_id\":\{btn},\"text\":\"w-[220px] h-[64px] bg-blue-600 text-white\"}",
  )
  assert_true(set_cls_s.contains("\"ok\":true"))
  let updated_btn_s = call_extended_json_rpc(
    agent.pipes(),
    hub_h,
    "ns-btn2",
    "GetNodeStyles",
    "{\"node_id\":\{btn}}",
  )
  let updated_json = @json.parse(updated_btn_s)
  guard updated_json is Object(uo) else { fail("expected updated btn object") }
  guard uo.get("box_model") is Some(Object(ubm)) else {
    fail("expected updated btn box_model")
  }
  assert_eq(ubm.get("w"), Some(Json::number(220.0)))
  assert_eq(ubm.get("h"), Some(Json::number(64.0)))
  guard uo.get("classes") is Some(Array(ucls)) else {
    fail("expected updated btn classes")
  }
  assert_true(ucls.contains(Json::string("w-[220px]")))
  assert_true(ucls.contains(Json::string("bg-blue-600")))

  agent.detach()
  kernel.dispose()
}
