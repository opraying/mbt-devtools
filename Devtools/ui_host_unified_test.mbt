///|
/// Unified Phase 4 tests for `UiHostDevtools[Int32]` across `native+js`:
/// Reactive Graph + CausalRing + strict read-guard + Fabric WorkMeter +
/// InputTape + step_frame + run_audit (with overlay fault highlight) +
/// check_layout_parity + FilmRecorder capture + Diagnostics + ProtocolStats.

///|
test "UiHostDevtools unified telemetry, reactive causal/read-guard, audit highlight, tape, film, and RpcPipes" {
  let g = @reactive.Graph::new()
  g.enable_causal()
  let causal = g.causal_ring()
  let sig = g.signal(1)
  let memo = g.memo(() => sig.get() * 2)
  assert_eq(memo.get(), 2)
  let _root_cause = causal.record_root_fact(Input, label="user:click")
  let _conseq = causal.record_consequence(StateChange, label="sig=2")
  ignore(sig.set(2))
  assert_eq(memo.get(), 4)

  // Trigger strict read-guard untracked violation recording cleanly
  let guard_log : Array[String] = []
  g.with_strict_read_guard(fn() { ignore(sig.get()) }, on_violation=fn(u) {
    guard_log.push("untracked:\{u.node_id}:\{u.kind}")
  })
  assert_true(guard_log.length() >= 1)
  let guard_json = @devtools.reactive_read_guard_json(guard_log)
  assert_true(guard_json.contains("\"count\":"))
  let causal_json = @devtools.reactive_causal_json(causal)
  assert_true(causal_json.contains("user:click"))
  assert_true(causal_json.contains("sig=2"))

  let wm = @fabric.WorkMeter::new(enabled=true)
  wm.begin_seg_at(100L)
  wm.bump(Effects, delta=3L)
  ignore(wm.end_seg_at(250L))
  wm.record_layout_frame(rebuilt=true, repainted=true)
  wm.record_quiet_frame()

  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=640.0,
    viewport_h=480.0,
  )
  let kernel = @UiHost.UiHostSession::new(mock.host_ops())
  let clicks : Array[String] = []

  kernel.begin_batch()
  let root = kernel.create_node(VStack)
  kernel.set_class(root, "flex flex-col w-full h-full p-4 gap-2")
  let save_btn = kernel.create_node(Button)
  kernel.set_prop(save_btn, Title("Save"))
  kernel.set_prop(save_btn, TestId("save-btn"))
  kernel.set_event_listener(
    save_btn,
    has_events=true,
    Some(fn(ev) { if ev is Press { clicks.push("save") } }),
  )
  // Deliberately leave an unnamed interactive RowButton so run_audit catches & highlights it
  let unnamed_btn = kernel.create_node(RowButton)
  kernel.set_class(unnamed_btn, "w-24 h-8")
  kernel.set_prop(unnamed_btn, TestId("unnamed-action"))
  kernel.insert_before(kernel.root_id(), root)
  kernel.insert_before(root, save_btn)
  kernel.insert_before(root, unnamed_btn)
  kernel.end_batch()

  let agent = @devtools.UiHostDevtools::new(
    kernel,
    app_id="dev.holt.unified",
    app_name="UnifiedStudio",
    platform="headless",
    target="primary",
    cdp_attached=true,
    graph=Some(g),
    causal=Some(causal),
    work_meter=Some(wm),
  )

  // Dispatch InputTape + verify start/stop live tape recording
  agent.start_recording_tape()
  kernel.emit_node_event(save_btn, Press)
  let recorded_tape = agent.stop_recording_tape()
  assert_eq(recorded_tape.length(), 1)

  let replay_tape = @HostTesting.InputTape::new()
  replay_tape.click("save-btn")
  assert_eq(agent.dispatch_input_tape(replay_tape), 1)
  assert_eq(clicks, ["save", "save"])

  // Step frame + honor DebugSession pause/step gate
  @devtools.debug_pause(true)
  let paused_snap = agent.step_frame(dt_ms=16.6667)
  let paused_frame = paused_snap.frame
  @devtools.debug_step()
  let stepped_snap = agent.step_frame(dt_ms=16.6667)
  assert_eq(stepped_snap.frame, paused_frame + 1L)
  @devtools.debug_pause(false)

  // Audit highlights the unnamed interactive node on overlay
  let audit = agent.run_audit(highlight_first=true)
  assert_eq(audit.unnamed_press_faults.length(), 1)
  assert_eq(@devtools.InspectOverlay::node_id(agent.overlay()), unnamed_btn)

  // Layout cache parity check
  let diffs = agent.check_layout_parity()
  assert_eq(diffs.length(), 0)

  // Diagnostics ExportMetrics + HostJournal + RuntimeConfiguration
  let diag = agent.diagnostics()
  diag.record_untracked_violation(guard_log[0])
  let metrics_json = @devtools.Diagnostics::snapshot(diag, ExportMetrics).unwrap()
  assert_true(metrics_json.contains("\"workMeter\":"))
  assert_true(metrics_json.contains("\"reactive\":"))
  assert_true(metrics_json.contains("\"causal\":"))
  assert_true(metrics_json.contains("\"unnamedPress\":1"))

  let journal_json = @devtools.Diagnostics::snapshot(diag, HostJournal).unwrap()
  assert_true(journal_json.contains("unnamed-action"))
  assert_true(journal_json.contains("user:click"))
  assert_true(journal_json.contains("untracked:"))

  let runtime_json = @devtools.Diagnostics::snapshot(diag, RuntimeConfiguration).unwrap()
  assert_true(runtime_json.contains("\"appId\":\"dev.holt.unified\""))

  // ProtocolStats receives synced counters & DevStats over RpcPipes returns them
  let hub_h = agent.pipes().open(@devtools.rpc_hub_endpoint).unwrap()
  let empty_payload = @rpc.schema_binary_encode_layout(
    @rpc.SchemaBinaryLayout::Undefined,
    @rpc.SchemaBinaryValue::Undefined,
  ).unwrap()
  let dev_stats_hole = encode_and_call_schema(
    agent.pipes(),
    hub_h,
    "u-stats",
    "DevStats",
    empty_payload,
  ).unwrap()
  let seen_keys : Map[String, String] = Map([])
  match
    @rpc.schema_binary_decode_layout(
      @devtools.stats_dev_stats_exit(),
      dev_stats_hole,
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
                  ) => seen_keys.set(k, v)
                  _ => ()
                }
              _ => ()
            }
          }
        _ => fail("expected entries in DevStats Exit")
      }
    _ => fail("expected ExitOk from DevStats")
  }
  assert_eq(seen_keys.get("nodes"), Some(kernel.node_count().to_string()))
  assert_eq(seen_keys.get("audit.unnamed_press"), Some("1"))
  assert_eq(seen_keys.get("fabric.layout_passes"), Some("1"))
  assert_eq(seen_keys.get("reactive.active_nodes"), Some("2"))

  // FilmRecorder capture step with RGBA pixel diff
  let recorder : @HostTesting.FilmRecorder[Int32] = @HostTesting.FilmRecorder::new(
    kernel,
  )
  let px0 = Bytes::make(4 * 2 * 4, b'\x10')
  let px1 = Bytes::make(4 * 2 * 4, b'\x90')
  let f0 = agent.capture_film_step(
    recorder,
    "f0",
    dt_ms=0.0,
    rgba=px0,
    width=4,
    height=2,
    png_path="/tmp/u0.png",
  )
  let f1 = agent.capture_film_step(
    recorder,
    "f1",
    dt_ms=16.6667,
    rgba=px1,
    width=4,
    height=2,
    png_path="/tmp/u1.png",
  )
  assert_eq(f0.changed_pixels, 0)
  assert_eq(f1.changed_pixels, 8)
  assert_eq(f1.parity_diffs, 0)

  // Fix unnamed button -> re-audit clears faults and clears overlay highlight
  kernel.set_prop(unnamed_btn, Text("Resolve Fault"))
  kernel.flush()
  let clean_audit = agent.run_audit(highlight_first=true)
  assert_eq(clean_audit.fault_count(), 0)
  assert_eq(@devtools.InspectOverlay::node_id(agent.overlay()), 0)

  agent.detach()
  kernel.dispose()
}
