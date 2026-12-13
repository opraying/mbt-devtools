///|
/// Native loopback E2E tests for `DevtoolsWsHost[Node]` + `FnServeFrameSource`
/// + `WsDevtoolsClient`.

///|
test "DevtoolsWsHost serves UiHostSession, injects surface metrics, and talks to WsDevtoolsClient" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=640.0,
    viewport_h=480.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())
  let stack = kernel.create_node(VStack)
  let btn = kernel.create_node(Button)
  kernel.set_raw_prop(btn, "testid", Str("hero-label"))
  kernel.set_raw_prop(btn, "class", Str("w-32 h-16"))
  kernel.insert_before(stack, btn)
  kernel.insert_before(kernel.root_id(), stack)
  kernel.flush()

  let frame_counter = Ref(0)
  let seed_counter = Ref(10U)
  let sf = @devtools.FnServeFrameSource::new(
    capture_rgba=fn() {
      frame_counter.val += 1
      Ok((4, 2, 2.0, Bytes::make(32, frame_counter.val.to_byte())))
    },
    capture_png=fn() {
      Ok(
        (
          4,
          2,
          2.0,
          Bytes::from_array([
            b'\x89', b'P', b'N', b'G', b'\x0d', b'\x0a', b'\x1a', b'\x0a',
          ]),
        ),
      )
    },
  )
  let host = @devtools.DevtoolsWsHost::start(
    kernel,
    host="127.0.0.1",
    port=0,
    app_id="dev.opraying.ws_host.test",
    app_name="WsHostTest",
    platform="macos",
    contract_fingerprint="fp-ws-host",
    serve_frames=Some(sf),
    publish_surface=Some(fn(w, h, scale, _rgba) {
      seed_counter.val += 1U
      Some({
        surface_id: 42U,
        pixel_width: w,
        pixel_height: h,
        scale,
        seed: seed_counter.val,
      })
    }),
    announce=false,
    now_ms=100.0,
  ).unwrap()
  let port = host.bound_port()
  assert_true(port > 0)

  let metrics_json = @devtools.Diagnostics::snapshot(
    host.agent().diagnostics(),
    ExportMetrics,
  ).unwrap()
  assert_true(metrics_json.contains("\"iosurface_id\":\"42\""))
  assert_true(metrics_json.contains("\"iosurface_size\":\"4x2\""))

  let client = @devtools.WsDevtoolsClient::connect(
    host="127.0.0.1",
    port~,
    path="/devtools?push=1&topics=frame,tree,env&credits=6",
  ).unwrap()
  let mut connected = false
  let mut spins = 0
  while !connected && spins < 200 {
    ignore(host.poll(now_ms=110.0 + spins.to_double()))
    connected = client.poll_connect().unwrap()
    spins += 1
  }
  assert_true(connected)
  assert_eq(host.client_count(), 1)

  // Send Hello RPC over WsDevtoolsClient and verify reply via DevtoolsWsHost::poll
  let hello_payload = @rpc.schema_binary_encode_layout(
    @devtools.hello_request(),
    @rpc.SchemaBinaryValue::Rec([
      (691317607U, @rpc.SchemaBinaryValue::Int(1)),
      (
        1508557503U,
        @rpc.SchemaBinaryValue::Arr([@rpc.SchemaBinaryValue::Str("elements")]),
      ),
      (2139599045U, @rpc.SchemaBinaryValue::Str("fp-ws-host")),
      (3088387913U, @rpc.SchemaBinaryValue::Str("test-ws-host")),
    ]),
  ).unwrap()
  let wire : @rpc.RpcWireMessage = @rpc.RpcWireMessage::Request({
    id: String("ws-host-hello-1"),
    tag: "Hello",
    payload: hello_payload,
    headers: [],
    is_notification: false,
    trace_id: None,
    span_id: None,
    sampled: None,
  })
  client.send_wire_frame(wire.encode().unwrap()).unwrap()

  let mut got_exit = false
  let mut poll_spins = 0
  while !got_exit && poll_spins < 200 {
    ignore(host.poll(now_ms=400.0 + poll_spins.to_double() * 5.0))
    let frames = client.poll_wire_frames().unwrap()
    for f in frames {
      match @rpc.RpcWireMessage::decode(f) {
        Ok(@rpc.RpcWireMessage::Exit(_, _)) => got_exit = true
        _ => ()
      }
    }
    poll_spins += 1
  }
  assert_true(got_exit)

  // Trigger notify_frame after throttle window elapsed -> surface seed updates
  let before_seed = seed_counter.val
  host.notify_frame(now_ms=1000.0)
  assert_true(seed_counter.val > before_seed)

  client.close()
  host.close()
  // Idempotent close should not crash
  host.close()
  kernel.dispose()
}
