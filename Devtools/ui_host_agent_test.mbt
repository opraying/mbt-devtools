///|
/// Integration tests for `KernelNodeFrames` and `UiHostDevtools` over `RpcPipes`.

///|
fn encode_and_call_schema(
  pipes : @rpc.RpcPipes,
  handle : Int32,
  req_id : String,
  tag : String,
  payload : Bytes,
) -> Result[Bytes, String] {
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
    Err(e) => return Err("encode request \{tag}: \{e}")
    Ok(b) => b
  }
  if !pipes.send(handle, frame) {
    return Err("send \{tag} failed: \{pipes.last_error()}")
  }
  match pipes.poll(handle, 0.0) {
    Data(bytes) => {
      let parser = @rpc.FrameParser::default()
      let frames = match parser.feed(bytes) {
        Err(e) => return Err("parse reply \{tag}: \{e}")
        Ok(fs) => fs
      }
      if frames.length() < 1 {
        return Err("empty reply frames for \{tag}")
      }
      match @rpc.RpcWireMessage::decode(frames[0]) {
        Ok(@rpc.RpcWireMessage::Exit(_, hole)) => Ok(hole)
        Ok(_) => Err("expected Exit wire message for \{tag}")
        Err(e) => Err("decode reply \{tag}: \{e}")
      }
    }
    Empty => Err("poll \{tag}: Empty")
    Closed => Err("poll \{tag}: Closed")
    Failed(e) => Err("poll \{tag}: Failed(\{e})")
  }
}

///|
test "KernelNodeFrames reads live frames and picks deepest child in hit_test" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=800.0,
    viewport_h=600.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())
  let parent = kernel.create_node(VStack)
  kernel.set_raw_prop(parent, "class", Str("w-40 h-20"))
  let child = kernel.create_node(Label)
  kernel.set_raw_prop(child, "testid", Str("hit-leaf"))
  kernel.set_raw_prop(child, "class", Str("w-20 h-10"))
  kernel.insert_before(parent, child)
  kernel.insert_before(kernel.root_id(), parent)
  kernel.flush()

  let frames = @devtools.KernelNodeFrames::new(kernel)
  match @devtools.NodeFrames::frame_of(frames, child) {
    Some(rect) => {
      assert_eq(rect.w, 80.0)
      assert_eq(rect.h, 40.0)
      // Inside child selects child rather than shallower parent
      assert_eq(
        @devtools.NodeFrames::hit_test(frames, rect.x + 10.0, rect.y + 10.0),
        child,
      )
      // Below child inside parent selects parent
      assert_eq(
        @devtools.NodeFrames::hit_test(
          frames,
          rect.x + 10.0,
          rect.y + rect.h + 10.0,
        ),
        parent,
      )
    }
    None => fail("expected child frame")
  }
  assert_true(@devtools.NodeFrames::frame_of(frames, 99999) is None)
  // Outside all non-root boxes misses cleanly to 0
  assert_eq(@devtools.NodeFrames::hit_test(frames, 750.0, 550.0), 0)
}

