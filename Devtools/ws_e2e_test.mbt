///|
/// End-to-end native loopback TCP + RFC 6455 WebSocket + SchemaBinary DevTools RPC test.

///|
fn[Node] ws_call_until_exit(
  server : @devtools.WsDevtoolsServer[Node],
  client : @devtools.WsDevtoolsClient,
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
  match client.send_wire_frame(frame) {
    Err(e) => return Err("send \{tag}: \{e}")
    Ok(_) => ()
  }
  let replies : Array[@rpc.RpcWireMessage] = []
  let mut spins = 0
  while spins < 2000 {
    spins = spins + 1
    let _ = server.poll()
    let raw = match client.poll_wire_frames() {
      Err(e) => return Err("poll \{tag}: \{e}")
      Ok(fs) => fs
    }
    let mut i = 0
    let mut got_exit = false
    while i < raw.length() {
      match @rpc.RpcWireMessage::decode(raw[i]) {
        Err(e) => return Err("decode \{tag} reply: \{e}")
        Ok(m) => {
          replies.push(m)
          match m {
            @rpc.RpcWireMessage::Exit(_, _) => got_exit = true
            _ => ()
          }
        }
      }
      i = i + 1
    }
    if got_exit {
      return Ok(replies)
    }
  }
  Err("timeout waiting for Exit from \{tag}")
}

///|
test "ws_sha1 produces RFC 6455 Sec-WebSocket-Accept test vector" {
  let accept = @rpc.ws_accept_key("dGhlIHNhbXBsZSBub25jZQ==", @devtools.ws_sha1)
  assert_eq(accept, Ok("s3pPLMBiTxaQ9kYGzzhZRbK+xOo="))
}

///|
test "WsDevtoolsServer serves Hello, ListApps, WatchTrees, HitTest, Highlight over real loopback WS" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=640.0,
    viewport_h=480.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())
  let stack = kernel.create_node(VStack)
  let btn = kernel.create_node(Button)
  kernel.set_raw_prop(btn, "testid", Str("ws-submit-btn"))
  kernel.set_raw_prop(btn, "class", Str("w-32 h-16"))
  kernel.insert_before(stack, btn)
  kernel.insert_before(kernel.root_id(), stack)
  kernel.flush()

  let agent = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.holt.ws-e2e",
    app_name="WsE2E",
    platform="macos",
    contract_fingerprint="fp-ws",
    cdp_attached=true,
  )
  agent.sync_frame(42L)

  let server = @devtools.WsDevtoolsServer::bind(agent, port=0).unwrap()
  let port = server.local_port()
  assert_true(port > 0)

  let client = @devtools.WsDevtoolsClient::connect(port~, path="/registry").unwrap()
  let mut connected = false
  let mut spins = 0
  while !connected && spins < 200 {
    spins = spins + 1
    let _ = server.poll()
    connected = client.poll_connect().unwrap()
  }
  assert_true(connected)
  assert_eq(server.client_count(), 1)

  // 1. AppDevtools.Hello over TCP + WebSocket
  let hello_payload = @rpc.schema_binary_encode_layout(
    @devtools.hello_request(),
    @rpc.SchemaBinaryValue::Rec([
      (691317607U, @rpc.SchemaBinaryValue::Int(1)),
      (
        1508557503U,
        @rpc.SchemaBinaryValue::Arr([@rpc.SchemaBinaryValue::Str("elements")]),
      ),
      (2139599045U, @rpc.SchemaBinaryValue::Str("fp-ws")),
      (3088387913U, @rpc.SchemaBinaryValue::Str("ws-e2e-client")),
    ]),
  ).unwrap()
  let hello_replies = ws_call_until_exit(
    server, client, "ws-1", "Hello", hello_payload,
  ).unwrap()
  assert_eq(hello_replies.length(), 1)
  match hello_replies[0] {
    @rpc.RpcWireMessage::Exit(_, hole) =>
      match
        @rpc.schema_binary_decode_layout(
          @devtools.app_devtools_hello_exit(),
          hole,
        ) {
        Ok(@rpc.SchemaBinaryValue::ExitOk(_)) => ()
        _ => fail("expected ExitOk from Hello over WS")
      }
    _ => fail("expected Exit message for Hello")
  }

  // 2. Registry.ListApps over TCP + WebSocket
  let empty_payload = @rpc.schema_binary_encode_layout(
    @rpc.SchemaBinaryLayout::Undefined,
    @rpc.SchemaBinaryValue::Undefined,
  ).unwrap()
  let list_replies = ws_call_until_exit(
    server, client, "ws-2", "ListApps", empty_payload,
  ).unwrap()
  assert_eq(list_replies.length(), 1)
  match list_replies[0] {
    @rpc.RpcWireMessage::Exit(_, hole) =>
      match
        @rpc.schema_binary_decode_layout(
          @devtools.registry_list_apps_exit(),
          hole,
        ) {
        Ok(@rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Rec(pairs))) =>
          match
            @rpc.schema_binary_rec_get(pairs, @devtools.native_fid("apps")) {
            Some(@rpc.SchemaBinaryValue::Arr(apps)) =>
              assert_true(apps.length() >= 1)
            _ => fail("expected apps array in ListApps over WS")
          }
        _ => fail("expected ExitOk from ListApps over WS")
      }
    _ => fail("expected Exit message for ListApps")
  }

  // 3. Trees.WatchTrees layout snapshot over TCP + WebSocket
  let watch_payload = @rpc.schema_binary_encode_layout(
    @devtools.watch_trees_request(),
    @rpc.SchemaBinaryValue::Rec([
      (@devtools.native_fid("kind"), @rpc.SchemaBinaryValue::Str("layout")),
    ]),
  ).unwrap()
  let tree_replies = ws_call_until_exit(
    server, client, "ws-3", "WatchTrees", watch_payload,
  ).unwrap()
  assert_true(tree_replies.length() >= 2)
  let mut saw_submit_btn = false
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
                              @devtools.native_fid("name"),
                            ) {
                            Some(@rpc.SchemaBinaryValue::Str(s)) =>
                              if s == "ws-submit-btn" {
                                saw_submit_btn = true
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
        _ => fail("failed to decode WatchTrees chunk over WS")
      }
    _ => fail("expected Chunk before Exit for WatchTrees")
  }
  assert_true(saw_submit_btn)

  // 4. Elements.HitTest inside button frame over TCP + WebSocket
  let ht_payload = @rpc.schema_binary_encode_layout(
    @devtools.hit_test_request(),
    @rpc.SchemaBinaryValue::Rec([
      (4228665076U, @rpc.SchemaBinaryValue::Num(20.0)),
      (4245442695U, @rpc.SchemaBinaryValue::Num(10.0)),
    ]),
  ).unwrap()
  let ht_replies = ws_call_until_exit(
    server, client, "ws-4", "HitTest", ht_payload,
  ).unwrap()
  match ht_replies[0] {
    @rpc.RpcWireMessage::Exit(_, hole) =>
      match
        @rpc.schema_binary_decode_layout(
          @devtools.elements_hit_test_exit(),
          hole,
        ) {
        Ok(@rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Rec(pairs))) =>
          match @rpc.schema_binary_rec_get(pairs, 404624056U) {
            Some(@rpc.SchemaBinaryValue::Int(hit_id)) => assert_eq(hit_id, btn)
            _ => fail("expected hit_id in HitTest WS reply")
          }
        _ => fail("expected ExitOk from HitTest over WS")
      }
    _ => fail("expected Exit message for HitTest")
  }

  // 5. Elements.Highlight over TCP + WebSocket updates live overlay state
  let hl_payload = @rpc.schema_binary_encode_layout(
    @devtools.highlight_request(),
    @rpc.SchemaBinaryValue::Rec([(404624056U, @rpc.SchemaBinaryValue::Int(btn))]),
  ).unwrap()
  let hl_replies = ws_call_until_exit(
    server, client, "ws-5", "Highlight", hl_payload,
  ).unwrap()
  assert_eq(hl_replies.length(), 1)
  assert_eq(@devtools.InspectOverlay::node_id(agent.overlay()), btn)
  match @devtools.InspectOverlay::last_rect(agent.overlay()) {
    Some(r) => {
      assert_eq(r.w, 128.0)
      assert_eq(r.h, 64.0)
    }
    None => fail("expected Highlight overlay rect after WS call")
  }

  client.close()
  let _ = server.poll()
  server.close()
}

