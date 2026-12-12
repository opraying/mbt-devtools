///|
/// Unified DevTools control, craft audit, layout-cache parity, InputTape, and
/// FilmRecorder integration methods on `UiHostDevtools[Node]` + SchemaBinary
/// `Diagnostics` RPC encoding/handling (`DevtoolsHub`).

///|
pub fn diagnostics_query_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Str
}

///|
pub fn diagnostics_snapshot_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    @rpc.SchemaBinaryLayout::Str,
    @rpc.SchemaBinaryLayout::Never,
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
fn parse_diagnostic_query(raw : String) -> DiagnosticQuery {
  match raw {
    "host" | "HostJournal" | "journal" => HostJournal
    "runtime" | "RuntimeConfiguration" | "config" => RuntimeConfiguration
    _ => ExportMetrics
  }
}

///|
fn DevtoolsHub::diagnostics_exit_hole(
  self : DevtoolsHub,
  payload : Bytes,
) -> Result[Bytes, String] {
  let raw_query = match
    @rpc.schema_binary_decode_layout(diagnostics_query_request(), payload) {
    Ok(@rpc.SchemaBinaryValue::Str(s)) => s
    _ => "otlp"
  }
  let query = parse_diagnostic_query(raw_query)
  let text = match self.diagnostics {
    Some(diag) =>
      match diag.snapshot(query) {
        Ok(s) => s
        Err(e) => return Err(e)
      }
    None =>
      return @rpc.schema_binary_encode_layout(
        diagnostics_snapshot_exit(),
        @rpc.SchemaBinaryValue::ExitErr([
          @rpc.SchemaBinaryCauseReason::Die(
            @rpc.SchemaBinaryValue::Json("\"no diagnostics attached\""),
          ),
        ]),
      )
  }
  @rpc.schema_binary_encode_layout(
    diagnostics_snapshot_exit(),
    @rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Str(text)),
  )
}

///|
fn[Node] UiHostDevtools::refresh_telemetry(
  self : UiHostDevtools[Node],
  frame~ : Int64 = self.frame_seq,
) -> UiHostTelemetrySnapshot {
  let parity_diffs = self.diag.latest_parity_diffs.length()
  let contrast_faults = self.diag.latest_contrast_faults.length()
  let unasked_faults = self.diag.latest_unasked_faults.length()
  let focus_visible_faults = self.diag.latest_focus_visible_faults.length()
  let sizes_steady_faults = self.sizes_audit.faults().length()
  let snap = match self.diag.latest_audit {
    Some(audit) =>
      collect_ui_host_telemetry(
        self.kernel,
        frame~,
        work_meter?=self.work_meter,
        graph?=self.graph,
        causal?=self.causal,
        audit~,
        contrast_faults~,
        unasked_faults~,
        focus_visible_faults~,
        sizes_steady_faults~,
        parity_diffs~,
      )
    None =>
      collect_ui_host_telemetry(
        self.kernel,
        frame~,
        work_meter?=self.work_meter,
        graph?=self.graph,
        causal?=self.causal,
        contrast_faults~,
        unasked_faults~,
        focus_visible_faults~,
        sizes_steady_faults~,
        parity_diffs~,
      )
  }
  self.diag.latest_snapshot = snap
  self.diag.sync_graph_violations()
  self.latest_telemetry = snap
  publish_telemetry_to_protocol(
    snap,
    tape_len=self.tape_len,
    paused=debug_paused(),
  )
  snap
}

///|
/// Run automated UI craft audit gates (`light_audit`) and same-frame layout
/// cache parity check (`layout_cache_parity_diffs`), publish telemetry to
/// `ProtocolStats` & `UiHostDiagnostics`, and optionally highlight the first
/// faulty node on `self.overlay`.
pub fn[Node] UiHostDevtools::run_audit(
  self : UiHostDevtools[Node],
  highlight_first~ : Bool = true,
) -> @HostTesting.UiCraftAuditReport {
  let audit = @HostTesting.light_audit(self.kernel)
  let diffs = @HostTesting.layout_cache_parity_diffs(self.kernel)
  self.diag.latest_audit = Some(audit)
  self.diag.latest_parity_diffs = diffs
  let _ = self.refresh_telemetry()
  if highlight_first {
    let mut highlighted = false
    for fault in audit.faults {
      if fault.node_id > 0 {
        InspectOverlay::set_highlight(
          self.overlay,
          fault.node_id,
          NodeFrames::frame_of(self.frames, fault.node_id),
        )
        highlighted = true
        break
      }
    }
    if !highlighted {
      InspectOverlay::clear(self.overlay)
    }
  }
  audit
}

///|
/// Run same-frame differential layout cache parity (`layout_cache_parity_diffs`),
/// record diffs onto `UiHostDiagnostics`, and refresh `ProtocolStats`.
pub fn[Node] UiHostDevtools::check_layout_parity(
  self : UiHostDevtools[Node],
) -> Array[LayoutParityDiff] {
  let diffs = @HostTesting.layout_cache_parity_diffs(self.kernel)
  self.diag.latest_parity_diffs = diffs
  let _ = self.refresh_telemetry()
  diffs
}

///|
/// Advance the session deterministically by `dt_ms` (honoring `DebugSession`
/// pause/step gating via `should_run_guest_turn`), sync kernel/reactive trees,
/// publish telemetry to `ProtocolStats`, and return the updated snapshot.
pub fn[Node] UiHostDevtools::step_frame(
  self : UiHostDevtools[Node],
  dt_ms~ : Double = 16.6667,
) -> UiHostTelemetrySnapshot {
  if should_run_guest_turn() {
    ignore(self.kernel.advance_frame_ms(dt_ms))
    self.frame_seq = self.frame_seq + 1L
    self.sync_frame(self.frame_seq)
    self.latest_telemetry
  } else {
    self.refresh_telemetry()
  }
}

///|
/// Replay a deterministic `@HostTesting.InputTape` against `self.kernel`,
/// update `ProtocolStats`, and return the number of applied steps.
pub fn[Node] UiHostDevtools::dispatch_input_tape(
  self : UiHostDevtools[Node],
  tape : @HostTesting.InputTape,
) -> Int32 {
  let applied = tape.replay(self.kernel)
  self.tape_len = self.tape_len + applied
  self.frame_seq = self.frame_seq + 1L
  self.sync_frame(self.frame_seq)
  applied
}

///|
/// Begin recording live `UiHostSession` events into a deterministic `InputTape`.
pub fn[Node] UiHostDevtools::start_recording_tape(
  self : UiHostDevtools[Node],
) -> Unit {
  match self.recording_tape {
    Some((_, unsub)) => unsub()
    None => ()
  }
  let tape = @HostTesting.InputTape::new()
  let unsub = match self.kernel.device_hub() {
    Some(hub) => tape.record(self.kernel, device_hub=hub)
    None => tape.record(self.kernel)
  }
  self.recording_tape = Some((tape, unsub))
}