///|
test "UiHostDevtools serves Hub/App SchemaBinary RPC, Elements, and Trees sync" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=640.0,
    viewport_h=480.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())
  let box = kernel.create_node(VStack)
  kernel.set_raw_prop(box, "testid", Str("main-card"))
  kernel.set_raw_prop(box, "class", Str("w-32 h-16"))
  kernel.insert_before(kernel.root_id(), box)
  kernel.flush()

  let agent = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.holt.test",
    app_name="TestApp",
    platform="macos",
    target="window-1",
    contract_fingerprint="fp-1",
    cdp_attached=true,
  )
  assert_true(agent.session_id().length() > 0)
  assert_eq(agent.target(), "window-1")
  assert_true(agent.pipes().contains(@devtools.rpc_hub_endpoint))
  assert_true(agent.pipes().contains(@devtools.rpc_panel_endpoint))

  // sync_frame publishes live kernel boxes into Trees snapshot
  agent.sync_frame(11L)
  match agent.trees().snapshot("window-1", "layout") {
    Ok(Some(snap)) => {
      assert_eq(snap.frame, 11L)
      assert_eq(snap.rows.length(), 2)
      assert_eq(snap.rows[1].name, Some("main-card"))
    }
    _ => fail("expected window-1 layout snapshot")
  }

  // Hub ListApps round-trip
  let hub_h = agent.pipes().open(@devtools.rpc_hub_endpoint).unwrap()
  let empty_payload = @rpc.schema_binary_encode_layout(
    @rpc.SchemaBinaryLayout::Undefined,
    @rpc.SchemaBinaryValue::Undefined,
  ).unwrap()
  let list_hole = encode_and_call_schema(
    agent.pipes(),
    hub_h,
    "hub-1",
    "ListApps",
    empty_payload,
  ).unwrap()
  assert_true(list_hole.length() > 0)

  // App Hello + Elements (Highlight, SetPickMode, HitTest) round-trips
  let app_h = agent.pipes().open(@devtools.rpc_panel_endpoint).unwrap()
  let hello_payload = @rpc.schema_binary_encode_layout(
    @devtools.hello_request(),
    @rpc.SchemaBinaryValue::Rec([
      (691317607U, @rpc.SchemaBinaryValue::Int(1)),
      (
        1508557503U,
        @rpc.SchemaBinaryValue::Arr([@rpc.SchemaBinaryValue::Str("elements")]),
      ),
      (2139599045U, @rpc.SchemaBinaryValue::Str("fp-1")),
      (3088387913U, @rpc.SchemaBinaryValue::Str("test-panel")),
    ]),
  ).unwrap()
  let hello_hole = encode_and_call_schema(
    agent.pipes(),
    app_h,
    "app-hello",
    "Hello",
    hello_payload,
  ).unwrap()
  match
    @rpc.schema_binary_decode_layout(
      @devtools.app_devtools_hello_exit(),
      hello_hole,
    ) {
    Ok(@rpc.SchemaBinaryValue::ExitOk(_)) => ()
    _ => fail("expected ExitOk from Hello")
  }

  let pick_payload = @rpc.schema_binary_encode_layout(
    @devtools.pick_mode_request(),
    @rpc.SchemaBinaryValue::Rec([
      (49525662U, @rpc.SchemaBinaryValue::Bool(true)),
    ]),
  ).unwrap()
  let _ = encode_and_call_schema(
    agent.pipes(),
    app_h,
    "app-pick",
    "SetPickMode",
    pick_payload,
  ).unwrap()
  assert_true(@devtools.InspectOverlay::pick_mode(agent.overlay()))

  let hl_payload = @rpc.schema_binary_encode_layout(
    @devtools.highlight_request(),
    @rpc.SchemaBinaryValue::Rec([(404624056U, @rpc.SchemaBinaryValue::Int(box))]),
  ).unwrap()
  let hl_hole = encode_and_call_schema(
    agent.pipes(),
    app_h,
    "app-hl",
    "Highlight",
    hl_payload,
  ).unwrap()
  match
    @rpc.schema_binary_decode_layout(
      @devtools.elements_highlight_exit(),
      hl_hole,
    ) {
    Ok(@rpc.SchemaBinaryValue::ExitOk(_)) => ()
    _ => fail("expected ExitOk from Highlight")
  }
  assert_eq(@devtools.InspectOverlay::node_id(agent.overlay()), box)
  match @devtools.InspectOverlay::last_rect(agent.overlay()) {
    Some(r) => {
      assert_eq(r.w, 128.0)
      assert_eq(r.h, 64.0)
    }
    None => fail("expected overlay highlight rect")
  }

  let ht_payload = @rpc.schema_binary_encode_layout(
    @devtools.hit_test_request(),
    @rpc.SchemaBinaryValue::Rec([
      (4228665076U, @rpc.SchemaBinaryValue::Num(20.0)),
      (4245442695U, @rpc.SchemaBinaryValue::Num(10.0)),
    ]),
  ).unwrap()
  let ht_hole = encode_and_call_schema(
    agent.pipes(),
    app_h,
    "app-ht",
    "HitTest",
    ht_payload,
  ).unwrap()
  match
    @rpc.schema_binary_decode_layout(
      @devtools.elements_hit_test_exit(),
      ht_hole,
    ) {
    Ok(@rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Rec(pairs))) =>
      match @rpc.schema_binary_rec_get(pairs, 404624056U) {
        Some(@rpc.SchemaBinaryValue::Int(hit_id)) => assert_eq(hit_id, box)
        _ => fail("expected hit_id in HitTest result")
      }
    _ => fail("expected ExitOk from HitTest")
  }

  // Detach closes handles & unbinds globals cleanly
  agent.detach()
  match agent.pipes().poll(hub_h, 0.0) {
    Closed => ()
    _ => fail("expected hub handle closed after detach")
  }
}