///|
priv struct StubWsFrameSource {
  mut seq : UInt64
}

///|
impl @devtools.ServeFrameSource for StubWsFrameSource with fn present(self) {
  self.seq = self.seq + 1UL
  self.seq
}

///|
impl @devtools.ServeFrameSource for StubWsFrameSource with fn capture(
  self,
  _target,
  format,
) {
  let bytes = Bytes::from_array([
    b'\x89', b'\x50', b'\x4e', b'\x47', b'\x0d', b'\x0a', b'\x1a', b'\x0a', b'\x01',
    b'\x02', b'\x03', b'\x04', b'\x05', b'\x06', b'\x07', b'\x08',
  ])
  Ok({
    seq: if self.seq == 0UL {
      1UL
    } else {
      self.seq
    },
    width: 64,
    height: 48,
    scale: 2.0,
    format,
    bytes,
  })
}

///|
test "WsDevtoolsServer serves Trees, DevStats, Capture, and Diagnostics over real loopback WS" {
  let g = @reactive.Graph::new()
  g.enable_causal()
  let s = g.signal(10)
  let m = g.memo(() => s.get() + 5)
  assert_eq(m.get(), 15)
  let wm = @fabric.WorkMeter::new(enabled=true)
  wm.record_layout_frame(rebuilt=true, repainted=true)

  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=800.0,
    viewport_h=600.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())
  let root = kernel.create_node(VStack)
  let btn = kernel.create_node(Button)
  kernel.set_raw_prop(btn, "title", Str("Inspect WS"))
  kernel.set_raw_prop(btn, "testid", Str("ws-unified-btn"))
  kernel.set_raw_prop(btn, "class", Str("w-36 h-12"))
  kernel.insert_before(root, btn)
  kernel.insert_before(kernel.root_id(), root)
  kernel.flush()

  let sf : StubWsFrameSource = { seq: 0UL, }
  let agent = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.holt.ws-unified",
    app_name="WsUnified",
    platform="macos",
    serve_frames=Some(sf),
    graph=Some(g),
    work_meter=Some(wm),
  )
  let _ = agent.step_frame(dt_ms=16.0)
  let audit = agent.run_audit()
  assert_eq(audit.fault_count(), 0)

  let server = @devtools.WsDevtoolsServer::bind(agent, port=0).unwrap()
  let port = server.local_port()
  let client = @devtools.WsDevtoolsClient::connect(port~, path="/devtools").unwrap()
  let mut connected = false
  let mut spins = 0
  while !connected && spins < 200 {
    spins = spins + 1
    let _ = server.poll()
    connected = client.poll_connect().unwrap()
  }
  assert_true(connected)

  // 1) WatchTrees over WS
  let watch_payload = @rpc.schema_binary_encode_layout(
    @devtools.watch_trees_request(),
    @rpc.SchemaBinaryValue::Rec([
      (@devtools.native_fid("kind"), @rpc.SchemaBinaryValue::Str("layout")),
    ]),
  ).unwrap()
  let tree_replies = ws_call_until_exit(
    server, client, "u-trees", "WatchTrees", watch_payload,
  ).unwrap()
  assert_true(tree_replies.length() >= 2)

  // 2) DevStats over WS returns nodes, layout_passes, audit & reactive telemetry
  let empty_payload = @rpc.schema_binary_encode_layout(
    @rpc.SchemaBinaryLayout::Undefined,
    @rpc.SchemaBinaryValue::Undefined,
  ).unwrap()
  let stats_replies = ws_call_until_exit(
    server, client, "u-stats", "DevStats", empty_payload,
  ).unwrap()
  let mut saw_layout_passes = false
  match stats_replies[0] {
    @rpc.RpcWireMessage::Exit(_, hole) =>
      match
        @rpc.schema_binary_decode_layout(@devtools.stats_dev_stats_exit(), hole) {
        Ok(@rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Rec(pairs))) =>
          match
            @rpc.schema_binary_rec_get(pairs, @devtools.native_fid("entries")) {
            Some(@rpc.SchemaBinaryValue::Arr(entries)) =>
              for e in entries {
                match e {
                  @rpc.SchemaBinaryValue::Rec(ep) =>
                    match
                      @rpc.schema_binary_rec_get(
                        ep,
                        @devtools.native_fid("key"),
                      ) {
                      Some(@rpc.SchemaBinaryValue::Str("layout_passes")) =>
                        saw_layout_passes = true
                      _ => ()
                    }
                  _ => ()
                }
              }
            _ => fail("expected entries in DevStats WS reply")
          }
        _ => fail("expected ExitOk from DevStats over WS")
      }
    _ => fail("expected Exit message for DevStats")
  }
  assert_true(saw_layout_passes)

  // 3) Capture over WS returns non-empty frame bytes from ServeFrameSource
  let cap_payload = @rpc.schema_binary_encode_layout(
    @devtools.screenshot_request(),
    @rpc.SchemaBinaryValue::Rec([
      (@devtools.native_fid("format"), @rpc.SchemaBinaryValue::Str("png")),
      (@devtools.native_fid("chunkSize"), @rpc.SchemaBinaryValue::Int(1024)),
    ]),
  ).unwrap()
  let cap_replies = ws_call_until_exit(
    server, client, "u-cap", "Capture", cap_payload,
  ).unwrap()
  assert_true(cap_replies.length() >= 2)
  let mut saw_png_bytes = false
  match cap_replies[0] {
    @rpc.RpcWireMessage::Chunk(_, chunk_bytes) =>
      match
        @rpc.schema_binary_decode_layout(
          @devtools.screenshot_capture_chunk(),
          chunk_bytes,
        ) {
        Ok(@rpc.SchemaBinaryValue::Arr(chunks)) =>
          for ch in chunks {
            match ch {
              @rpc.SchemaBinaryValue::Rec(cp) =>
                match
                  @rpc.schema_binary_rec_get(cp, @devtools.native_fid("bytes")) {
                  Some(@rpc.SchemaBinaryValue::Bytes(bs)) =>
                    if bs.length() >= 8 {
                      saw_png_bytes = true
                    }
                  _ => ()
                }
              _ => ()
            }
          }
        _ => fail("failed to decode Capture chunk over WS")
      }
    _ => fail("expected Chunk before Exit for Capture")
  }
  assert_true(saw_png_bytes)

  // 4) Diagnostics over WS returns ExportMetrics JSON
  let diag_payload = @rpc.schema_binary_encode_layout(
    @devtools.diagnostics_query_request(),
    @rpc.SchemaBinaryValue::Str("otlp"),
  ).unwrap()
  let diag_replies = ws_call_until_exit(
    server, client, "u-diag", "Diagnostics", diag_payload,
  ).unwrap()
  match diag_replies[0] {
    @rpc.RpcWireMessage::Exit(_, hole) =>
      match
        @rpc.schema_binary_decode_layout(
          @devtools.diagnostics_snapshot_exit(),
          hole,
        ) {
        Ok(@rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Str(json))) => {
          assert_true(json.contains("\"telemetry\":"))
          assert_true(json.contains("\"workMeter\":"))
          assert_true(json.contains("\"reactiveStats\":"))
          assert_true(json.contains("\"nodeCount\":"))
          assert_true(json.contains("\"parityDiffs\":0"))
        }
        _ => fail("expected ExitOk(Str) from Diagnostics over WS")
      }
    _ => fail("expected Exit message for Diagnostics")
  }

  client.close()
  let _ = server.poll()
  server.close()
  kernel.dispose()
}