///|
/// Stop active `InputTape` recording, update `ProtocolStats`, and return it.
pub fn[Node] UiHostDevtools::stop_recording_tape(
  self : UiHostDevtools[Node],
) -> @HostTesting.InputTape {
  match self.recording_tape {
    Some((tape, unsub)) => {
      unsub()
      self.recording_tape = None
      self.last_recorded_tape = Some(tape)
      self.tape_len = tape.length()
      let _ = self.refresh_telemetry()
      tape
    }
    None => @HostTesting.InputTape::new()
  }
}

///|
/// Capture a deterministic `FilmRecorder` step (automatically pulling RGBA
/// frame bytes from `serve_frames` if `rgba` is `None`), computing pixel diff
/// & non-uniform pixel counts, auditing craft/parity, and updating telemetry.
pub fn[Node] UiHostDevtools::capture_film_step(
  self : UiHostDevtools[Node],
  recorder : @HostTesting.FilmRecorder[Node],
  label : String,
  dt_ms~ : Double = 16.6667,
  rgba? : Bytes,
  width~ : Int32 = 0,
  height~ : Int32 = 0,
  png_path~ : String = "",
) -> @HostTesting.FilmFrameReport {
  let (eff_rgba, eff_w, eff_h) : (Bytes?, Int32, Int32) = match rgba {
    Some(bs) => (Some(bs), width, height)
    None =>
      match self.serve_frames {
        Some(sf) =>
          match sf.capture(Some(1L), "rgba") {
            Ok(cf) =>
              (
                Some(cf.bytes),
                if width > 0 {
                  width
                } else {
                  cf.width
                },
                if height > 0 {
                  height
                } else {
                  cf.height
                },
              )
            Err(_) => (None, width, height)
          }
        None => (None, width, height)
      }
  }
  let (changed_pixels, total_pixels, changed_pct, non_uniform_pixels) = match
    eff_rgba {
    Some(curr) if eff_w > 0 && eff_h > 0 => {
      let nu = @HostTesting.count_non_uniform_rgba(curr, eff_w, eff_h)
      let tot = eff_w * eff_h
      let (cp, pct) = match self.prev_film_rgba {
        Some(prev) => {
          let d = @HostTesting.diff_rgba_frames_resized(
            prev,
            self.prev_film_w,
            self.prev_film_h,
            curr,
            eff_w,
            eff_h,
          )
          (d.changed_pixels, d.changed_pct)
        }
        None => (0, 0.0)
      }
      self.prev_film_rgba = Some(curr)
      self.prev_film_w = eff_w
      self.prev_film_h = eff_h
      (cp, tot, pct, nu)
    }
    _ => (0, 0, 0.0, 0)
  }
  let report = recorder.capture(
    dt_ms~,
    label~,
    measure_relayout=true,
    png_path~,
    changed_pixels~,
    total_pixels~,
    changed_pct~,
    non_uniform_pixels~,
  )
  self.frame_seq = self.frame_seq + 1L
  let _ = self.refresh_telemetry(frame=self.frame_seq)
  report
}

///|
pub fn[Node] UiHostDevtools::diagnostics(
  self : UiHostDevtools[Node],
) -> UiHostDiagnostics {
  self.diag
}

///|
pub fn[Node] UiHostDevtools::telemetry(
  self : UiHostDevtools[Node],
) -> UiHostTelemetrySnapshot {
  self.latest_telemetry
}

///|
/// Combined craft audit report covering `light_audit`, `contrast_faults`,
/// `unasked_frame_faults`, and `focus_visible_faults`.
#derive(Eq, Debug)
pub(all) struct ExtendedCraftAudit {
  light : @HostTesting.UiCraftAuditReport
  contrast_faults : Array[@HostTesting.ContrastFault]
  unasked_faults : Array[@HostTesting.UiCraftFault]
  focus_visible_faults : Array[@HostTesting.UiCraftFault]
  total_faults : Int32
}

///|
pub fn ExtendedCraftAudit::format_summary(self : ExtendedCraftAudit) -> String {
  "ExtendedCraftAudit(total=\{self.total_faults}, light=\{self.light.fault_count()}, contrast=\{self.contrast_faults.length()}, unasked=\{self.unasked_faults.length()}, focus_visible=\{self.focus_visible_faults.length()})"
}

///|
/// Summary of cross-frame `SizesSteadyAudit` results tracked by `UiHostDevtools`.
#derive(Eq, Debug)
pub(all) struct SizesSteadySummary {
  total_faults : Int32
  latest_step_faults : Int32
  jump_faults : Int32
  velocity_spike_faults : Int32
  reversal_faults : Int32
  faults : Array[@HostTesting.SizesFault]
}

///|
pub fn SizesSteadySummary::format_summary(self : SizesSteadySummary) -> String {
  "SizesSteadySummary(total=\{self.total_faults}, latest_step=\{self.latest_step_faults}, jump=\{self.jump_faults}, velocity_spike=\{self.velocity_spike_faults}, reversal=\{self.reversal_faults})"
}

///|
fn build_sizes_steady_summary(
  all_faults : Array[@HostTesting.SizesFault],
  step_faults : Array[@HostTesting.SizesFault],
) -> SizesSteadySummary {
  let mut jumps = 0
  let mut spikes = 0
  let mut reversals = 0
  for f in all_faults {
    match f.kind {
      Jump => jumps += 1
      VelocitySpike => spikes += 1
      Reversal => reversals += 1
    }
  }
  {
    total_faults: all_faults.length(),
    latest_step_faults: step_faults.length(),
    jump_faults: jumps,
    velocity_spike_faults: spikes,
    reversal_faults: reversals,
    faults: all_faults,
  }
}

///|
/// Run `HostTesting::contrast_faults(min_ratio~)` against `self.kernel` and
/// sync counts into `UiHostDiagnostics` & `ProtocolStats`.
pub fn[Node] UiHostDevtools::check_contrast(
  self : UiHostDevtools[Node],
  min_ratio~ : Double = 3.0,
) -> Array[@HostTesting.ContrastFault] {
  let faults = @HostTesting.contrast_faults(self.kernel, min_ratio~)
  self.diag.latest_contrast_faults = faults
  let _ = self.refresh_telemetry()
  faults
}

///|
/// Run `HostTesting::unasked_frame_faults(frames~, dt_ms~)` against
/// `self.kernel` and sync counts into `UiHostDiagnostics` & `ProtocolStats`.
pub fn[Node] UiHostDevtools::check_unasked_frames(
  self : UiHostDevtools[Node],
  frames~ : Int32 = 3,
  dt_ms~ : Double = 16.6667,
) -> Array[@HostTesting.UiCraftFault] {
  let faults = @HostTesting.unasked_frame_faults(self.kernel, frames~, dt_ms~)
  self.diag.latest_unasked_faults = faults
  let _ = self.refresh_telemetry()
  faults
}

///|
/// Run `HostTesting::focus_visible_faults(min_visible_px~)` against
/// `self.kernel` and sync counts into `UiHostDiagnostics` & `ProtocolStats`.
pub fn[Node] UiHostDevtools::check_focus_visible(
  self : UiHostDevtools[Node],
  min_visible_px~ : Double = 1.0,
) -> Array[@HostTesting.UiCraftFault] {
  let faults = @HostTesting.focus_visible_faults(self.kernel, min_visible_px~)
  self.diag.latest_focus_visible_faults = faults
  let _ = self.refresh_telemetry()
  faults
}

