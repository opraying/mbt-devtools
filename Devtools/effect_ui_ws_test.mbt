///|
/// Native WS end-to-end for the guest `"effect-ui"` Trees kind: a bound
/// Effect UI provider is advertised by `ListTreeKinds` and served by
/// `WatchTrees(kind="effect-ui")` with redacted model attrs; without a
/// provider the kind stays honestly unavailable with an empty chunk.

///|
fn effect_ui_test_snapshots() -> Array[@devtools.EffectUiNodeSnapshot] {
  [
    {
      id: 1,
      parent_id: -1,
      depth: 0,
      path: "root",
      component: "CounterRoot",
      model_json: "{\"count\":2}",
      last_msg: "Increment",
      seq: 3,
      commands: 1,
      subscriptions: 0,
    },
    {
      id: 2,
      parent_id: 1,
      depth: 1,
      path: "root/Row",
      component: "Row",
      model_json: "{\"api_key\":\"secret123\"}",
      last_msg: "Mounted",
      seq: 1,
      commands: 0,
      subscriptions: 2,
    },
  ]
}

///|
fn decode_tree_kind_available(replies : Array[@rpc.RpcWireMessage]) -> Bool? {
  match replies[0] {
    @rpc.RpcWireMessage::Exit(_, hole) =>
      match
        @rpc.schema_binary_decode_layout(
          @devtools.trees_list_tree_kinds_exit(),
          hole,
        ) {
        Ok(@rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Rec(pairs))) =>
          match
            @rpc.schema_binary_rec_get(pairs, @devtools.native_fid("kinds")) {
            Some(@rpc.SchemaBinaryValue::Arr(kinds)) => {
              let mut found : Bool? = None
              for k in kinds {
                match k {
                  @rpc.SchemaBinaryValue::Rec(kp) =>
                    match
                      @rpc.schema_binary_rec_get(
                        kp,
                        @devtools.native_fid("kind"),
                      ) {
                      Some(@rpc.SchemaBinaryValue::Str("effect-ui")) =>
                        match
                          @rpc.schema_binary_rec_get(
                            kp,
                            @devtools.native_fid("available"),
                          ) {
                          Some(@rpc.SchemaBinaryValue::Bool(b)) =>
                            found = Some(b)
                          _ => ()
                        }
                      _ => ()
                    }
                  _ => ()
                }
              }
              found
            }
            _ => None
          }
        _ => None
      }
    _ => None
  }
}