///|
priv struct LargeWsFrameSource {
  payload : Bytes
  mut seq : UInt64
}

///|
impl @devtools.ServeFrameSource for LargeWsFrameSource with fn present(self) {
  self.seq = self.seq + 1UL
  self.seq
}

///|
impl @devtools.ServeFrameSource for LargeWsFrameSource with fn capture(
  self,
  _target,
  format,
) {
  Ok({
    seq: if self.seq == 0UL {
      1UL
    } else {
      self.seq
    },
    width: 2560,
    height: 1600,
    scale: 2.0,
    format,
    bytes: self.payload,
  })
}

///|
test "WsDevtoolsServer streams 3000+ node WatchTrees and >=1.3MB Capture without EAGAIN abort" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=1280.0,
    viewport_h=800.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())
  kernel.begin_batch()
  let wrapper = kernel.create_node(VStack)
  kernel.set_raw_prop(wrapper, "class", Str("flex flex-col w-full h-full"))
  kernel.insert_before(kernel.root_id(), wrapper)
  let mut g = 0
  while g < 31 {
    let row = kernel.create_node(HStack)
    kernel.set_raw_prop(row, "testid", Str("grp-\{g}"))
    kernel.insert_before(wrapper, row)
    let mut c = 0
    while c < 100 {
      let item = kernel.create_node(Label)
      kernel.set_raw_prop(item, "text", Str("cell-\{g}-\{c}"))
      if g == 30 && c == 99 {
        kernel.set_raw_prop(item, "testid", Str("ws-3k-tail"))
      }
      kernel.insert_before(row, item)
      c = c + 1
    }
    g = g + 1
  }
  kernel.end_batch()
  assert_true(kernel.node_count() > 3000)

  let png_size = 1350000
  let large_payload = Bytes::makei(png_size, fn(i) {
    match i {
      0 => b'\x89'
      1 => b'\x50'
      2 => b'\x4e'
      3 => b'\x47'
      4 => b'\x0d'
      5 => b'\x0a'
      6 => b'\x1a'
      7 => b'\x0a'
      _ => ((i * 73 + 19) % 251).to_byte()
    }
  })
  let sf : LargeWsFrameSource = { payload: large_payload, seq: 0UL, }
  let agent = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.holt.ws-large",
    app_name="WsLarge",
    platform="macos",
    serve_frames=Some(sf),
  )
  agent.sync_frame(1L)

  let server = @devtools.WsDevtoolsServer::bind(agent, port=0).unwrap()
  let port = server.local_port()
  let client = @devtools.WsDevtoolsClient::connect(port~, path="/devtools").unwrap()
  let mut connected = false
  let mut spins = 0
  while !connected && spins < 200 {
    spins = spins + 1
    let _ = server.poll()
    connected = client.poll_connect().unwrap()
  }
  assert_true(connected)

  // 1) WatchTrees with 3,133 nodes across chunked WS frames
  let watch_payload = @rpc.schema_binary_encode_layout(
    @devtools.watch_trees_request(),
    @rpc.SchemaBinaryValue::Rec([
      (@devtools.native_fid("kind"), @rpc.SchemaBinaryValue::Str("layout")),
    ]),
  ).unwrap()
  let tree_replies = ws_call_until_exit(
    server, client, "lg-trees", "WatchTrees", watch_payload,
  ).unwrap()
  let mut total_nodes_received = 0
  let mut saw_tail_node = false
  for msg in tree_replies {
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
                    Some(@rpc.SchemaBinaryValue::Arr(nodes)) => {
                      total_nodes_received = total_nodes_received +
                        nodes.length()
                      for node in nodes {
                        match node {
                          @rpc.SchemaBinaryValue::Rec(np) =>
                            match
                              @rpc.schema_binary_rec_get(
                                np,
                                @devtools.native_fid("name"),
                              ) {
                              Some(@rpc.SchemaBinaryValue::Str("ws-3k-tail")) =>
                                saw_tail_node = true
                              _ => ()
                            }
                          _ => ()
                        }
                      }
                    }
                    _ => ()
                  }
                _ => ()
              }
            }
          _ => fail("failed to decode large WatchTrees chunk")
        }
      _ => ()
    }
  }
  assert_true(total_nodes_received > 3000)
  assert_true(saw_tail_node)

  // 2) Capture 1.35 MB binary frame in one single chunk (tests >128KB EAGAIN + 64-bit WS len)
  let cap_single_payload = @rpc.schema_binary_encode_layout(
    @devtools.screenshot_request(),
    @rpc.SchemaBinaryValue::Rec([
      (@devtools.native_fid("format"), @rpc.SchemaBinaryValue::Str("png")),
      (@devtools.native_fid("chunkSize"), @rpc.SchemaBinaryValue::Int(2000000)),
    ]),
  ).unwrap()
  let single_replies = ws_call_until_exit(
    server, client, "lg-cap-1", "Capture", cap_single_payload,
  ).unwrap()
  let reassembled_single : Array[Byte] = []
  for msg in single_replies {
    match msg {
      @rpc.RpcWireMessage::Chunk(_, chunk_bytes) =>
        match
          @rpc.schema_binary_decode_layout(
            @devtools.screenshot_capture_chunk(),
            chunk_bytes,
          ) {
          Ok(@rpc.SchemaBinaryValue::Arr(chunks)) =>
            for ch in chunks {
              match ch {
                @rpc.SchemaBinaryValue::Rec(cp) =>
                  match
                    @rpc.schema_binary_rec_get(
                      cp,
                      @devtools.native_fid("bytes"),
                    ) {
                    Some(@rpc.SchemaBinaryValue::Bytes(bs)) =>
                      for b in bs {
                        reassembled_single.push(b)
                      }
                    _ => ()
                  }
                _ => ()
              }
            }
          _ => fail("failed to decode 1.35MB Capture chunk")
        }
      _ => ()
    }
  }
  assert_eq(reassembled_single.length(), png_size)
  let mut idx = 0
  while idx < png_size {
    assert_eq(reassembled_single[idx], large_payload[idx])
    idx = idx + 1
  }

  // 3) Capture 1.35 MB across 64KB chunks as well
  let cap_chunked_payload = @rpc.schema_binary_encode_layout(
    @devtools.screenshot_request(),
    @rpc.SchemaBinaryValue::Rec([
      (@devtools.native_fid("format"), @rpc.SchemaBinaryValue::Str("png")),
      (@devtools.native_fid("chunkSize"), @rpc.SchemaBinaryValue::Int(65536)),
    ]),
  ).unwrap()
  let chunked_replies = ws_call_until_exit(
    server, client, "lg-cap-64k", "Capture", cap_chunked_payload,
  ).unwrap()
  let reassembled_64k : Array[Byte] = []
  for msg in chunked_replies {
    match msg {
      @rpc.RpcWireMessage::Chunk(_, chunk_bytes) =>
        match
          @rpc.schema_binary_decode_layout(
            @devtools.screenshot_capture_chunk(),
            chunk_bytes,
          ) {
          Ok(@rpc.SchemaBinaryValue::Arr(chunks)) =>
            for ch in chunks {
              match ch {
                @rpc.SchemaBinaryValue::Rec(cp) =>
                  match
                    @rpc.schema_binary_rec_get(
                      cp,
                      @devtools.native_fid("bytes"),
                    ) {
                    Some(@rpc.SchemaBinaryValue::Bytes(bs)) =>
                      for b in bs {
                        reassembled_64k.push(b)
                      }
                    _ => ()
                  }
                _ => ()
              }
            }
          _ => fail("failed to decode 64KB Capture chunk")
        }
      _ => ()
    }
  }
  assert_eq(reassembled_64k.length(), png_size)
  assert_eq(server.pending_outbound_bytes(), 0)
  assert_eq(client.pending_outbound_bytes(), 0)

  client.close()
  let _ = server.poll()
  server.close()
  kernel.dispose()
}