///|
/// Run full craft audit (`light_audit`, `contrast_faults`, `unasked_frame_faults`,
/// `focus_visible_faults`) plus same-frame `layout_cache_parity_diffs`, sync
/// diagnostics & `ProtocolStats`, and optionally highlight the first fault.
pub fn[Node] UiHostDevtools::run_extended_audit(
  self : UiHostDevtools[Node],
  min_contrast_ratio~ : Double = 3.0,
  unasked_frames~ : Int32 = 3,
  dt_ms~ : Double = 16.6667,
  min_visible_px~ : Double = 1.0,
  highlight_first~ : Bool = true,
) -> ExtendedCraftAudit {
  let light = @HostTesting.light_audit(self.kernel)
  let contrast_faults = @HostTesting.contrast_faults(
    self.kernel,
    min_ratio=min_contrast_ratio,
  )
  let unasked_faults = @HostTesting.unasked_frame_faults(
    self.kernel,
    frames=unasked_frames,
    dt_ms~,
  )
  let focus_visible_faults = @HostTesting.focus_visible_faults(
    self.kernel,
    min_visible_px~,
  )
  let diffs = @HostTesting.layout_cache_parity_diffs(self.kernel)
  self.diag.latest_audit = Some(light)
  self.diag.latest_contrast_faults = contrast_faults
  self.diag.latest_unasked_faults = unasked_faults
  self.diag.latest_focus_visible_faults = focus_visible_faults
  self.diag.latest_parity_diffs = diffs
  let _ = self.refresh_telemetry()
  if highlight_first {
    let mut target_id = 0
    for fault in light.faults {
      if fault.node_id > 0 {
        target_id = fault.node_id
        break
      }
    }
    if target_id == 0 {
      for cf in contrast_faults {
        if cf.node_id > 0 {
          target_id = cf.node_id
          break
        }
      }
    }
    if target_id == 0 {
      for uf in unasked_faults {
        if uf.node_id > 0 {
          target_id = uf.node_id
          break
        }
      }
    }
    if target_id == 0 {
      for ff in focus_visible_faults {
        if ff.node_id > 0 {
          target_id = ff.node_id
          break
        }
      }
    }
    if target_id > 0 {
      InspectOverlay::set_highlight(
        self.overlay,
        target_id,
        NodeFrames::frame_of(self.frames, target_id),
      )
    } else {
      InspectOverlay::clear(self.overlay)
    }
  }
  let total_faults = light.fault_count() +
    contrast_faults.length() +
    unasked_faults.length() +
    focus_visible_faults.length()
  {
    light,
    contrast_faults,
    unasked_faults,
    focus_visible_faults,
    total_faults,
  }
}

///|
/// Return the underlying `@HostTesting.SizesSteadyAudit` tracker.
pub fn[Node] UiHostDevtools::sizes_steady_audit(
  self : UiHostDevtools[Node],
) -> @HostTesting.SizesSteadyAudit {
  self.sizes_audit
}

///|
/// Step `SizesSteadyAudit` at `t_ms` (defaulting to `+16.6667 ms` per call),
/// sync faults into `UiHostDiagnostics` & `ProtocolStats`, and return summary.
pub fn[Node] UiHostDevtools::check_sizes_steady(
  self : UiHostDevtools[Node],
  t_ms? : Double,
  input_active~ : Bool = false,
) -> SizesSteadySummary {
  let eff_t = match t_ms {
    Some(t) => {
      self.sizes_time_ms = t
      t
    }
    None => {
      self.sizes_time_ms = self.sizes_time_ms + 16.6667
      self.sizes_time_ms
    }
  }
  let step_faults = self.sizes_audit.step(self.kernel, eff_t, input_active~)
  let all_faults = self.sizes_audit.faults()
  self.latest_sizes_step_faults = step_faults
  self.diag.latest_sizes_faults = all_faults
  let _ = self.refresh_telemetry()
  build_sizes_steady_summary(all_faults, step_faults)
}

///|
/// Step `SizesSteadyAudit` for an on-demand audit (`RunCraftAudit`) of the
/// current frame. The gate is frame-to-frame: only a sample taken on the frame
/// right after the previous sample is compared. Audits arrive whenever a client
/// asks (connect, refresh), usually many frames apart; comparing those as one
/// 16.7 ms step reported every legitimate layout change in between (a scroll, a
/// tab switch) as a jump plus a velocity spike. After a gap, or on the same
/// frame, the sample re-baselines without faults.
pub fn[Node] UiHostDevtools::check_sizes_steady_at_frame(
  self : UiHostDevtools[Node],
) -> SizesSteadySummary {
  let frame = self.frame_seq
  let consecutive = match self.sizes_rpc_frame {
    Some(prev) => frame == prev + 1L
    None => false
  }
  self.sizes_rpc_frame = Some(frame)
  self.check_sizes_steady(input_active=!consecutive)
}

///|
/// Return the current `SizesSteadySummary` without advancing `SizesSteadyAudit`.
pub fn[Node] UiHostDevtools::sizes_steady_summary(
  self : UiHostDevtools[Node],
) -> SizesSteadySummary {
  build_sizes_steady_summary(
    self.sizes_audit.faults(),
    self.latest_sizes_step_faults,
  )
}

///|
fn decode_extended_json_payload(payload : Bytes) -> Json {
  if payload.length() == 0 {
    return Json::object(Map([]))
  }
  let raw_str = match
    @rpc.schema_binary_decode_layout(@rpc.SchemaBinaryLayout::Str, payload) {
    Ok(@rpc.SchemaBinaryValue::Str(s)) => s
    _ =>
      match
        @rpc.schema_binary_decode_layout(
          @rpc.SchemaBinaryLayout::Undefined,
          payload,
        ) {
        Ok(_) => ""
        _ => @utf8.decode_lossy(payload[:])
      }
  }
  let trimmed = raw_str.trim().to_owned()
  if trimmed == "" {
    return Json::object(Map([]))
  }
  @json.parse(trimmed) catch {
    _ => Json::object(Map([]))
  }
}

///|
fn encode_extended_json_exit(json_text : String) -> Result[Bytes, String] {
  @rpc.schema_binary_encode_layout(
    diagnostics_snapshot_exit(),
    @rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Str(json_text)),
  )
}

///|
fn json_int_or(
  obj : Map[String, Json],
  key : String,
  fallback : Int32,
) -> Int32 {
  match obj.get(key) {
    Some(Number(n, ..)) => n.to_int()
    _ => fallback
  }
}

///|
fn json_num_or(
  obj : Map[String, Json],
  key : String,
  fallback : Double,
) -> Double {
  match obj.get(key) {
    Some(Number(n, ..)) => n
    _ => fallback
  }
}

///|
fn json_str_or(
  obj : Map[String, Json],
  key : String,
  fallback : String,
) -> String {
  match obj.get(key) {
    Some(String(s)) => s
    _ => fallback
  }
}

///|
fn json_bool_or(obj : Map[String, Json], key : String, fallback : Bool) -> Bool {
  match obj.get(key) {
    Some(True) => true
    Some(False) => false
    _ => fallback
  }
}

