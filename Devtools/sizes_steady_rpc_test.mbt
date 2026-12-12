///|
fn sizes_rpc_fixture() -> (
  @UiHost.UiHostSession[Int32],
  @devtools.UiHostDevtools[Int32],
  Int32,
) {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=320.0,
    viewport_h=240.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())
  kernel.begin_batch()
  let root = kernel.create_node(VStack)
  kernel.set_class(root, "flex flex-col w-[320px] h-[240px] bg-white p-2")
  let panel = kernel.create_node(VStack)
  kernel.set_prop(panel, TestId("rpc-panel"))
  kernel.set_class(panel, "w-[100px] h-[24px] bg-blue-500")
  kernel.insert_before(kernel.root_id(), root)
  kernel.insert_before(root, panel)
  kernel.end_batch()
  let agent = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.devtools.sizes-rpc",
    app_name="SizesRpc",
    platform="headless",
    target="primary",
  )
  (kernel, agent, panel)
}

///|
fn run_craft_audit_rpc(agent : @devtools.UiHostDevtools[Int32]) -> Int32 {
  match agent.handle_extended_unary("RunCraftAudit", b"") {
    Some(Ok(_)) => agent.sizes_steady_summary().total_faults
    _ => -1
  }
}

///|
test "RunCraftAudit re-baselines SizesSteady across frame gaps" {
  let (kernel, agent, panel) = sizes_rpc_fixture()
  agent.sync_frame(10L)
  assert_eq(run_craft_audit_rpc(agent), 0)

  // A layout change between two audits many frames apart (a scroll, a tab
  // switch) is not a single-frame jump.
  kernel.set_class(panel, "w-[100px] h-[184px] bg-blue-500")
  kernel.flush()
  agent.sync_frame(250L)
  assert_eq(run_craft_audit_rpc(agent), 0)
  // Repeated audits of one frame (several clients connecting) stay clean.
  assert_eq(run_craft_audit_rpc(agent), 0)
  assert_eq(agent.telemetry().sizes_steady_faults, 0)

  agent.detach()
  kernel.dispose()
}

///|
test "RunCraftAudit still reports a jump between consecutive frames" {
  let (kernel, agent, panel) = sizes_rpc_fixture()
  agent.sync_frame(10L)
  assert_eq(run_craft_audit_rpc(agent), 0)
  agent.sync_frame(11L)
  assert_eq(run_craft_audit_rpc(agent), 0)

  kernel.set_class(panel, "w-[100px] h-[84px] bg-blue-500")
  kernel.flush()
  agent.sync_frame(12L)
  let summary = agent.check_sizes_steady_at_frame()
  // Frame 11 -> 12 is a consecutive step, so the +60px height is a jump.
  assert_true(summary.jump_faults >= 1)
  assert_true(summary.latest_step_faults >= 1)
  assert_true(agent.telemetry().sizes_steady_faults >= 1)

  agent.detach()
  kernel.dispose()
}