///|
test "WsDevtoolsServer serves RunCraftAudit, GetTelemetry, StepFrame, and RemoteControl over real loopback WS" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=480.0,
    viewport_h=320.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())
  let pressed = Ref(0)
  kernel.begin_batch()
  let root = kernel.create_node(VStack)
  kernel.set_prop(root, TestId("ws-ext-root"))
  kernel.set_class(root, "flex flex-col w-[480px] h-[320px] bg-white p-4")
  let btn = kernel.create_node(Button)
  kernel.set_prop(btn, TestId("ws-ext-btn"))
  kernel.set_prop(btn, Title("WS Action"))
  kernel.set_class(btn, "w-[140px] h-[36px] bg-blue-600 text-white")
  kernel.set_event_listener(
    btn,
    has_events=true,
    Some(fn(ev) { if ev is Press { pressed.val = pressed.val + 1 } }),
  )
  kernel.insert_before(kernel.root_id(), root)
  kernel.insert_before(root, btn)
  kernel.end_batch()

  let wm = @fabric.WorkMeter::new(enabled=true)
  wm.begin_seg()
  wm.record_layout_frame(rebuilt=true, repainted=true)
  let _ = wm.end_seg()

  let agent = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.holt.ws-ext",
    app_name="WsExt",
    platform="macos",
    work_meter=Some(wm),
  )
  agent.sync_frame(1L)

  let server = @devtools.WsDevtoolsServer::bind(agent, port=0).unwrap()
  let port = server.local_port()
  let client = @devtools.WsDevtoolsClient::connect(port~, path="/devtools").unwrap()
  let mut connected = false
  let mut spins = 0
  while !connected && spins < 500 {
    spins = spins + 1
    let _ = server.poll()
    connected = client.poll_connect().unwrap()
  }
  assert_true(connected)

  fn ws_ext_call(req_id : String, tag : String, json_body : String) -> String {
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
          Ok(@rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Str(s))) =>
            s
          _ => ""
        }
      _ => ""
    }
  }

  let audit_s = ws_ext_call("x-1", "RunCraftAudit", "")
  assert_true(audit_s.contains("\"total\":0"))

  let step_s = ws_ext_call("x-2", "StepFrame", "{\"frames\":2}")
  assert_true(step_s.contains("\"frame\":3"))

  let tel_s = ws_ext_call("x-3", "GetTelemetry", "")
  assert_true(tel_s.contains("\"work_segments\":1"))

  let click_s = ws_ext_call(
    "x-4",
    "RemoteControl",
    "{\"action\":\"click_node\",\"node_id\":\{btn}}",
  )
  assert_true(click_s.contains("\"ok\":true"))
  assert_eq(pressed.val, 1)

  let styles_s = ws_ext_call("x-5", "GetNodeStyles", "{\"node_id\":\{btn}}")
  assert_true(styles_s.contains("\"kind\":\"button\""))
  assert_true(styles_s.contains("\"w\":140"))

  let set_cls_s = ws_ext_call(
    "x-6",
    "RemoteControl",
    "{\"action\":\"set_class\",\"node_id\":\{btn},\"text\":\"w-[200px] h-[48px] bg-blue-600 text-white\"}",
  )
  assert_true(set_cls_s.contains("\"ok\":true"))

  let styles_after_s = ws_ext_call(
    "x-7",
    "GetNodeStyles",
    "{\"node_id\":\{btn}}",
  )
  assert_true(styles_after_s.contains("\"w\":200"))
  assert_true(styles_after_s.contains("\"h\":48"))

  client.close()
  let _ = server.poll()
  server.close()
  kernel.dispose()
}