///|
fn json_i64_or(
  obj : Map[String, Json],
  key : String,
  fallback : Int64,
) -> Int64 {
  match obj.get(key) {
    Some(Number(n, ..)) => n.to_int64()
    _ => fallback
  }
}

///|
fn env_state_json(env : DevtoolsEnvState, version : Int32) -> String {
  let obj : Map[String, Json] = Map([])
  obj["ok"] = Json::boolean(true)
  obj["version"] = Json::number(version.to_double())
  obj["color_scheme"] = Json::string(env.color_scheme)
  obj["reduce_motion"] = Json::boolean(env.reduce_motion)
  obj["layout_direction"] = Json::string(env.layout_direction)
  obj["motion_scale"] = Json::number(env.motion_scale)
  obj["safe_area_top"] = Json::number(env.safe_area_top)
  obj["safe_area_bottom"] = Json::number(env.safe_area_bottom)
  obj["locale"] = Json::string(env.locale)
  Json::object(obj).stringify()
}

///|
fn make_audit_fault_json(
  category : String,
  node_id : Int32,
  testid : String,
  message : String,
) -> Json {
  let o : Map[String, Json] = Map([])
  o["category"] = Json::string(category)
  o["node_id"] = Json::number(node_id.to_double())
  o["testid"] = Json::string(testid)
  o["message"] = Json::string(message)
  Json::object(o)
}

///|
fn prop_str_any(
  props : Map[String, @UiHostCore.HostProp],
  keys : Array[String],
) -> String {
  for key in keys {
    match props.get(key) {
      Some(CustomProp(_, Str(s))) if s != "" => return s
      Some(TestId(s)) if s != "" => return s
      Some(Text(s)) if s != "" => return s
      Some(Title(s)) if s != "" => return s
      _ => ()
    }
  }
  ""
}

///|
fn prop_bool_any(
  props : Map[String, @UiHostCore.HostProp],
  keys : Array[String],
) -> Bool? {
  for key in keys {
    match props.get(key) {
      Some(CustomProp(_, Bool(b))) => return Some(b)
      Some(CustomProp(_, Str("true"))) => return Some(true)
      Some(CustomProp(_, Str("false"))) => return Some(false)
      Some(Checked(b)) => return Some(b)
      _ => ()
    }
  }
  None
}

///|
fn chrome_mode_label(mode : @FabricStyle.ChromeMode) -> String {
  match mode {
    Styled => "styled"
    System(_) => "system"
  }
}

///|
fn pointer_events_label(pe : @FabricStyle.PointerEventsMode?) -> String {
  match pe {
    None => "auto"
    Some(Auto) => "auto"
    Some(BoxNone) => "box-none"
    Some(BoxOnly) => "box-only"
    Some(None_) => "none"
  }
}

///|
fn split_ws_classes(raw : String) -> Array[Json] {
  let out : Array[Json] = []
  let cur = StringBuilder()
  for ch in raw {
    if ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' {
      let tok = cur.to_string()
      if tok != "" {
        out.push(Json::string(tok))
        cur.reset()
      }
    } else {
      cur.write_char(ch)
    }
  }
  let tail = cur.to_string()
  if tail != "" {
    out.push(Json::string(tail))
  }
  out
}

