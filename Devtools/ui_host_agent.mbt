///|
/// Unified DevTools agent binding for `@UiHost.UiHostSession[Node]` (`native+js`).
/// Bridges live kernel layout frames, hit-testing, and `Trees` snapshots directly
/// to SchemaBinary `RpcPipes` (`devtools.hub` and `devtools.app`).

///|
/// Live `NodeFrames` adapter backed directly by `@UiHost.UiHostSession[Node]`.
pub(all) struct KernelNodeFrames[Node] {
  kernel : @UiHost.UiHostSession[Node]
}

///|
/// Create a `KernelNodeFrames` adapter reading frames from `kernel`.
pub fn[Node] KernelNodeFrames::new(
  kernel : @UiHost.UiHostSession[Node],
) -> KernelNodeFrames[Node] {
  { kernel, }
}

///|
pub impl[Node] NodeFrames for KernelNodeFrames[Node] with fn frame_of(self, id) {
  guard self.kernel.frame_of_id(id) is Some(r) else { return None }
  let mut ax = r.x
  let mut ay = r.y
  let mut cur = id
  let mut guard_steps = 0
  while guard_steps < 256 {
    guard_steps = guard_steps + 1
    match self.kernel.parent_of(cur) {
      Some(pid) => {
        match self.kernel.frame_of_id(pid) {
          Some(pr) => {
            ax = ax + pr.x
            ay = ay + pr.y
          }
          None => ()
        }
        match self.kernel.get_node(pid) {
          Some(plive) =>
            if plive.kind == Scroll {
              ax = ax - plive.scroll_offset_x
              ay = ay - plive.scroll_offset_y
            }
          None => ()
        }
        cur = pid
      }
      None => break
    }
  }
  Some({ x: ax, y: ay, w: r.w, h: r.h, })
}

///|
pub impl[Node] NodeFrames for KernelNodeFrames[Node] with fn hit_test(
  self,
  x,
  y,
) {
  let root_id = self.kernel.root_id()
  let mut best_id = 0
  let mut best_depth = -1
  fn walk(id : Int32, depth : Int32, ox : Double, oy : Double) {
    let f = self.kernel.frame_of_id(id)
    let ax = ox + f.map_or(0.0, fn(r) { r.x })
    let ay = oy + f.map_or(0.0, fn(r) { r.y })
    let w = f.map_or(0.0, fn(r) { r.w })
    let h = f.map_or(0.0, fn(r) { r.h })
    let inside = w > 0.0 && h > 0.0 && x >= ax && x < ax + w && y >= ay && y < ay + h
    if id != root_id && inside && depth >= best_depth {
      best_id = id
      best_depth = depth
    }
    let (is_scroll, sx, sy) = match self.kernel.get_node(id) {
      Some(live) =>
        (live.kind == Scroll, live.scroll_offset_x, live.scroll_offset_y)
      None => (false, 0.0, 0.0)
    }
    if is_scroll && !inside {
      return
    }
    let (child_ox, child_oy) = if is_scroll {
      (ax - sx, ay - sy)
    } else {
      (ax, ay)
    }
    for ch in self.kernel.children_of(id) {
      walk(ch, depth + 1, child_ox, child_oy)
    }
  }
  walk(root_id, 0, 0.0, 0.0)
  best_id
}

///|
/// Live DevTools agent attachment over a `@UiHost.UiHostSession[Node]`:
/// binds `Elements` (`Highlight`/`SetPickMode`/`HitTest`), `Trees` kernel
/// snapshots, `NativePanels`, `MemoryCdpBridge`, and `DevtoolsHub` onto one
/// `RpcPipes` table (`devtools.hub` and `devtools.app`).
pub(all) struct UiHostDevtools[Node] {
  kernel : @UiHost.UiHostSession[Node]
  overlay : MemoryInspectOverlay
  frames : KernelNodeFrames[Node]
  hub : DevtoolsHub
  pipes : @rpc.RpcPipes
  tree_source : MemoryTreeSource
  trees : MemoryCoreTrees
  panels : NativePanels
  cdp : MemoryCdpBridge
  target : String
  session_id : String
  serve_frames : &ServeFrameSource?
  graph : @reactive.Graph?
  causal : @reactive.CausalRing?
  work_meter : @fabric.WorkMeter?
  mut effect_ui_provider : (() -> Array[EffectUiNodeSnapshot])?
  mut effect_ui_entries_provider : (() -> Array[EffectUiEntrySnapshot])?
  mut effect_ui_restore : ((Int32) -> Bool)?
  diag : UiHostDiagnostics
  mut latest_effect_ui : Array[EffectUiNodeSnapshot]
  mut latest_telemetry : UiHostTelemetrySnapshot
  mut frame_seq : Int64
  mut tape_len : Int32
  mut recording_tape : (@HostTesting.InputTape, () -> Unit)?
  mut last_recorded_tape : @HostTesting.InputTape?
  sizes_audit : @HostTesting.SizesSteadyAudit
  mut sizes_time_ms : Double
  mut latest_sizes_step_faults : Array[@HostTesting.SizesFault]
  mut prev_film_rgba : Bytes?
  mut prev_film_w : Int32
  mut prev_film_h : Int32
}