///|
priv struct CountingServeFrames {
  mut seq : UInt64
  mut captures : Int32
}

///|
impl @devtools.ServeFrameSource for CountingServeFrames with fn present(self) {
  self.seq = self.seq + 1UL
  self.seq
}

///|
impl @devtools.ServeFrameSource for CountingServeFrames with fn capture(
  self,
  _target,
  format,
) {
  self.captures = self.captures + 1
  Ok({
    seq: self.seq,
    width: 2,
    height: 1,
    scale: 1.0,
    format,
    bytes: b"\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR",
  })
}

///|
fn[Node] ws_connect_helper(
  server : @devtools.WsDevtoolsServer[Node],
  path~ : String = "/devtools",
) -> @devtools.WsDevtoolsClient {
  let client = @devtools.WsDevtoolsClient::connect(
    port=server.local_port(),
    path~,
  ).unwrap()
  let mut connected = false
  let mut spins = 0
  while !connected && spins < 500 {
    spins = spins + 1
    let _ = server.poll()
    connected = client.poll_connect().unwrap()
  }
  if !connected {
    abort("ws_connect_helper timeout")
  }
  client
}

///|
fn[Node] ws_ext_call_json(
  server : @devtools.WsDevtoolsServer[Node],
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
  let mut i = 0
  while i < replies.length() {
    match replies[i] {
      @rpc.RpcWireMessage::Exit(_, hole) =>
        match
          @rpc.schema_binary_decode_layout(
            @devtools.diagnostics_snapshot_exit(),
            hole,
          ) {
          Ok(@rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Str(s))) =>
            return s
          _ => return ""
        }
      _ => ()
    }
    i = i + 1
  }
  ""
}

