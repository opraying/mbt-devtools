///|
priv struct StubDiagnosticsSource {
  enabled : Bool
}

///|
impl Diagnostics for StubDiagnosticsSource with fn snapshot(self, query) {
  let tag = match query {
    HostJournal => "host-journal"
    RuntimeConfiguration => "runtime-config"
    ExportMetrics => "otlp-metrics"
  }
  Ok("\{tag}:enabled=\{self.enabled}")
}

///|
impl Diagnostics for StubDiagnosticsSource with fn publish_frame(
  _self,
  _frame,
  _flags,
) {
  Ok(())
}

///|
impl Diagnostics for StubDiagnosticsSource with fn service(self) {
  Ok(self.enabled)
}

///|
priv struct StubDiagnosticsHost {
  services : Array[DiagnosticsService]
}

///|
impl DiagnosticsCapHost for StubDiagnosticsHost with fn install_diagnostics_service(
  self,
  svc,
) {
  self.services.push(svc)
  Ok(())
}

///|
test "install_diagnostics_on exposes lifecycle-guarded service and smokes pass" {
  let host : StubDiagnosticsHost = { services: [], }
  let source : StubDiagnosticsSource = { enabled: true, }
  assert_eq(install_diagnostics_on(host, source), Ok(()))
  assert_eq(host.services.length(), 1)
  let svc = host.services[0]
  assert_eq(svc.name, "diagnostics")
  assert_eq(
    (svc.dispatch)("host", []),
    Ok(@HostValue.HostRet::Str("host-journal:enabled=true")),
  )
  assert_eq(
    (svc.dispatch)("runtime", []),
    Ok(@HostValue.HostRet::Str("runtime-config:enabled=true")),
  )
  assert_eq(
    (svc.dispatch)("otlp", []),
    Ok(@HostValue.HostRet::Str("otlp-metrics:enabled=true")),
  )
  assert_eq((svc.dispatch)("debugger", []), Ok(@HostValue.HostRet::Bool(true)))
  assert_true((svc.dispatch)("unknown", []) is Err(_))
  assert_eq((svc.stop)(), Ok(()))
  assert_eq((svc.dispatch)("host", []), Err("diagnostic target retired"))

  assert_true(devtools_hello_roundtrip_smoke() is Ok(_))
  assert_true(rpc_devtools_native_smoke() is Ok(_))
  assert_true(rpc_devtools_product_smoke() is Ok(_))
  assert_true(rpc_devtools_trees_smoke() is Ok(_))
} ///|

///|
test "resolve_kernel_frame and publish_kernel_trees read the ui-host kernel" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=400.0,
    viewport_h=300.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())
  let panel = kernel.create_node(VStack)
  let label = kernel.create_node(Label)
  kernel.insert_before(panel, label)
  kernel.insert_before(kernel.root_id(), panel)
  kernel.flush()
  assert_true(resolve_kernel_frame(kernel, panel) is Some(_))
  assert_true(resolve_kernel_frame(kernel, label) is Some(_))
  assert_true(resolve_kernel_frame(kernel, 8888) is None)
  let trees = MemoryTreeSource::new()
  publish_kernel_trees(trees, kernel, "primary", 7L)
  match TreeSource::snapshot(trees, "primary", "layout") {
    Ok(Some(snap)) => {
      assert_eq(snap.frame, 7L)
      assert_eq(snap.rows.length(), 3)
      assert_eq(snap.rows[2].depth, 2)
      assert_eq(snap.rows[2].parent_id, panel.to_int64())
    }
    _ => fail("expected kernel tree snapshot")
  }
  let stats = protocol_stats_sample()
  assert_eq(stats.frame, 7)
  assert_eq(stats.nodes, 3)
}