///|
test "effect-ui kind advertised and served over WS when provider bound, unavailable without" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=640.0,
    viewport_h=480.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())
  let stack = kernel.create_node(VStack)
  kernel.insert_before(kernel.root_id(), stack)
  kernel.flush()

  let empty_payload = @rpc.schema_binary_encode_layout(
    @rpc.SchemaBinaryLayout::Undefined,
    @rpc.SchemaBinaryValue::Undefined,
  ).unwrap()

  // --- Bound provider: advertised available + served rows ---
  let agent = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.holt.effect-ui-ws",
    app_name="EffectUiWs",
    platform="headless",
    effect_ui=Some(effect_ui_test_snapshots),
  )
  agent.sync_frame(7L)
  assert_eq(agent.effect_ui_snapshots().length(), 2)
  let server = @devtools.WsDevtoolsServer::bind(agent, port=0).unwrap()
  let client = @devtools.WsDevtoolsClient::connect(
    port=server.local_port(),
    path="/devtools",
  ).unwrap()
  let mut connected = false
  let mut spins = 0
  while !connected && spins < 200 {
    spins = spins + 1
    let _ = server.poll()
    connected = client.poll_connect().unwrap()
  }
  assert_true(connected)

  let kinds_replies = ws_call_until_exit(
    server, client, "eff-1", "ListTreeKinds", empty_payload,
  ).unwrap()
  assert_eq(decode_tree_kind_available(kinds_replies), Some(true))

  let watch_payload = @rpc.schema_binary_encode_layout(
    @devtools.watch_trees_request(),
    @rpc.SchemaBinaryValue::Rec([
      (@devtools.native_fid("kind"), @rpc.SchemaBinaryValue::Str("effect-ui")),
    ]),
  ).unwrap()
  let tree_replies = ws_call_until_exit(
    server, client, "eff-2", "WatchTrees", watch_payload,
  ).unwrap()
  assert_true(tree_replies.length() >= 2)
  let mut saw_root = false
  let mut saw_row = false
  let mut saw_increment = false
  let mut leaked_secret = false
  match tree_replies[0] {
    @rpc.RpcWireMessage::Chunk(_, chunk_bytes) =>
      match
        @rpc.schema_binary_decode_layout(
          @devtools.trees_watch_trees_chunk(),
          chunk_bytes,
        ) {
        Ok(@rpc.SchemaBinaryValue::Arr(chunks)) =>
          for ch in chunks {
            match ch {
              @rpc.SchemaBinaryValue::Rec(pairs) => {
                match
                  @rpc.schema_binary_rec_get(
                    pairs,
                    @devtools.native_fid("kind"),
                  ) {
                  Some(@rpc.SchemaBinaryValue::Str(k)) =>
                    assert_eq(k, "effect-ui")
                  _ => fail("expected effect-ui chunk kind")
                }
                match
                  @rpc.schema_binary_rec_get(
                    pairs,
                    @devtools.native_fid("frame"),
                  ) {
                  Some(@rpc.SchemaBinaryValue::Int(f)) => assert_eq(f, 7)
                  _ => fail("expected effect-ui chunk frame from sync_frame")
                }
                match
                  @rpc.schema_binary_rec_get(
                    pairs,
                    @devtools.native_fid("nodes"),
                  ) {
                  Some(@rpc.SchemaBinaryValue::Arr(nodes)) =>
                    assert_eq(nodes.length(), 2)
                  _ => fail("expected effect-ui nodes array")
                }
                match
                  @rpc.schema_binary_rec_get(
                    pairs,
                    @devtools.native_fid("nodes"),
                  ) {
                  Some(@rpc.SchemaBinaryValue::Arr(nodes)) =>
                    for node in nodes {
                      match node {
                        @rpc.SchemaBinaryValue::Rec(np) => {
                          let mut name = ""
                          match
                            @rpc.schema_binary_rec_get(
                              np,
                              @devtools.native_fid("name"),
                            ) {
                            Some(@rpc.SchemaBinaryValue::Str(s)) => name = s
                            _ => ()
                          }
                          if name == "root" {
                            saw_root = true
                          }
                          if name == "root/Row" {
                            saw_row = true
                          }
                          match
                            @rpc.schema_binary_rec_get(
                              np,
                              @devtools.native_fid("attrs"),
                            ) {
                            Some(@rpc.SchemaBinaryValue::Arr(attrs)) =>
                              for a in attrs {
                                match a {
                                  @rpc.SchemaBinaryValue::Rec(ap) =>
                                    match
                                      @rpc.schema_binary_rec_get(
                                        ap,
                                        @devtools.native_fid("value"),
                                      ) {
                                      Some(
                                        @rpc.SchemaBinaryValue::Variant(
                                          _,
                                          @rpc.SchemaBinaryValue::Str(v),
                                        ),
                                      ) => {
                                        if v == "Increment" {
                                          saw_increment = true
                                        }
                                        if v.contains("secret123") {
                                          leaked_secret = true
                                        }
                                      }
                                      _ => ()
                                    }
                                  _ => ()
                                }
                              }
                            _ => ()
                          }
                        }
                        _ => ()
                      }
                    }
                  _ => ()
                }
              }
              _ => ()
            }
          }
        _ => fail("failed to decode effect-ui WatchTrees chunk")
      }
    _ => fail("expected Chunk before Exit for effect-ui WatchTrees")
  }
  assert_true(saw_root)
  assert_true(saw_row)
  assert_true(saw_increment)
  assert_false(leaked_secret)
  agent.detach()

  // --- No provider: advertised unavailable + honest empty chunk ---
  let agent2 = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.holt.effect-ui-none",
    app_name="EffectUiNone",
    platform="headless",
  )
  agent2.sync_frame(9L)
  let server2 = @devtools.WsDevtoolsServer::bind(agent2, port=0).unwrap()
  let client2 = @devtools.WsDevtoolsClient::connect(
    port=server2.local_port(),
    path="/devtools",
  ).unwrap()
  let mut connected2 = false
  let mut spins2 = 0
  while !connected2 && spins2 < 200 {
    spins2 = spins2 + 1
    let _ = server2.poll()
    connected2 = client2.poll_connect().unwrap()
  }
  assert_true(connected2)
  let kinds2 = ws_call_until_exit(
    server2, client2, "eff-3", "ListTreeKinds", empty_payload,
  ).unwrap()
  assert_eq(decode_tree_kind_available(kinds2), Some(false))

  let tree2 = ws_call_until_exit(
    server2, client2, "eff-4", "WatchTrees", watch_payload,
  ).unwrap()
  match tree2[0] {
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
                    @devtools.native_fid("total"),
                  ) {
                  Some(@rpc.SchemaBinaryValue::Int(t)) => assert_eq(t, 0)
                  _ => fail("expected empty effect-ui chunk without provider")
                }
              _ => ()
            }
          }
        _ => fail("failed to decode empty effect-ui chunk")
      }
    _ => fail("expected Chunk for effect-ui without provider")
  }
  agent2.detach()
}