///|
test "WsDevtoolsServer single-flight caches Capture and WatchTrees across multiple clients" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=320.0,
    viewport_h=240.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())
  let root = kernel.create_node(VStack)
  kernel.set_class(root, "w-[320px] h-[240px]")
  kernel.insert_before(kernel.root_id(), root)
  kernel.flush()

  let sf : CountingServeFrames = { seq: 0UL, captures: 0 }
  let agent = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.holt.singleflight",
    app_name="SingleFlight",
    platform="macos",
    serve_frames=Some(sf),
  )
  agent.sync_frame(1L)

  let server = @devtools.WsDevtoolsServer::bind(agent, port=0).unwrap()
  let c1 = ws_connect_helper(server)
  let c2 = ws_connect_helper(server)
  let c3 = ws_connect_helper(server)

  let cap_payload = @rpc.schema_binary_encode_layout(
    @devtools.screenshot_request(),
    @rpc.SchemaBinaryValue::Rec([
      (@devtools.native_fid("format"), @rpc.SchemaBinaryValue::Str("png")),
      (@devtools.native_fid("chunkSize"), @rpc.SchemaBinaryValue::Int(65536)),
    ]),
  ).unwrap()
  let watch_payload = @rpc.schema_binary_encode_layout(
    @devtools.watch_trees_request(),
    @rpc.SchemaBinaryValue::Rec([
      (@devtools.native_fid("kind"), @rpc.SchemaBinaryValue::Str("layout")),
    ]),
  ).unwrap()

  let r1 = ws_call_until_exit(server, c1, "sf-c1", "Capture", cap_payload).unwrap()
  let r2 = ws_call_until_exit(server, c2, "sf-c2", "Capture", cap_payload).unwrap()
  let r3 = ws_call_until_exit(server, c3, "sf-c3", "Capture", cap_payload).unwrap()
  assert_true(r1.length() >= 2)
  assert_eq(r2.length(), r1.length())
  assert_eq(r3.length(), r1.length())
  assert_eq(sf.captures, 1)

  let w1 = ws_call_until_exit(server, c1, "wt-c1", "WatchTrees", watch_payload).unwrap()
  let w2 = ws_call_until_exit(server, c2, "wt-c2", "WatchTrees", watch_payload).unwrap()
  let w3 = ws_call_until_exit(server, c3, "wt-c3", "WatchTrees", watch_payload).unwrap()
  assert_true(w1.length() >= 2)
  assert_eq(w2.length(), w1.length())
  assert_eq(w3.length(), w1.length())

  agent.sync_frame(2L)
  let _ = ws_call_until_exit(server, c1, "sf2-c1", "Capture", cap_payload).unwrap()
  let _ = ws_call_until_exit(server, c2, "sf2-c2", "Capture", cap_payload).unwrap()
  let _ = ws_call_until_exit(server, c3, "sf2-c3", "Capture", cap_payload).unwrap()
  assert_eq(sf.captures, 2)

  c1.close()
  c2.close()
  c3.close()
  let mut close_spins = 0
  while server.client_count() > 0 && close_spins < 50 {
    close_spins = close_spins + 1
    let _ = server.poll()
  }
  assert_eq(server.client_count(), 0)
  server.close()
  kernel.dispose()
}

///|
test "WsDevtoolsServer pushes FrameInvalidated to passive peers and bubbles click_point / scroll_point" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=480.0,
    viewport_h=320.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())
  let row_pressed = Ref(0)
  let scrolled_y = Ref(0.0)

  kernel.begin_batch()
  let root = kernel.create_node(VStack)
  kernel.set_class(root, "flex flex-col w-[480px] h-[320px] bg-white")

  let row_btn = kernel.create_node(RowButton)
  kernel.set_prop(row_btn, TestId("parent-row-btn"))
  kernel.set_class(row_btn, "w-[200px] h-[40px]")
  kernel.set_event_listener(
    row_btn,
    has_events=true,
    Some(fn(ev) { if ev is Press { row_pressed.val = row_pressed.val + 1 } }),
  )
  let child_lbl = kernel.create_node(Label)
  kernel.set_prop(child_lbl, TestId("child-row-lbl"))
  kernel.set_prop(child_lbl, Text("Inner"))
  kernel.set_class(child_lbl, "w-[180px] h-[30px]")
  kernel.insert_before(row_btn, child_lbl)

  let scroller = kernel.create_node(Scroll)
  kernel.set_prop(scroller, TestId("scroller-box"))
  kernel.set_class(scroller, "w-[300px] h-[160px]")
  kernel.set_event_listener(
    scroller,
    has_events=true,
    Some(fn(ev) {
      match ev {
        Scroll(_, y) => scrolled_y.val = y
        _ => ()
      }
    }),
  )
  let scroll_child = kernel.create_node(Label)
  kernel.set_prop(scroll_child, TestId("scroll-inner-lbl"))
  kernel.set_prop(scroll_child, Text("Scrollable Row"))
  kernel.set_class(scroll_child, "w-[280px] h-[400px]")
  kernel.insert_before(scroller, scroll_child)

  kernel.insert_before(kernel.root_id(), root)
  kernel.insert_before(root, row_btn)
  kernel.insert_before(root, scroller)
  kernel.end_batch()

  let agent = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.holt.push-passthrough",
    app_name="PushPassthrough",
    platform="macos",
  )
  agent.sync_frame(1L)

  let server = @devtools.WsDevtoolsServer::bind(agent, port=0).unwrap()
  let c1 = ws_connect_helper(server, path="/devtools?push=1")
  let c2 = ws_connect_helper(server, path="/devtools?push=1")

  let frames = @devtools.KernelNodeFrames::new(kernel)
  let row_f = @devtools.NodeFrames::frame_of(frames, row_btn).unwrap()
  let lbl_f = @devtools.NodeFrames::frame_of(frames, child_lbl).unwrap()
  let scroller_f = @devtools.NodeFrames::frame_of(frames, scroller).unwrap()
  let click_x = lbl_f.x + lbl_f.w * 0.5
  let click_y = lbl_f.y + lbl_f.h * 0.5
  assert_true(row_f.w > 0.0 && lbl_f.w > 0.0 && scroller_f.w > 0.0)

  let click_res = ws_ext_call_json(
    server,
    c1,
    "p-1",
    "RemoteControl",
    "{\"action\":\"click_point\",\"x\":\{click_x},\"y\":\{click_y}}",
  )
  assert_true(click_res.contains("\"ok\":true"))
  assert_true(click_res.contains("\"hit_id\":\{row_btn}"))
  assert_eq(row_pressed.val, 1)

  let mut pushed_frame2 = false
  let mut spins = 0
  while !pushed_frame2 && spins < 200 {
    spins = spins + 1
    let _ = server.poll()
    for raw in c2.poll_wire_frames().unwrap() {
      match @rpc.RpcWireMessage::decode(raw) {
        Ok(@rpc.RpcWireMessage::Request(req)) =>
          if req.is_notification && req.tag == "FrameInvalidated" {
            let body = @utf8.decode_lossy(req.payload[:])
            if body.contains("\"frame\":2") {
              pushed_frame2 = true
            }
          }
        _ => ()
      }
    }
  }
  assert_true(pushed_frame2)

  let scroll_x = scroller_f.x + scroller_f.w * 0.5
  let scroll_y = scroller_f.y + scroller_f.h * 0.5
  let scroll_res = ws_ext_call_json(
    server,
    c1,
    "p-2",
    "RemoteControl",
    "{\"action\":\"scroll_point\",\"x\":\{scroll_x},\"y\":\{scroll_y},\"dx\":0,\"dy\":120}",
  )
  assert_true(scroll_res.contains("\"ok\":true"))
  assert_eq(kernel.get_node(scroller).unwrap().scroll_offset_y, 120.0)
  assert_eq(scrolled_y.val, 120.0)

  let mut pushed_frame3 = false
  spins = 0
  while !pushed_frame3 && spins < 200 {
    spins = spins + 1
    let _ = server.poll()
    for raw in c2.poll_wire_frames().unwrap() {
      match @rpc.RpcWireMessage::decode(raw) {
        Ok(@rpc.RpcWireMessage::Request(req)) =>
          if req.is_notification && req.tag == "FrameInvalidated" {
            let body = @utf8.decode_lossy(req.payload[:])
            if body.contains("\"frame\":3") {
              pushed_frame3 = true
            }
          }
        _ => ()
      }
    }
  }
  assert_true(pushed_frame3)

  c1.close()
  c2.close()
  let _ = server.poll()
  server.close()
  kernel.dispose()
}

