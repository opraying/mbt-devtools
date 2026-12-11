///|
/// Cross-platform DevTools host capability bag (CapProviders-shaped).
/// Platforms inject strong backends; Memory defaults keep checks/smokes green
/// without AppKit / GTK / DOM paint.

///|
pub(open) trait FrameCapture {
  fn present(Self) -> UInt64
  fn capture(Self, target : Int64?, format : String) -> Result[
    CapturedFrame,
    String,
  ]
  fn close(Self) -> Unit
}

///|
pub(open) trait TreeSource {
  fn publish(
    Self,
    target : String,
    layout : TreeSnapshotMem,
    draw : TreeSnapshotMem,
  ) -> Unit
  fn snapshot(Self, target : String, kind : String) -> Result[
    TreeSnapshotMem?,
    String,
  ]
}

///|
pub(open) trait CdpBus {
  fn cdp(Self, target : Int64, cdp_method : String, params_json : String) -> Result[
    String,
    String,
  ]
  fn ingest(Self, line : String) -> Unit
}

///|
/// Optional product FrameSource for SchemaServe Capture (AppKit on macOS).
pub(open) trait ServeFrameSource {
  fn present(Self) -> UInt64
  fn capture(Self, target : Int64?, format : String) -> Result[
    CapturedFrame,
    String,
  ]
}

///|
/// One host's DevTools backends. Optional `pipes` after `mount_rpc`.
pub(all) struct DevToolsHost {
  inspect : &InspectOverlay
  frames : &FrameCapture
  trees : &TreeSource
  cdp : &CdpBus
  panels : NativePanels
  mut pipes : @rpc.RpcPipes?
}

///|
pub fn DevToolsHost::memory(has_frames~ : Bool = true) -> DevToolsHost {
  DevToolsHost::with_inspect(MemoryInspectOverlay::new(), has_frames~)
}

///|
/// Same Memory frames/trees/cdp, but platform-supplied inspect chrome.
pub fn DevToolsHost::with_inspect(
  inspect : &InspectOverlay,
  has_frames~ : Bool = true,
) -> DevToolsHost {
  {
    inspect,
    frames: MemoryFrameCapture::new(),
    trees: MemoryTreeSource::new(),
    cdp: MemoryCdpBridge::new(),
    panels: NativePanels::new(has_frames),
    pipes: None,
  }
}

///|
/// Mount SchemaServe hub/app endpoints and remember the pipe table.
pub fn DevToolsHost::mount_rpc(
  self : DevToolsHost,
  hub~ : Bool = true,
  target~ : Int32 = 1,
  dbg_target~ : Int64 = 0L,
  serve_frames~ : &ServeFrameSource? = None,
) -> @rpc.RpcPipes {
  bind_native_serve(self.panels, dbg_target~, serve_frames~)
  let pipes = guest_rpc_endpoints(hub, target)
  self.pipes = Some(pipes)
  pipes
}

///|
pub(all) struct MemoryFrameCapture {
  frames : FakeFrames
}

///|
pub fn MemoryFrameCapture::new() -> MemoryFrameCapture {
  { frames: FakeFrames::new(), }
}

///|
pub impl FrameCapture for MemoryFrameCapture with fn present(self) {
  self.frames.present()
}

///|
pub impl FrameCapture for MemoryFrameCapture with fn capture(
  self,
  target,
  format,
) {
  self.frames.capture(target, format)
}

///|
pub impl FrameCapture for MemoryFrameCapture with fn close(self) {
  self.frames.close()
}

///|
pub(all) struct MemoryTreeSource {
  trees : MemoryCoreTrees
}

///|
pub fn MemoryTreeSource::new() -> MemoryTreeSource {
  { trees: MemoryCoreTrees::new(), }
}

///|
pub impl TreeSource for MemoryTreeSource with fn publish(
  self,
  target,
  layout,
  draw,
) {
  self.trees.publish(target, layout, draw)
}

///|
pub impl TreeSource for MemoryTreeSource with fn snapshot(self, target, kind) {
  self.trees.snapshot(target, kind)
}

///|
pub(all) struct MemoryCdpBridge {
  bus : MemoryCdpBus
}

///|
pub fn MemoryCdpBridge::new() -> MemoryCdpBridge {
  { bus: MemoryCdpBus::new(), }
}

///|
pub impl CdpBus for MemoryCdpBridge with fn cdp(
  self,
  target,
  cdp_method,
  params_json,
) {
  self.bus.cdp(target, cdp_method, params_json)
}

///|
pub impl CdpBus for MemoryCdpBridge with fn ingest(self, line) {
  self.bus.ingest_line(line)
}

///|
pub fn MemoryCdpBridge::take_outbound(self : MemoryCdpBridge) -> Array[String] {
  self.bus.take_outbound()
}

///|
pub fn MemoryCdpBridge::take_debugger_events(
  self : MemoryCdpBridge,
) -> Array[String] {
  self.bus.take_debugger_events()
}

///|
pub fn MemoryCdpBridge::scripts(
  self : MemoryCdpBridge,
) -> Array[(String, String, Int32)] {
  self.bus.scripts()
}

///|
pub fn MemoryCdpBridge::script_source(
  self : MemoryCdpBridge,
  script_id : String,
) -> String {
  self.bus.script_source(script_id)
}

///|
pub fn MemoryCdpBridge::set_auto_result(
  self : MemoryCdpBridge,
  body : String,
) -> Unit {
  self.bus.set_auto_result(body)
}

///|
pub fn MemoryCdpBridge::seed_script(
  self : MemoryCdpBridge,
  script_id : String,
  url : String,
  source : String,
) -> Unit {
  self.bus.seed_script(script_id, url, source)
}