///|
/// Attach a `UiHostDevtools` session to `kernel`, registering the app with
/// `DevtoolsHub`, binding `Elements` + `NativePanels`/`MemoryCoreTrees`, and
/// serving both `rpc_hub_endpoint` and `rpc_panel_endpoint` over `SchemaBinary`.
pub fn[Node] UiHostDevtools::new(
  kernel : @UiHost.UiHostSession[Node],
  app_id~ : String,
  app_name~ : String,
  platform~ : String,
  target~ : String = "primary",
  contract_fingerprint~ : String = "",
  cdp_attached~ : Bool = false,
  serve_frames~ : &ServeFrameSource? = None,
  dbg_target~ : Int64 = 0L,
  graph~ : @reactive.Graph? = None,
  causal~ : @reactive.CausalRing? = None,
  work_meter~ : @fabric.WorkMeter? = None,
  effect_ui~ : (() -> Array[EffectUiNodeSnapshot])? = None,
  effect_ui_entries~ : (() -> Array[EffectUiEntrySnapshot])? = None,
  effect_ui_restore~ : ((Int32) -> Bool)? = None,
) -> UiHostDevtools[Node] {
  let overlay = MemoryInspectOverlay::new()
  let frames = KernelNodeFrames::new(kernel)
  let hub = DevtoolsHub::new()
  let pipes = @rpc.RpcPipes::new()
  pipes.set_wake()
  let tree_source = MemoryTreeSource::new()
  let trees = tree_source.trees
  let has_frames = serve_frames is Some(_) || cdp_attached
  let panels = NativePanels::new(has_frames)
  let cdp = MemoryCdpBridge::new()
  let session_id = hub.register_app(
    app_id,
    app_name,
    platform,
    contract_fingerprint,
    agent_capabilities(has_frames),
  )
  let initial_telemetry = collect_ui_host_telemetry(
    kernel,
    frame=0L,
    work_meter?,
    graph?,
    causal?,
  )
  let diag = UiHostDiagnostics::new(
    app_id~,
    app_name~,
    platform~,
    target~,
    initial_telemetry,
    graph~,
    causal~,
  )
  hub.set_diagnostics(Some(diag))
  publish_telemetry_to_protocol(initial_telemetry, tape_len=0, paused=false)
  bind_elements(overlay, frames)
  bind_native_serve(
    panels,
    cdp~,
    trees~,
    dbg_target~,
    serve_frames~,
    effect_ui~,
  )
  pipes.serve_schema(rpc_hub_endpoint, hub)
  pipes.serve_schema(rpc_panel_endpoint, hub)
  let agent : UiHostDevtools[Node] = {
    kernel,
    overlay,
    frames,
    hub,
    pipes,
    tree_source,
    trees,
    panels,
    cdp,
    target,
    session_id,
    serve_frames,
    graph,
    causal,
    work_meter,
    effect_ui_provider: effect_ui,
    effect_ui_entries_provider: effect_ui_entries,
    effect_ui_restore,
    diag,
    latest_effect_ui: [],
    latest_telemetry: initial_telemetry,
    frame_seq: 0L,
    tape_len: 0,
    recording_tape: None,
    last_recorded_tape: None,
    sizes_audit: @HostTesting.SizesSteadyAudit::new(),
    sizes_time_ms: 0.0,
    latest_sizes_step_faults: [],
    prev_film_rgba: None,
    prev_film_w: 0,
    prev_film_h: 0,
  }
  hub.set_extended_handler(
    Some(fn(tag, payload) { agent.handle_extended_unary(tag, payload) }),
  )
  agent
}

///|
/// Publish the latest kernel layout/draw trees for `frame` and tick native
/// capture frame presentation when present.
pub fn[Node] UiHostDevtools::sync_frame(
  self : UiHostDevtools[Node],
  frame : Int64,
) -> Unit {
  if frame > self.frame_seq {
    self.frame_seq = frame
  }
  sync_kernel_tree_attrs(self.trees, self.kernel, self.target)
  publish_kernel_trees(self.tree_source, self.kernel, self.target, frame)
  match self.effect_ui_provider {
    Some(p) => self.latest_effect_ui = p()
    None => ()
  }
  match self.graph {
    Some(g) => {
      let _ = reactive_tree_snapshot_json(g, revision=1, frame=frame.to_int())
    }
    None => ()
  }
  let snap = self.refresh_telemetry(frame~)
  let _ = Diagnostics::publish_frame(
    self.diag,
    snap.node_count.reinterpret_as_uint(),
    0U,
  )
  native_serve_bind.trees_chunk_cache.clear()
  native_frames_present()
}