///|
test "HLGO discovery beacon round-trip and loopback UDP announcer/browser" {
  // v1-only packet without TLV extension remains decodable
  let v1_pkt = Bytes::from_array([
    b'\x48', b'\x4c', b'\x47', b'\x4f', b'\x01', b'\x21', b'\xfa', b'\x24', b'\x04',
    b'd', b'e', b'm', b'o', b'\x04', b'D', b'e', b'm', b'o',
  ])
  let v1_dec = @devtools.decode_discovery_beacon(v1_pkt, "192.168.1.20", 100.0).unwrap()
  assert_eq(v1_dec.name, "demo")
  assert_eq(v1_dec.title, "Demo")
  assert_eq(v1_dec.port, 9466)
  assert_eq(v1_dec.platform, "macos")
  assert_eq(v1_dec.supports_push, true)

  // Live ephemeral UDP loopback announcer -> browser
  let browser = @devtools.DiscoveryBrowser::start(port=0, stale_ms=500.0).unwrap()
  let bport = browser.local_port()
  assert_true(bport > 0)
  let announcer = @devtools.DiscoveryAnnouncer::start(
    name="dev.opraying.design-studio",
    title="Color System Studio",
    service_port=9466,
    platform="macos",
    ws_path="/devtools?push=1&topics=frame,tree,env&credits=6",
    group="",
    discovery_port=bport,
    also_loopback=true,
  ).unwrap()
  assert_true(announcer.tick(1000.0, force=true))

  let mut found = false
  let mut spins = 0
  while !found && spins < 200 {
    spins = spins + 1
    if browser.poll(1010.0) && browser.apps().length() == 1 {
      found = true
    }
  }
  assert_true(found)
  let app = browser.apps()[0]
  assert_eq(app.name, "dev.opraying.design-studio")
  assert_eq(app.title, "Color System Studio")
  assert_eq(app.port, 9466)
  assert_eq(app.ws_path, "/devtools?push=1&topics=frame,tree,env&credits=6")

  // Stale eviction after stale_ms
  assert_true(browser.poll(2000.0))
  assert_eq(browser.apps().length(), 0)

  announcer.close()
  browser.close()
}

///|
test "WsDevtoolsServer GetTreeDiff unchanged, delta, and add/remove" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=320.0,
    viewport_h=240.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())
  let root = kernel.create_node(VStack)
  kernel.set_class(root, "w-[320px] h-[240px]")
  let lbl = kernel.create_node(Label)
  kernel.set_prop(lbl, TestId("diff-lbl"))
  kernel.set_prop(lbl, Text("Alpha"))
  kernel.set_class(lbl, "w-[100px] h-[24px]")
  let btn = kernel.create_node(Button)
  kernel.set_prop(btn, TestId("diff-btn"))
  kernel.set_class(btn, "w-[80px] h-[30px]")
  kernel.insert_before(kernel.root_id(), root)
  kernel.insert_before(root, lbl)
  kernel.insert_before(root, btn)
  kernel.flush()

  let agent = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.holt.diff",
    app_name="DiffTest",
    platform="macos",
  )
  agent.sync_frame(1L)
  let server = @devtools.WsDevtoolsServer::bind(agent, port=0).unwrap()
  let c1 = ws_connect_helper(server)

  let unchanged = ws_ext_call_json(
    server, c1, "td-1", "GetTreeDiff", "{\"kind\":\"layout\",\"since_frame\":1}",
  )
  assert_true(unchanged.contains("\"mode\":\"unchanged\""))
  assert_true(unchanged.contains("\"upserts\":[]"))

  // Modify 1 attribute/text -> delta with order_changed=false and removes=[]
  kernel.set_prop(lbl, Text("Beta"))
  kernel.flush()
  agent.sync_frame(2L)
  let delta1 = ws_ext_call_json(
    server, c1, "td-2", "GetTreeDiff", "{\"kind\":\"layout\",\"since_frame\":1}",
  )
  assert_true(delta1.contains("\"mode\":\"delta\""))
  assert_true(delta1.contains("\"order_changed\":false"))
  assert_true(delta1.contains("Beta"))
  assert_true(delta1.contains("\"removes\":[]"))

  // Missing base frame -> full fallback
  let full_fb = ws_ext_call_json(
    server, c1, "td-3", "GetTreeDiff", "{\"kind\":\"layout\",\"since_frame\":999}",
  )
  assert_true(full_fb.contains("\"mode\":\"full\""))

  // Remove btn and add a new label -> delta with both upsert and remove + order_changed
  kernel.destroy_node(btn)
  let extra = kernel.create_node(Label)
  kernel.set_prop(extra, TestId("diff-extra"))
  kernel.set_prop(extra, Text("Gamma"))
  kernel.set_class(extra, "w-[60px] h-[20px]")
  kernel.insert_before(root, extra)
  kernel.flush()
  agent.sync_frame(3L)
  let delta2 = ws_ext_call_json(
    server, c1, "td-4", "GetTreeDiff", "{\"kind\":\"layout\",\"since_frame\":2}",
  )
  assert_true(delta2.contains("\"mode\":\"delta\""))
  assert_true(delta2.contains("\"order_changed\":true"))
  assert_true(delta2.contains("\"removes\":[\{btn}]"))
  assert_true(delta2.contains("Gamma"))

  c1.close()
  let _ = server.poll()
  server.close()
  kernel.dispose()
}

