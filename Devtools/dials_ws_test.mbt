///|
/// Native loopback E2E: a `DevtoolsWsHost` serving a Dials store and a
/// `DevtoolsDialsClient` console tuning it remotely.

///|
fn pump(
  host : @devtools.DevtoolsWsHost[Int32],
  client : @devtools.DevtoolsDialsClient,
  until : () -> Bool,
) -> Bool {
  let mut spins = 0
  while !until() && spins < 400 {
    ignore(host.poll(now_ms=spins.to_double()))
    ignore(client.poll())
    spins += 1
  }
  until()
}

///|
test "remote dials console fetches, edits, and follows a live store" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=320.0,
    viewport_h=200.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())
  kernel.flush()
  let store = @dials.DialStore::new()
  let h = store.register(
    @dials.panel("scene", "Scene", [
      @dials.slider("speed", 1.0, min=0.0, max=4.0, step=0.5),
      @dials.select("ink", "amber", [("amber", "Amber"), ("mono", "Mono")]),
      @dials.action("respawn"),
    ]),
  )
  let host = @devtools.DevtoolsWsHost::start(
    kernel,
    port=0,
    app_id="dev.opraying.dials.test",
    app_name="DialsTest",
    platform="macos",
    announce=false,
    dials=Some(store),
  ).unwrap()
  let client = @devtools.DevtoolsDialsClient::connect(
    port=host.bound_port(),
    client_name="studio-test",
  ).unwrap()
  let changes = Ref(0)
  let _ = client.on_change(fn() { changes.val += 1 })
  // handshake + GetDials
  assert_true(pump(host, client, fn() { client.snapshot() is Some(_) }))
  assert_true(store.remote_attached())
  let panels = client.panels()
  assert_eq(panels.length(), 1)
  assert_eq(panels[0].name, "Scene")
  assert_eq(panels[0].value("speed"), Some(Num(1.0)))
  // remote edit: optimistic mirror, then the host clamps/snaps and pushes back
  let fired = Ref(0)
  let _ = h.on_action("respawn", fn() { fired.val += 1 })
  assert_eq(
    client.send(
      SetValue(panel_id="scene", path="speed", value=Num(2.4), phase=Commit),
    ),
    Ok(true),
  )
  assert_eq(client.panels()[0].value("speed"), Some(Num(2.4)))
  assert_true(pump(host, client, fn() { h.num("speed") == 2.5 }))
  assert_true(
    pump(host, client, fn() {
      client.panels()[0].value("speed") == Some(Num(2.5))
    }),
  )
  ignore(client.send(TriggerAction(panel_id="scene", path="respawn")))
  assert_true(pump(host, client, fn() { fired.val == 1 }))
  // local app edits are pushed to the console
  ignore(h.set_str("ink", "mono"))
  assert_true(
    pump(host, client, fn() {
      client.panels()[0].value("ink") == Some(StrVal("mono"))
    }),
  )
  assert_true(pump(host, client, fn() { client.panels()[0].can_undo }))
  // undo over the wire
  ignore(client.send(Undo(panel_id="scene")))
  assert_true(pump(host, client, fn() { h.str("ink") == "amber" }))
  // invalid command surfaces an error without touching the store
  ignore(
    client.send(
      SetValue(panel_id="scene", path="nope", value=Num(1.0), phase=Commit),
    ),
  )
  assert_true(pump(host, client, fn() { client.last_error() != "" }))
  assert_true(changes.val > 0)
  // detaching clears the remote marker
  client.close()
  assert_true(pump(host, client, fn() { !store.remote_attached() }))
  host.close()
  kernel.dispose()
}