///|
fn effect_ui_ext_call_text(
  server : @devtools.WsDevtoolsServer[Int32],
  client : @devtools.WsDevtoolsClient,
  req_id : String,
  tag : String,
  json_body : String,
) -> String {
  let payload = @rpc.schema_binary_encode_layout(
    @devtools.diagnostics_query_request(),
    @rpc.SchemaBinaryValue::Str(json_body),
  ).unwrap()
  let replies = ws_call_until_exit(server, client, req_id, tag, payload).unwrap()
  match replies[0] {
    @rpc.RpcWireMessage::Exit(_, hole) =>
      match
        @rpc.schema_binary_decode_layout(
          @devtools.diagnostics_snapshot_exit(),
          hole,
        ) {
        Ok(@rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Str(s))) => s
        _ => ""
      }
    _ => ""
  }
}

///|
test "GetEffectUiEntries and EffectUiTimeTravel over WS" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=640.0,
    viewport_h=480.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())
  let stack = kernel.create_node(VStack)
  kernel.insert_before(kernel.root_id(), stack)
  kernel.flush()

  let restored_seq : Ref[Int32] = Ref(-1)
  let agent = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.holt.effect-ui-entries",
    app_name="EffectUiEntries",
    platform="headless",
    effect_ui_entries=Some(fn() {
      [
        {
          seq: 763,
          path: "root/Kit[]",
          kind: "msg",
          detail: "Ticked",
          model_json: "{\"step\":71}",
        },
        {
          seq: 766,
          path: "root/Tabs[Tabs]",
          kind: "msg",
          detail: "ChangedValue",
          model_json: "{\"tab\":\"spec\"}",
        },
        {
          seq: 768,
          path: "root/Kit[]",
          kind: "msg",
          detail: "Ticked",
          model_json: "{\"api_key\":\"secret123\",\"step\":72}",
        },
      ]
    }),
    effect_ui_restore=Some(fn(seq) {
      restored_seq.val = seq
      seq == 768
    }),
  )
  agent.sync_frame(3L)
  let server = @devtools.WsDevtoolsServer::bind(agent, port=0).unwrap()
  let client = @devtools.WsDevtoolsClient::connect(
    port=server.local_port(),
    path="/devtools",
  ).unwrap()
  let mut connected = false
  let mut spins = 0
  while !connected && spins < 200 {
    spins = spins + 1
    let _ = server.poll()
    connected = client.poll_connect().unwrap()
  }
  assert_true(connected)

  let entries_s = effect_ui_ext_call_text(
    server, client, "eff-e1", "GetEffectUiEntries", "{}",
  )
  assert_true(entries_s.contains("\"total\":3"))
  assert_true(entries_s.contains("\"seq\":768"))
  assert_true(entries_s.contains("\"detail\":\"Ticked\""))
  // `model` is a JSON string field, so `step` appears backslash-escaped.
  assert_true(entries_s.contains("step"))
  assert_true(entries_s.contains("72"))
  assert_false(entries_s.contains("secret123"))

  let travel_s = effect_ui_ext_call_text(
    server, client, "eff-e2", "EffectUiTimeTravel", "{\"seq\":768}",
  )
  assert_true(travel_s.contains("\"ok\":true"))
  assert_eq(restored_seq.val, 768)

  let travel_miss_s = effect_ui_ext_call_text(
    server, client, "eff-e3", "EffectUiTimeTravel", "{\"seq\":999}",
  )
  assert_true(travel_miss_s.contains("\"ok\":false"))

  agent.set_effect_ui_restore(None)
  let travel_none_s = effect_ui_ext_call_text(
    server, client, "eff-e4", "EffectUiTimeTravel", "{\"seq\":768}",
  )
  assert_true(travel_none_s.contains("\"ok\":false"))

  agent.set_effect_ui_entries_provider(None)
  let empty_s = effect_ui_ext_call_text(
    server, client, "eff-e5", "GetEffectUiEntries", "{}",
  )
  assert_true(empty_s.contains("\"total\":0"))

  agent.detach()
}

///|
test "effect_ui_entries_json serializes entries with redacted models" {
  let json = @devtools.effect_ui_entries_json([
    {
      seq: 5,
      path: "root",
      kind: "cmd",
      detail: "Tick",
      model_json: "{\"token\":\"abc\"}",
    },
  ])
  assert_true(json.contains("\"kind\":\"effect-ui-entries\""))
  assert_true(json.contains("\"seq\":5"))
  assert_false(json.contains("\"abc\""))
}