///|
/// Attach (or clear, with `None`) the mounted Effect UI component-instance
/// provider backing the guest `"effect-ui"` Trees kind. Updates both this
/// agent and the SchemaServe native bind used by `WatchTrees` /
/// `ListTreeKinds`, so a host that creates the agent before its Effect UI
/// root exists can attach the provider later.
pub fn[Node] UiHostDevtools::set_effect_ui_provider(
  self : UiHostDevtools[Node],
  provider : (() -> Array[EffectUiNodeSnapshot])?,
) -> Unit {
  self.effect_ui_provider = provider
  native_serve_bind.effect_ui = provider
  match provider {
    Some(p) => self.latest_effect_ui = p()
    None => self.latest_effect_ui = []
  }
}

///|
/// Latest Effect UI node snapshots refreshed by `sync_frame` (empty when no
/// provider is attached).
pub fn[Node] UiHostDevtools::effect_ui_snapshots(
  self : UiHostDevtools[Node],
) -> Array[EffectUiNodeSnapshot] {
  self.latest_effect_ui.copy()
}

///|
/// Attach (or clear) the recorded Effect UI entry timeline provider backing
/// the `"GetEffectUiEntries"` RPC / inspector Messages list.
pub fn[Node] UiHostDevtools::set_effect_ui_entries_provider(
  self : UiHostDevtools[Node],
  provider : (() -> Array[EffectUiEntrySnapshot])?,
) -> Unit {
  self.effect_ui_entries_provider = provider
}

///|
/// Current recorded Effect UI entries from the bound provider (empty when
/// none is attached).
pub fn[Node] UiHostDevtools::effect_ui_entries(
  self : UiHostDevtools[Node],
) -> Array[EffectUiEntrySnapshot] {
  match self.effect_ui_entries_provider {
    Some(p) => p()
    None => []
  }
}

///|
/// Attach (or clear) the Effect UI time-travel restore callback backing the
/// `"EffectUiTimeTravel"` RPC: given an entry `seq`, restore the mounted
/// tree to that entry's recorded state and return whether it succeeded.
pub fn[Node] UiHostDevtools::set_effect_ui_restore(
  self : UiHostDevtools[Node],
  restore : ((Int32) -> Bool)?,
) -> Unit {
  self.effect_ui_restore = restore
}

///|
/// Unbind Elements/NativeServe globals and close open RPC handles on this agent.
pub fn[Node] UiHostDevtools::detach(self : UiHostDevtools[Node]) -> Unit {
  match self.recording_tape {
    Some((_, unsub)) => {
      unsub()
      self.recording_tape = None
    }
    None => ()
  }
  self.diag.active = false
  self.hub.set_diagnostics(None)
  self.hub.set_extended_handler(None)
  unbind_elements()
  unbind_native_serve()
  let _ = self.pipes.close_all()
}

///|
pub fn[Node] UiHostDevtools::pipes(
  self : UiHostDevtools[Node],
) -> @rpc.RpcPipes {
  self.pipes
}

///|
pub fn[Node] UiHostDevtools::overlay(
  self : UiHostDevtools[Node],
) -> MemoryInspectOverlay {
  self.overlay
}

///|
pub fn[Node] UiHostDevtools::frames(
  self : UiHostDevtools[Node],
) -> KernelNodeFrames[Node] {
  self.frames
}

///|
pub fn[Node] UiHostDevtools::trees(
  self : UiHostDevtools[Node],
) -> MemoryCoreTrees {
  self.trees
}

///|
pub fn[Node] UiHostDevtools::tree_source(
  self : UiHostDevtools[Node],
) -> MemoryTreeSource {
  self.tree_source
}

///|
pub fn[Node] UiHostDevtools::panels(
  self : UiHostDevtools[Node],
) -> NativePanels {
  self.panels
}

///|
pub fn[Node] UiHostDevtools::cdp(
  self : UiHostDevtools[Node],
) -> MemoryCdpBridge {
  self.cdp
}

///|
pub fn[Node] UiHostDevtools::hub(self : UiHostDevtools[Node]) -> DevtoolsHub {
  self.hub
}

///|
pub fn[Node] UiHostDevtools::session_id(self : UiHostDevtools[Node]) -> String {
  self.session_id
}

///|
/// Attach inspector attribute pairs to `node_id` on `self.trees` (automatically
/// scrubbing sensitive keys to `"[redacted]"` via `@reactive.Redacted`).
pub fn[Node] UiHostDevtools::set_node_attrs(
  self : UiHostDevtools[Node],
  node_id : Int32,
  attrs : Array[(String, String)],
) -> Unit {
  self.trees.set_row_attrs(self.target, node_id.to_int64(), attrs)
}

///|
pub fn[Node] UiHostDevtools::target(self : UiHostDevtools[Node]) -> String {
  self.target
}