///|
fn[Node] build_node_styles_json(
  kernel : @UiHost.UiHostSession[Node],
  node_id : Int32,
) -> String {
  guard node_id > 0 else {
    let err : Map[String, Json] = Map([])
    err["ok"] = Json::boolean(false)
    err["node_id"] = Json::number(node_id.to_double())
    err["error"] = Json::string("invalid node_id")
    return Json::object(err).stringify()
  }
  guard kernel.get_node(node_id) is Some(live) else {
    let err : Map[String, Json] = Map([])
    err["ok"] = Json::boolean(false)
    err["node_id"] = Json::number(node_id.to_double())
    err["error"] = Json::string("node #\{node_id} not found")
    return Json::object(err).stringify()
  }
  let kind = normalize_node_kind_tag(live.kind.tag())
  let testid = kernel.node_testid_of(node_id).unwrap_or("")
  let text = extract_node_text_preview(live.props)
  let rect = kernel.frame_of_id(node_id)
  let colors = kernel.resolved_visual_colors(node_id)

  let box_obj : Map[String, Json] = Map([])
  match rect {
    Some(r) => {
      box_obj["x"] = Json::number(r.x)
      box_obj["y"] = Json::number(r.y)
      box_obj["w"] = Json::number(r.w)
      box_obj["h"] = Json::number(r.h)
    }
    None => {
      box_obj["x"] = Json::number(0.0)
      box_obj["y"] = Json::number(0.0)
      box_obj["w"] = Json::number(0.0)
      box_obj["h"] = Json::number(0.0)
    }
  }

  let (
    mt,
    mr,
    mb,
    ml,
    bt,
    br,
    bb,
    bl,
    pt,
    pr,
    pb,
    pl,
    gap,
    display_str,
    flex_dir_str,
    align_items_str,
    justify_str,
    overflow_str,
    z_index,
    rl_opacity,
  ) = match live.resolved_layout {
    Some(rl) => {
      let ox = @debug.to_string(rl.overflow_x)
      let oy = @debug.to_string(rl.overflow_y)
      let ov = if ox == oy { ox } else { "\{ox} / \{oy}" }
      (
        rl.margin.top,
        rl.margin.right,
        rl.margin.bottom,
        rl.margin.left,
        rl.border.top,
        rl.border.right,
        rl.border.bottom,
        rl.border.left,
        rl.padding.top,
        rl.padding.right,
        rl.padding.bottom,
        rl.padding.left,
        rl.gap.max(rl.row_gap).max(rl.column_gap),
        @debug.to_string(rl.display),
        @debug.to_string(rl.flex_direction),
        @debug.to_string(rl.align_items),
        @debug.to_string(rl.justify_content),
        ov,
        rl.z_index,
        rl.opacity,
      )
    }
    None =>
      (
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, "unknown",
        "unknown", "unknown", "unknown", "Visible", 0, 1.0,
      )
  }

  let (
    opacity,
    border_radius,
    border_width,
    vis_bt,
    vis_br,
    vis_bb,
    vis_bl,
    vis_fg,
    vis_bg,
    vis_chrome,
    font_size,
    font_weight,
    pe_str,
  ) = match live.committed_visuals {
    Some(vis) => {
      let radius = match vis.view.corner_radii {
        Some(cr) => cr.tl
        None => 0.0
      }
      let (vbt, vbr, vbb, vbl, bw) = match vis.view.border_sides {
        Some(bs) =>
          (
            bs.top_width,
            bs.right_width,
            bs.bottom_width,
            bs.left_width,
            bs.top_width
            .max(bs.right_width)
            .max(bs.bottom_width)
            .max(bs.left_width),
          )
        None => (bt, br, bb, bl, bt.max(br).max(bb).max(bl))
      }
      let fg = if vis.text.color_explicit {
        vis.text.color.to_hex()
      } else {
        ""
      }
      let bg = vis.view.background.to_hex()
      (
        vis.view.opacity,
        radius,
        bw,
        if bt > 0.0 {
          bt
        } else {
          vbt
        },
        if br > 0.0 {
          br
        } else {
          vbr
        },
        if bb > 0.0 {
          bb
        } else {
          vbb
        },
        if bl > 0.0 {
          bl
        } else {
          vbl
        },
        fg,
        bg,
        chrome_mode_label(vis.chrome_mode),
        vis.text.font_size,
        vis.text.font_weight,
        pointer_events_label(vis.view.pointer_events),
      )
    }
    None =>
      (
        rl_opacity,
        0.0,
        bt.max(br).max(bb).max(bl),
        bt,
        br,
        bb,
        bl,
        "",
        "",
        "styled",
        14.0,
        400,
        "auto",
      )
  }

  box_obj["margin_t"] = Json::number(mt)
  box_obj["margin_r"] = Json::number(mr)
  box_obj["margin_b"] = Json::number(mb)
  box_obj["margin_l"] = Json::number(ml)
  box_obj["border_t"] = Json::number(vis_bt)
  box_obj["border_r"] = Json::number(vis_br)
  box_obj["border_b"] = Json::number(vis_bb)
  box_obj["border_l"] = Json::number(vis_bl)
  box_obj["padding_t"] = Json::number(pt)
  box_obj["padding_r"] = Json::number(pr)
  box_obj["padding_b"] = Json::number(pb)
  box_obj["padding_l"] = Json::number(pl)
  box_obj["gap"] = Json::number(gap)

  let (fg_hex, bg_hex, chrome_str, wcag_val) = match colors {
    Some((fg, bg, chrome)) =>
      (
        fg.to_hex(),
        bg.to_hex(),
        chrome_mode_label(chrome),
        Json::number(@HostTesting.wcag_contrast_ratio(fg, bg)),
      )
    None => (vis_fg, vis_bg, vis_chrome, Json::null())
  }

  let comp_obj : Map[String, Json] = Map([])
  comp_obj["display"] = Json::string(display_str)
  comp_obj["flex_direction"] = Json::string(flex_dir_str)
  comp_obj["align_items"] = Json::string(align_items_str)
  comp_obj["justify_content"] = Json::string(justify_str)
  comp_obj["overflow"] = Json::string(overflow_str)
  comp_obj["opacity"] = Json::number(opacity)
  comp_obj["border_radius"] = Json::number(border_radius)
  comp_obj["border_width"] = Json::number(border_width)
  comp_obj["fg_hex"] = Json::string(fg_hex)
  comp_obj["bg_hex"] = Json::string(bg_hex)
  comp_obj["chrome_mode"] = Json::string(chrome_str)
  comp_obj["font_size"] = Json::number(font_size)
  comp_obj["font_weight"] = Json::number(font_weight.to_double())
  comp_obj["z_index"] = Json::number(z_index.to_double())
  comp_obj["pointer_events"] = Json::string(pe_str)

  let role = prop_str_any(live.props, ["custom:role", "role"])
  let aria_label = prop_str_any(live.props, [
    "custom:aria-label", "custom:aria_label", "custom:accessibility_label", "custom:accessibilityLabel",
    "aria-label", "aria_label", "accessibility_label",
  ])
  let aria_checked = match
    prop_bool_any(live.props, [
      "custom:aria-checked", "custom:aria_checked", "aria-checked", "aria_checked",
      "checked",
    ]) {
    Some(b) => Json::boolean(b)
    None => Json::null()
  }
  let default_focusable = match live.kind {
    Button
    | RowButton
    | Checkbox
    | Switch
    | Segmented
    | MenuButton
    | SearchField
    | TextField
    | Slider => true
    _ => false
  }
  let focusable = prop_bool_any(live.props, ["custom:focusable", "focusable"]).unwrap_or(
    default_focusable,
  )
  let default_pressable = match live.kind {
    Button | RowButton | Checkbox | Switch | Segmented | MenuButton => true
    _ => false
  }
  let pressable = live.has_events ||
    prop_bool_any(live.props, ["custom:pressable", "pressable"]).unwrap_or(
      default_pressable,
    )

  let a11y_obj : Map[String, Json] = Map([])
  a11y_obj["role"] = Json::string(role)
  a11y_obj["aria_label"] = Json::string(aria_label)
  a11y_obj["aria_checked"] = aria_checked
  a11y_obj["testid"] = Json::string(testid)
  a11y_obj["focusable"] = Json::boolean(focusable)
  a11y_obj["pressable"] = Json::boolean(pressable)
  a11y_obj["wcag_contrast"] = wcag_val

  let root : Map[String, Json] = Map([])
  root["ok"] = Json::boolean(true)
  root["node_id"] = Json::number(node_id.to_double())
  root["kind"] = Json::string(kind)
  root["testid"] = Json::string(testid)
  root["text"] = Json::string(text)
  root["box_model"] = Json::object(box_obj)
  root["computed"] = Json::object(comp_obj)
  root["classes"] = Json::array(split_ws_classes(live.class_name))
  root["a11y"] = Json::object(a11y_obj)
  Json::object(root).stringify()
}

///|

///|
fn[Node] resolve_interactive_ancestor(
  kernel : @UiHost.UiHostSession[Node],
  start_id : Int32,
) -> Int32 {
  if start_id <= 0 {
    return start_id
  }
  let root_id = kernel.root_id()
  let mut cur = start_id
  let mut depth = 0
  while cur > 0 && cur != root_id && depth < 128 {
    match kernel.get_node(cur) {
      Some(live) => {
        if live.kind != Scroll && live.event_listener is Some(_) {
          return cur
        }
        match live.kind {
          Button
          | RowButton
          | Switch
          | Checkbox
          | Segmented
          | MenuButton
          | SearchField
          | TextField
          | Slider => return cur
          _ => ()
        }
      }
      None => ()
    }
    match kernel.parent_of(cur) {
      Some(pid) => cur = pid
      None => break
    }
    depth = depth + 1
  }
  start_id
}

///|
fn[Node] resolve_scroll_ancestor(
  kernel : @UiHost.UiHostSession[Node],
  start_id : Int32,
) -> Int32 {
  if start_id <= 0 {
    return start_id
  }
  let root_id = kernel.root_id()
  let mut cur = start_id
  let mut depth = 0
  while cur > 0 && cur != root_id && depth < 128 {
    match kernel.get_node(cur) {
      Some(live) => if live.kind == Scroll { return cur }
      None => ()
    }
    match kernel.parent_of(cur) {
      Some(pid) => cur = pid
      None => break
    }
    depth = depth + 1
  }
  start_id
}

///|
fn parse_pan_phase(raw : String) -> @UiHostCore.PanPhase {
  match raw {
    "start" | "Start" => Start
    "end" | "End" => End
    "cancel" | "Cancel" => Cancel
    _ => Move
  }
}