///|
test "WsDevtoolsServer credit backpressure, full input injection, and env overrides" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=400.0,
    viewport_h=300.0,
  )
  let device_hub = @UiHostCore.HostDeviceHub::new()
  let kernel = @UiHost.UiHostSession::new(mock.host_ops(), device=device_hub)
  let hovered = Ref(false)
  let focused = Ref(false)
  let edited = Ref("")
  let last_key = Ref("")

  kernel.begin_batch()
  let root = kernel.create_node(VStack)
  kernel.set_class(root, "w-[400px] h-[300px]")
  let field = kernel.create_node(TextField)
  kernel.set_prop(field, TestId("input-box"))
  kernel.set_class(field, "w-[200px] h-[36px]")
  kernel.set_event_listener(
    field,
    has_events=true,
    Some(fn(ev) {
      match ev {
        Hover(b) => hovered.val = b
        Focus(f) => focused.val = f
        Edit(s) => edited.val = s
        KeyDown(k) => last_key.val = k
        _ => ()
      }
    }),
  )
  kernel.insert_before(kernel.root_id(), root)
  kernel.insert_before(root, field)
  kernel.end_batch()

  let agent = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.holt.ctrl-env",
    app_name="CtrlEnv",
    platform="macos",
  )
  agent.sync_frame(1L)
  let server = @devtools.WsDevtoolsServer::bind(agent, port=0).unwrap()
  let ctrl = ws_connect_helper(server, path="/devtools")
  // Subscribe watcher with 1 credit so multiple pushes coalesce until PushAck
  let watcher = ws_connect_helper(
    server,
    path="/devtools?push=1&topics=frame,env&credits=1",
  )

  let frames = @devtools.KernelNodeFrames::new(kernel)
  let ff = @devtools.NodeFrames::frame_of(frames, field).unwrap()
  let hx = ff.x + ff.w * 0.5
  let hy = ff.y + ff.h * 0.5

  let r_hover = ws_ext_call_json(
    server,
    ctrl,
    "in-1",
    "RemoteControl",
    "{\"action\":\"hover_point\",\"x\":\{hx},\"y\":\{hy}}",
  )
  assert_true(r_hover.contains("\"ok\":true"))
  assert_eq(hovered.val, true)

  let r_focus = ws_ext_call_json(
    server,
    ctrl,
    "in-2",
    "RemoteControl",
    "{\"action\":\"focus_node\",\"node_id\":\{field},\"text\":\"true\"}",
  )
  assert_true(r_focus.contains("\"ok\":true"))
  assert_eq(focused.val, true)

  let r_text = ws_ext_call_json(
    server,
    ctrl,
    "in-3",
    "RemoteControl",
    "{\"action\":\"text_input\",\"text\":\"hello\",\"dx\":1}",
  )
  assert_true(r_text.contains("\"ok\":true"))
  assert_eq(edited.val, "hello")
  assert_eq(last_key.val, "Enter")

  // Watcher had credits=1: frame 2 went out, frames 3 & 4 coalesced!
  let (_, dropped_before) = server.backpressure_stats()
  assert_true(dropped_before >= 1)

  // Override environment -> sets reduce_motion + device_hub + pushes EnvironmentChanged
  let r_env = ws_ext_call_json(
    server,
    ctrl,
    "env-1",
    "OverrideEnvironment",
    "{\"color_scheme\":\"dark\",\"reduce_motion\":true,\"layout_direction\":\"rtl\",\"safe_area_top\":44}",
  )
  assert_true(r_env.contains("\"color_scheme\":\"dark\""))
  assert_true(r_env.contains("\"reduce_motion\":true"))
  assert_true(r_env.contains("\"layout_direction\":\"rtl\""))
  match kernel.device_hub() {
    Some(hub) => {
      let st = hub.state()
      assert_eq(st.safe_area.top, 44.0)
      assert_eq(st.accessibility.reduce_motion, true)
    }
    None => fail("expected device_hub on kernel")
  }

  // Refill watcher credits -> should drain coalesced FrameInvalidated
  let _ = ws_ext_call_json(
    server,
    watcher,
    "ack-1",
    "PushAck",
    "{\"credits\":4,\"last_frame\":2}",
  )
  let mut saw_coalesced = false
  let mut spins = 0
  while !saw_coalesced && spins < 100 {
    spins = spins + 1
    let _ = server.poll()
    for raw in watcher.poll_wire_frames().unwrap() {
      match @rpc.RpcWireMessage::decode(raw) {
        Ok(@rpc.RpcWireMessage::Request(req)) =>
          if req.is_notification && req.tag == "FrameInvalidated" {
            let body = @utf8.decode_lossy(req.payload[:])
            if body.contains("\"frame\":5") || body.contains("\"reason\":\"coalesced\"") {
              saw_coalesced = true
            }
          }
        _ => ()
      }
    }
  }
  assert_true(saw_coalesced)

  ctrl.close()
  watcher.close()
  let _ = server.poll()
  server.close()
  kernel.dispose()
}