///|
/// Handle extended live introspection & remote-control unary RPCs:
/// `"RunCraftAudit"`, `"GetTelemetry"`, `"StepFrame"`, and `"RemoteControl"`.
pub fn[Node] UiHostDevtools::handle_extended_unary(
  self : UiHostDevtools[Node],
  tag : String,
  payload : Bytes,
) -> Result[Bytes, String]? {
  match tag {
    "RunCraftAudit" => {
      let ext = self.run_extended_audit(
        min_contrast_ratio=3.0,
        highlight_first=false,
      )
      let diffs = self.check_layout_parity()
      let steady = self.check_sizes_steady_at_frame()
      let faults_arr : Array[Json] = []
      for cf in ext.contrast_faults {
        faults_arr.push(
          make_audit_fault_json(
            "contrast",
            cf.node_id,
            cf.testid,
            "contrast ratio \{cf.ratio} on '\{cf.label}'",
          ),
        )
      }
      for uf in ext.light.unseen_press_faults {
        faults_arr.push(
          make_audit_fault_json(
            "unseen_press",
            uf.node_id,
            uf.testid,
            uf.detail,
          ),
        )
      }
      for uf in ext.light.unnamed_press_faults {
        faults_arr.push(
          make_audit_fault_json(
            "unnamed_press",
            uf.node_id,
            uf.testid,
            uf.detail,
          ),
        )
      }
      for sf in ext.light.scroll_faults {
        faults_arr.push(
          make_audit_fault_json("scroll", sf.node_id, sf.testid, sf.detail),
        )
      }
      for lf in ext.light.layout_faults {
        faults_arr.push(
          make_audit_fault_json("layout", lf.node_id, lf.testid, lf.detail),
        )
      }
      for uaf in ext.unasked_faults {
        faults_arr.push(
          make_audit_fault_json("unasked", uaf.node_id, uaf.testid, uaf.detail),
        )
      }
      for fvf in ext.focus_visible_faults {
        faults_arr.push(
          make_audit_fault_json(
            "focus_visible",
            fvf.node_id,
            fvf.testid,
            fvf.detail,
          ),
        )
      }
      for df in diffs {
        faults_arr.push(
          make_audit_fault_json(
            "layout_parity",
            df.node_id,
            df.testid,
            df.detail,
          ),
        )
      }
      for ssf in steady.faults {
        faults_arr.push(
          make_audit_fault_json(
            "sizes_steady",
            ssf.node_id,
            ssf.testid,
            ssf.detail,
          ),
        )
      }
      let obj : Map[String, Json] = Map([])
      obj["contrast"] = Json::number(ext.contrast_faults.length().to_double())
      obj["unseen_press"] = Json::number(
        ext.light.unseen_press_faults.length().to_double(),
      )
      obj["unnamed_press"] = Json::number(
        ext.light.unnamed_press_faults.length().to_double(),
      )
      obj["scroll"] = Json::number(ext.light.scroll_faults.length().to_double())
      obj["layout"] = Json::number(ext.light.layout_faults.length().to_double())
      obj["unasked"] = Json::number(ext.unasked_faults.length().to_double())
      obj["focus_visible"] = Json::number(
        ext.focus_visible_faults.length().to_double(),
      )
      obj["layout_parity"] = Json::number(diffs.length().to_double())
      obj["sizes_steady"] = Json::number(steady.total_faults.to_double())
      let total = ext.total_faults + diffs.length() + steady.total_faults
      obj["total"] = Json::number(total.to_double())
      obj["faults"] = Json::array(faults_arr)
      Some(encode_extended_json_exit(Json::object(obj).stringify()))
    }
    "GetTelemetry" => {
      let snap = self.refresh_telemetry()
      let base = telemetry_snapshot_json_value(snap)
      let obj : Map[String, Json] = match base {
        Object(m) => m
        _ => Map([])
      }
      obj["nodes"] = Json::number(snap.node_count.to_double())
      obj["layout_passes"] = Json::number(snap.layout_pass_count.to_double())
      obj["quiet_frames"] = Json::number(snap.work_quiet_frames.to_double())
      obj["visual_only_frames"] = Json::number(
        snap.work_visual_only_frames.to_double(),
      )
      obj["repaint_frames"] = Json::number(snap.work_repaint_frames.to_double())
      obj["list_reconciles"] = Json::number(
        snap.work_list_reconciles.to_double(),
      )
      obj["work_segments"] = Json::number(snap.work_segs.to_double())
      obj["frame_layout_us"] = Json::number(snap.frame_layout_us.to_double())
      obj["frame_total_us"] = Json::number(snap.frame_total_us.to_double())
      obj["sizes_steady"] = Json::number(
        self.sizes_steady_summary().total_faults.to_double(),
      )
      let causal_ring : @reactive.CausalRing? = match self.causal {
        Some(c) => Some(c)
        None =>
          match self.graph {
            Some(g) => Some(g.causal_ring())
            None => None
          }
      }
      obj["causal_json"] = match causal_ring {
        Some(c) =>
          redact_json_value("", parse_json_or_null(reactive_causal_json(c)))
        None => Json::null()
      }
      obj["read_guard_json"] = parse_json_or_null(
        reactive_read_guard_json(self.diag.untracked_violations),
      )
      Some(encode_extended_json_exit(Json::object(obj).stringify()))
    }
    "StepFrame" => {
      let req = match decode_extended_json_payload(payload) {
        Object(m) => m
        _ => Map([])
      }
      let raw_frames = json_int_or(req, "frames", 1)
      let frames = if raw_frames < 1 {
        1
      } else if raw_frames > 120 {
        120
      } else {
        raw_frames
      }
      let dt_ms = json_num_or(req, "dt_ms", 16.6667)
      let mut snap = self.latest_telemetry
      let mut i = 0
      while i < frames {
        snap = self.step_frame(dt_ms~)
        self.sync_frame(snap.frame)
        i = i + 1
      }
      let obj : Map[String, Json] = Map([])
      obj["frame"] = Json::number(snap.frame.to_double())
      obj["nodes"] = Json::number(snap.node_count.to_double())
      obj["layout_passes"] = Json::number(snap.layout_pass_count.to_double())
      obj["quiet_frames"] = Json::number(snap.work_quiet_frames.to_double())
      Some(encode_extended_json_exit(Json::object(obj).stringify()))
    }
    "GetNodeStyles" => {
      let req = match decode_extended_json_payload(payload) {
        Object(m) => m
        _ => Map([])
      }
      let node_id = json_int_or(req, "node_id", 0)
      Some(
        encode_extended_json_exit(build_node_styles_json(self.kernel, node_id)),
      )
    }
    "RemoteControl" => {
      let req = match decode_extended_json_payload(payload) {
        Object(m) => m
        _ => Map([])
      }
      let action = json_str_or(req, "action", "")
      let node_id = json_int_or(req, "node_id", 0)
      let x = json_num_or(req, "x", 0.0)
      let y = json_num_or(req, "y", 0.0)
      let dx = json_num_or(req, "dx", 0.0)
      let dy = json_num_or(req, "dy", 0.0)
      let text = json_str_or(req, "text", "")
      let (ok, hit_id, tape_steps, message) : (Bool, Int32, Int32, String) = match
        action {
        "click_node" =>
          if node_id > 0 && self.kernel.get_node(node_id) is Some(_) {
            self.kernel.emit_node_event(node_id, Press)
            self.kernel.flush()
            self.sync_frame(self.frame_seq + 1L)
            (true, node_id, self.tape_len, "clicked node #\{node_id}")
          } else {
            (false, 0, self.tape_len, "node #\{node_id} not found")
          }
        "click_point" => {
          let raw_hit = NodeFrames::hit_test(self.frames, x, y)
          let hit = resolve_interactive_ancestor(self.kernel, raw_hit)
          if hit > 0 && self.kernel.get_node(hit) is Some(_) {
            self.kernel.emit_node_event(hit, Press)
            self.kernel.flush()
            self.sync_frame(self.frame_seq + 1L)
            (true, hit, self.tape_len, "clicked point (\{x}, \{y}) -> #\{hit}")
          } else {
            (false, 0, self.tape_len, "no hit at (\{x}, \{y})")
          }
        }
        "scroll_node" =>
          if node_id > 0 && self.kernel.get_node(node_id) is Some(_) {
            self.kernel.emit_node_event(node_id, Scroll(dx, dy))
            self.kernel.flush()
            self.sync_frame(self.frame_seq + 1L)
            (
              true,
              node_id,
              self.tape_len,
              "scrolled node #\{node_id} by (\{dx}, \{dy})",
            )
          } else {
            (false, 0, self.tape_len, "node #\{node_id} not found")
          }
        "scroll_point" => {
          let raw_hit = NodeFrames::hit_test(self.frames, x, y)
          let scroller = if node_id > 0 {
            node_id
          } else {
            resolve_scroll_ancestor(self.kernel, raw_hit)
          }
          match self.kernel.get_node(scroller) {
            Some(live) => {
              let nx = (live.scroll_offset_x + dx).max(0.0)
              let ny = (live.scroll_offset_y + dy).max(0.0)
              self.kernel.set_prop(
                scroller,
                @UiHostCore.HostProp::ScrollOffsetX(nx),
              )
              self.kernel.set_prop(
                scroller,
                @UiHostCore.HostProp::ScrollOffsetY(ny),
              )
              self.kernel.emit_node_event(
                scroller,
                @UiHostCore.HostEvent::Scroll(nx, ny),
              )
              self.kernel.flush()
              self.sync_frame(self.frame_seq + 1L)
              (
                true,
                scroller,
                self.tape_len,
                "scrolled point (\{x}, \{y}) -> #\{scroller} to (\{nx}, \{ny})",
              )
            }
            None => (false, 0, self.tape_len, "no scroller at (\{x}, \{y})")
          }
        }
        "zoom_point" => {
          let raw_hit = NodeFrames::hit_test(self.frames, x, y)
          let target = if node_id > 0 {
            node_id
          } else {
            resolve_interactive_ancestor(self.kernel, raw_hit)
          }
          if target > 0 && self.kernel.get_node(target) is Some(_) {
            let scale = if dx > 0.0 { dx } else { 1.0 }
            let zoom_phase = match parse_pan_phase(text) {
              Start => @UiHostCore.ZoomPhase::Start
              End => @UiHostCore.ZoomPhase::End
              Cancel => @UiHostCore.ZoomPhase::Cancel
              Move => @UiHostCore.ZoomPhase::Move
            }
            let zoom_ev = @UiHostCore.HostEvent::zoom(
              @UiHostCore.ZoomGesture::make(
                phase=zoom_phase,
                delta=dy,
                scale~,
                x~,
                y~,
              ),
            )
            self.kernel.emit_node_event(target, zoom_ev)
            self.kernel.flush()
            self.sync_frame(self.frame_seq + 1L)
            (
              true,
              target,
              self.tape_len,
              "zoomed point (\{x}, \{y}) -> #\{target}",
            )
          } else {
            (false, 0, self.tape_len, "no hit at (\{x}, \{y})")
          }
        }
        "pan_point" => {
          let raw_hit = NodeFrames::hit_test(self.frames, x, y)
          let target = if node_id > 0 {
            node_id
          } else {
            resolve_interactive_ancestor(self.kernel, raw_hit)
          }
          if target > 0 && self.kernel.get_node(target) is Some(_) {
            let phase = parse_pan_phase(text)
            let gesture : @UiHostCore.PanGesture = {
              x0: x,
              y0: y,
              move_x: x + dx,
              move_y: y + dy,
              dx,
              dy,
              vx: 0.0,
              vy: 0.0,
              active_touches: 1,
            }
            self.kernel.emit_node_event(
              target,
              @UiHostCore.HostEvent::Pan(phase, gesture),
            )
            self.kernel.flush()
            self.sync_frame(self.frame_seq + 1L)
            (
              true,
              target,
              self.tape_len,
              "panned point (\{x}, \{y}) -> #\{target}",
            )
          } else {
            (false, 0, self.tape_len, "no hit at (\{x}, \{y})")
          }
        }
        "edit_node" =>
          if node_id > 0 && self.kernel.get_node(node_id) is Some(_) {
            self.kernel.emit_node_event(node_id, Edit(text))
            self.kernel.flush()
            self.sync_frame(self.frame_seq + 1L)
            (true, node_id, self.tape_len, "edited node #\{node_id}")
          } else {
            (false, 0, self.tape_len, "node #\{node_id} not found")
          }
        "set_class" =>
          if node_id > 0 && self.kernel.get_node(node_id) is Some(_) {
            self.kernel.set_raw_prop(node_id, "class", Str(text))
            self.kernel.flush()
            self.sync_frame(self.frame_seq + 1L)
            (true, node_id, self.tape_len, "updated class on node #\{node_id}")
          } else {
            (false, 0, self.tape_len, "node #\{node_id} not found")
          }
        "tape_start" => {
          self.start_recording_tape()
          (true, 0, 0, "tape recording started")
        }
        "tape_stop" => {
          let tape = self.stop_recording_tape()
          self.last_recorded_tape = Some(tape)
          (true, 0, tape.length(), "tape stopped (\{tape.length()} steps)")
        }
        "tape_replay" => {
          let n = match self.last_recorded_tape {
            Some(t) => self.dispatch_input_tape(t)
            None => 0
          }
          self.sync_frame(self.frame_seq + 1L)
          (true, 0, n, "tape replayed (\{n} steps)")
        }
        "key_down" => {
          let target = if node_id > 0 &&
            self.kernel.get_node(node_id) is Some(_) {
            node_id
          } else if self.focused_node_id > 0 &&
            self.kernel.get_node(self.focused_node_id) is Some(_) {
            self.focused_node_id
          } else {
            self.kernel.root_id()
          }
          if target > 0 && self.kernel.get_node(target) is Some(_) && text != "" {
            self.kernel.emit_node_event(target, KeyDown(text))
            self.kernel.flush()
            self.sync_frame(self.frame_seq + 1L)
            (true, target, self.tape_len, "key_down '\{text}' -> #\{target}")
          } else {
            (false, 0, self.tape_len, "key_down target unavailable")
          }
        }
        "hover_point" => {
          let raw_hit = NodeFrames::hit_test(self.frames, x, y)
          let hit = if raw_hit > 0 {
            resolve_interactive_ancestor(self.kernel, raw_hit)
          } else {
            0
          }
          if hit != self.hovered_node_id {
            if self.hovered_node_id > 0 &&
              self.kernel.get_node(self.hovered_node_id) is Some(_) {
              self.kernel.emit_node_event(self.hovered_node_id, Hover(false))
            }
            if hit > 0 && self.kernel.get_node(hit) is Some(_) {
              self.kernel.emit_node_event(hit, Hover(true))
            }
            self.hovered_node_id = hit
            self.kernel.flush()
            self.sync_frame(self.frame_seq + 1L)
          }
          if hit > 0 {
            (true, hit, self.tape_len, "hovered point (\{x}, \{y}) -> #\{hit}")
          } else {
            (true, 0, self.tape_len, "hover cleared at (\{x}, \{y})")
          }
        }
        "focus_node" => {
          let focused = text != "false"
          if node_id > 0 && self.kernel.get_node(node_id) is Some(_) {
            if focused &&
              self.focused_node_id > 0 &&
              self.focused_node_id != node_id &&
              self.kernel.get_node(self.focused_node_id) is Some(_) {
              self.kernel.emit_node_event(self.focused_node_id, Focus(false))
            }
            self.kernel.emit_node_event(node_id, Focus(focused))
            self.focused_node_id = if focused { node_id } else { 0 }
            self.kernel.flush()
            self.sync_frame(self.frame_seq + 1L)
            (
              true,
              node_id,
              self.tape_len,
              "focus \{focused} on node #\{node_id}",
            )
          } else {
            (false, 0, self.tape_len, "node #\{node_id} not found")
          }
        }
        "text_input" => {
          let target = if node_id > 0 &&
            self.kernel.get_node(node_id) is Some(_) {
            node_id
          } else if self.focused_node_id > 0 &&
            self.kernel.get_node(self.focused_node_id) is Some(_) {
            self.focused_node_id
          } else {
            self.kernel.root_id()
          }
          if target > 0 && self.kernel.get_node(target) is Some(_) {
            self.kernel.emit_node_event(target, Edit(text))
            if dx > 0.0 {
              self.kernel.emit_node_event(target, KeyDown("Enter"))
            }
            self.kernel.flush()
            self.sync_frame(self.frame_seq + 1L)
            (true, target, self.tape_len, "text_input -> #\{target}")
          } else {
            (false, 0, self.tape_len, "text_input target unavailable")
          }
        }
        _ =>
          (false, 0, self.tape_len, "unknown RemoteControl action: \{action}")
      }
      let snap = self.refresh_telemetry()
      let obj : Map[String, Json] = Map([])
      obj["ok"] = Json::boolean(ok)
      obj["hit_id"] = Json::number(hit_id.to_double())
      obj["frame"] = Json::number(snap.frame.to_double())
      obj["nodes"] = Json::number(snap.node_count.to_double())
      obj["tape_steps"] = Json::number(tape_steps.to_double())
      obj["message"] = Json::string(message)
      Some(encode_extended_json_exit(Json::object(obj).stringify()))
    }
    "GetEffectUiEntries" => {
      let all = self.effect_ui_entries()
      let total = all.length()
      // Cap the timeline payload: inspector surfaces page through the most
      // recent entries (seqs stay absolute so follow-latest stays stable).
      let cap = 1024
      let start = if total > cap { total - cap } else { 0 }
      let rows : Array[Json] = []
      for i in start..<total {
        let e = all[i]
        let row : Map[String, Json] = Map([])
        row["seq"] = Json::number(e.seq.to_double())
        row["path"] = Json::string(e.path)
        row["kind"] = Json::string(e.kind)
        row["detail"] = Json::string(e.detail)
        row["model"] = Json::string(redact_json_text(e.model_json))
        rows.push(Json::object(row))
      }
      let obj : Map[String, Json] = Map([])
      obj["total"] = Json::number(total.to_double())
      obj["entries"] = Json::array(rows)
      Some(encode_extended_json_exit(Json::object(obj).stringify()))
    }
    "EffectUiTimeTravel" => {
      let req = match decode_extended_json_payload(payload) {
        Object(m) => m
        _ => Map([])
      }
      let seq = json_int_or(req, "seq", -1)
      let ok = match self.effect_ui_restore {
        Some(f) => f(seq)
        None => false
      }
      if ok {
        self.sync_frame(self.frame_seq + 1L)
      }
      let obj : Map[String, Json] = Map([])
      obj["ok"] = Json::boolean(ok)
      obj["seq"] = Json::number(seq.to_double())
      Some(encode_extended_json_exit(Json::object(obj).stringify()))
    }
    "GetTreeDiff" => {
      let req = match decode_extended_json_payload(payload) {
        Object(m) => m
        _ => Map([])
      }
      let kind = json_str_or(req, "kind", "layout")
      let since_frame = json_i64_or(req, "since_frame", 0L)
      Some(encode_extended_json_exit(self.tree_diff_json(kind, since_frame)))
    }
    "SubscribeTopics" =>
      Some(encode_extended_json_exit("{\"ok\":true,\"subscribed\":true}"))
    "PushAck" => Some(encode_extended_json_exit("{\"ok\":true}"))
    "GetEnvironment" =>
      Some(
        encode_extended_json_exit(
          env_state_json(self.env_state, self.env_version),
        ),
      )
    "OverrideEnvironment" => {
      let req = match decode_extended_json_payload(payload) {
        Object(m) => m
        _ => Map([])
      }
      let prev = self.env_state
      let color_scheme = json_str_or(req, "color_scheme", prev.color_scheme)
      let reduce_motion = json_bool_or(req, "reduce_motion", prev.reduce_motion)
      let layout_direction = json_str_or(
        req,
        "layout_direction",
        prev.layout_direction,
      )
      let motion_scale = json_num_or(req, "motion_scale", prev.motion_scale)
      let safe_area_top = json_num_or(req, "safe_area_top", prev.safe_area_top)
      let safe_area_bottom = json_num_or(
        req,
        "safe_area_bottom",
        prev.safe_area_bottom,
      )
      let locale = json_str_or(req, "locale", prev.locale)
      let next_env : DevtoolsEnvState = {
        color_scheme,
        reduce_motion,
        layout_direction,
        motion_scale,
        safe_area_top,
        safe_area_bottom,
        locale,
      }
      self.env_state = next_env
      self.kernel.set_reduce_motion(reduce_motion)
      match self.kernel.device_hub() {
        Some(hub) => {
          let cur_dev = hub.state()
          let changes : Array[@UiHostCore.DeviceChange] = []
          match color_scheme {
            "dark" | "Dark" => changes.push(ColorScheme(Dark))
            "light" | "Light" => changes.push(ColorScheme(Light))
            _ => ()
          }
          match layout_direction {
            "rtl" | "Rtl" => changes.push(LayoutDirection(Rtl))
            "ltr" | "Ltr" => changes.push(LayoutDirection(Ltr))
            _ => ()
          }
          changes.push(
            SafeArea({
              ..cur_dev.safe_area,
              top: safe_area_top,
              bottom: safe_area_bottom,
            }),
          )
          changes.push(
            Accessibility({ ..cur_dev.accessibility, reduce_motion, }),
          )
          hub.apply_all(changes)
        }
        None => ()
      }
      match self.env_override_handler {
        Some(h) => ignore(h(next_env))
        None => ()
      }
      self.kernel.flush()
      self.env_version = self.env_version + 1
      self.sync_frame(self.frame_seq + 1L)
      Some(
        encode_extended_json_exit(
          env_state_json(self.env_state, self.env_version),
        ),
      )
    }
    _ => None
  }
}
