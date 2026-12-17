///|
/// Unified DevTools WebSocket host (`DevtoolsWsHost[Node]`), frame-source closure adapter
/// (`FnServeFrameSource`), and CLI/Env port parser shared across `ui-host` / `ui-native`
/// apps (`design-studio`, Mode 1/2/3 Holt shells/runners).

///|
pub let default_devtools_port : Int32 = 9466

///|
fn parse_devtools_port_digits(s : String) -> Int32? {
  if s.is_empty() {
    return None
  }
  let mut acc = 0
  for i = 0; i < s.length(); i = i + 1 {
    let cu = s[i].to_int()
    if cu < 48 || cu > 57 {
      return None
    }
    let digit = cu - 48
    acc = acc * 10 + digit
    if acc > 65535 {
      return None
    }
  }
  if acc > 0 {
    Some(acc)
  } else {
    None
  }
}

///|
fn parse_devtools_port_setting(raw : String) -> Int32? {
  match raw.trim().to_owned().to_lower() {
    "" | "0" | "false" | "off" | "no" => None
    "1" | "true" | "on" | "yes" => Some(default_devtools_port)
    trimmed => parse_devtools_port_digits(trimmed)
  }
}

///|
/// Parse the requested DevTools WebSocket port from CLI flags
/// (`--devtools`, `--devtools=<val>`, `--devtools-ws <val>`, `--devtools-ws=<val>`)
/// or env vars (`HOLT_DEVTOOLS`, `DEVTOOLS_PORT`). CLI flags take precedence.
pub fn requested_devtools_port(
  args : ArrayView[String],
  get_env : (String) -> String?,
) -> Int32? {
  let mut i = 0
  while i < args.length() {
    let a = args[i]
    if a == "--devtools" {
      return Some(default_devtools_port)
    }
    if a.has_prefix("--devtools=") {
      return parse_devtools_port_setting(a[11:].to_owned())
    }
    if a.has_prefix("--devtools-ws=") {
      return parse_devtools_port_setting(a[14:].to_owned())
    }
    if a == "--devtools-ws" && i + 1 < args.length() {
      return parse_devtools_port_setting(args[i + 1])
    }
    i = i + 1
  }
  match get_env("HOLT_DEVTOOLS") {
    Some(v) if !v.trim().is_empty() => return parse_devtools_port_setting(v)
    _ => ()
  }
  match get_env("DEVTOOLS_PORT") {
    Some(v) if !v.trim().is_empty() => return parse_devtools_port_setting(v)
    _ => ()
  }
  None
}

///|
/// Closure-backed `ServeFrameSource` with per-frame caching invalidated on `present()`.
pub struct FnServeFrameSource {
  capture_rgba_fn : () -> Result[(Int32, Int32, Double, Bytes), String]
  capture_png_fn : () -> Result[(Int32, Int32, Double, Bytes), String]
  mut seq : UInt64
  mut cached_seq : UInt64
  mut cached_rgba : (Int32, Int32, Double, Bytes)?
  mut cached_png : (Int32, Int32, Double, Bytes)?
}

///|
pub fn FnServeFrameSource::new(
  capture_rgba~ : () -> Result[(Int32, Int32, Double, Bytes), String],
  capture_png~ : () -> Result[(Int32, Int32, Double, Bytes), String],
) -> FnServeFrameSource {
  {
    capture_rgba_fn: capture_rgba,
    capture_png_fn: capture_png,
    seq: 0UL,
    cached_seq: 0UL,
    cached_rgba: None,
    cached_png: None,
  }
}

///|
pub impl ServeFrameSource for FnServeFrameSource with fn present(self) {
  self.seq = self.seq + 1UL
  self.cached_seq = 0UL
  self.cached_rgba = None
  self.cached_png = None
  self.seq
}

///|
pub fn FnServeFrameSource::capture_rgba(
  self : FnServeFrameSource,
) -> Result[(UInt64, Int32, Int32, Double, Bytes), String] {
  let seq = if self.seq == 0UL { 1UL } else { self.seq }
  if self.cached_seq == seq {
    match self.cached_rgba {
      Some((w, h, scale, rgba)) => return Ok((seq, w, h, scale, rgba))
      None => ()
    }
  }
  match (self.capture_rgba_fn)() {
    Ok((w, h, scale, rgba)) => {
      if self.cached_seq != seq {
        self.cached_seq = seq
        self.cached_png = None
      }
      self.cached_rgba = Some((w, h, scale, rgba))
      Ok((seq, w, h, scale, rgba))
    }
    Err(e) => Err(e)
  }
}

///|
pub impl ServeFrameSource for FnServeFrameSource with fn capture(
  self,
  _target,
  format,
) {
  if format == "rgba" {
    match self.capture_rgba() {
      Ok((seq, w, h, scale, rgba)) =>
        Ok({ seq, width: w, height: h, scale, format: "rgba", bytes: rgba, })
      Err(e) => Err(e)
    }
  } else {
    let seq = if self.seq == 0UL { 1UL } else { self.seq }
    if self.cached_seq == seq {
      match self.cached_png {
        Some((w, h, scale, png)) =>
          return Ok({
            seq,
            width: w,
            height: h,
            scale,
            format: "png",
            bytes: png,
          })
        None => ()
      }
    }
    match (self.capture_png_fn)() {
      Ok((w, h, scale, png)) => {
        if self.cached_seq != seq {
          self.cached_seq = seq
          self.cached_rgba = None
        }
        self.cached_png = Some((w, h, scale, png))
        Ok({ seq, width: w, height: h, scale, format: "png", bytes: png, })
      }
      Err(e) => Err(e)
    }
  }
}

///|
/// Result of publishing a frame's pixels into a zero-copy GPU/IOSurface handle.
pub(all) struct DevtoolsSurfaceFrame {
  surface_id : UInt32
  pixel_width : Int32
  pixel_height : Int32
  scale : Double
  seed : UInt32
}

///|
fn[Node] publish_devtools_surface_metrics(
  agent : UiHostDevtools[Node],
  frame : DevtoolsSurfaceFrame,
) -> Unit {
  let sid = frame.surface_id.to_string()
  let ssz = "\{frame.pixel_width}x\{frame.pixel_height}"
  let sseed = frame.seed.to_string()
  protocol_stats_set_entry("iosurface_id", sid)
  protocol_stats_set_entry("iosurface_size", ssz)
  protocol_stats_set_entry("iosurface_seed", sseed)
  let diag = agent.diagnostics()
  diag.set_metric_entry("iosurface_id", sid)
  diag.set_metric_entry("iosurface_size", ssz)
  diag.set_metric_entry("iosurface_seed", sseed)
}

///|
/// Managed DevTools WebSocket server host wrapping `UiHostDevtools`,
/// `WsDevtoolsServer`, optional `DiscoveryAnnouncer`, scroll/env invalidation,
/// and throttled zero-copy preview surface updates.
pub struct DevtoolsWsHost[Node] {
  agent : UiHostDevtools[Node]
  server : WsDevtoolsServer[Node]
  announcer : DiscoveryAnnouncer?
  capture_rgba_for_surface : (() -> Result[
    (Int32, Int32, Double, Bytes),
    String,
  ])?
  publish_surface : ((Int32, Int32, Double, Bytes) -> DevtoolsSurfaceFrame?)?
  surface_throttle_ms : Double
  mut frame_seq : Int64
  mut has_published_surface : Bool
  mut last_publish_ms : Double
  mut dirty_surface : Bool
  scroll_dirty : Ref[Bool]
  env_dirty : Ref[Bool]
  mut pending_broadcast : Bool
  event_sink_unsub : () -> Unit
  mut dials : DevtoolsDials?
  mut closed : Bool
}

///|
pub fn[Node] DevtoolsWsHost::start(
  kernel : @UiHost.UiHostSession[Node],
  host~ : String = "127.0.0.1",
  port~ : Int32 = default_devtools_port,
  app_id~ : String,
  app_name~ : String,
  platform~ : String,
  target~ : String = "primary",
  contract_fingerprint~ : String = "",
  serve_frames~ : &ServeFrameSource? = None,
  capture_rgba~ : (() -> Result[(Int32, Int32, Double, Bytes), String])? = None,
  publish_surface~ : ((Int32, Int32, Double, Bytes) -> DevtoolsSurfaceFrame?)? = None,
  surface_throttle_ms~ : Double = 200.0,
  announce~ : Bool = true,
  discovery_ws_path~ : String = "/devtools?push=1&topics=frame,tree,env,dials&credits=6",
  on_env_override~ : ((DevtoolsEnvState) -> Bool)? = None,
  work_meter~ : @fabric.WorkMeter? = None,
  graph~ : @reactive.Graph? = None,
  causal~ : @reactive.CausalRing? = None,
  effect_ui~ : (() -> Array[EffectUiNodeSnapshot])? = None,
  effect_ui_entries~ : (() -> Array[EffectUiEntrySnapshot])? = None,
  effect_ui_restore~ : ((Int32) -> Bool)? = None,
  dials~ : @dials.DialStore? = None,
  now_ms~ : Double = 0.0,
) -> Result[DevtoolsWsHost[Node], String] {
  let agent = UiHostDevtools::new(
    kernel,
    app_id~,
    app_name~,
    platform~,
    target~,
    contract_fingerprint~,
    serve_frames~,
    work_meter~,
    graph~,
    causal~,
    effect_ui~,
    effect_ui_entries~,
    effect_ui_restore~,
  )
  agent.sync_frame(1L)
  let scroll_dirty = Ref(false)
  let env_dirty = Ref(false)
  let raw_event_unsub = kernel.add_global_event_sink(fn(_nid, ev) {
    match ev {
      Scroll(_, _) => scroll_dirty.val = true
      _ => ()
    }
  })
  match on_env_override {
    Some(handler) =>
      agent.set_env_override_handler(
        Some(fn(env) {
          let handled = handler(env)
          if handled {
            env_dirty.val = true
          }
          handled
        }),
      )
    None =>
      agent.set_env_override_handler(
        Some(fn(_env) {
          env_dirty.val = true
          true
        }),
      )
  }
  let server = match WsDevtoolsServer::bind(agent, host~, port~) {
    Ok(s) => s
    Err(e) => {
      raw_event_unsub()
      agent.set_env_override_handler(None)
      agent.detach()
      return Err(e)
    }
  }
  let announcer = if announce {
    match
      DiscoveryAnnouncer::start(
        name=app_id,
        title=app_name,
        service_port=server.local_port(),
        platform~,
        ws_path=discovery_ws_path,
        supports_push=true,
      ) {
      Ok(a) => {
        ignore(a.tick(now_ms, force=true))
        Some(a)
      }
      Err(_) => None
    }
  } else {
    None
  }
  let effective_capture_rgba : (() -> Result[
    (Int32, Int32, Double, Bytes),
    String,
  ])? = match capture_rgba {
    Some(f) => Some(f)
    None =>
      match serve_frames {
        Some(sf) =>
          Some(fn() {
            match sf.capture(None, "rgba") {
              Ok(fr) => Ok((fr.width, fr.height, fr.scale, fr.bytes))
              Err(e) => Err(e)
            }
          })
        None => None
      }
  }
  let host_obj : DevtoolsWsHost[Node] = {
    agent,
    server,
    announcer,
    capture_rgba_for_surface: effective_capture_rgba,
    publish_surface,
    surface_throttle_ms,
    frame_seq: 1L,
    has_published_surface: false,
    last_publish_ms: now_ms,
    dirty_surface: false,
    scroll_dirty,
    env_dirty,
    pending_broadcast: false,
    event_sink_unsub: fn() {
      scroll_dirty.val = false
      env_dirty.val = false
      raw_event_unsub()
    },
    dials: None,
    closed: false,
  }
  match dials {
    Some(store) => host_obj.attach_dials(store)
    None => ()
  }
  ignore(host_obj.publish_surface_now(now_ms~, force=true))
  Ok(host_obj)
}

///|
/// Serve a Dials store to remote consoles (`GetDials`, `DialCommand`, `DialsChanged` push).
/// Replaces any previously attached store.
pub fn[Node] DevtoolsWsHost::attach_dials(
  self : DevtoolsWsHost[Node],
  store : @dials.DialStore,
) -> Unit {
  match self.dials {
    Some(prev) => prev.close()
    None => ()
  }
  let d = DevtoolsDials::new(store)
  self.dials = Some(d)
  let agent = self.agent
  d.install(agent.hub(), fn(tag, payload) {
    agent.handle_extended_unary(tag, payload)
  })
}

///|
pub fn[Node] DevtoolsWsHost::bound_port(self : DevtoolsWsHost[Node]) -> Int32 {
  self.server.local_port()
}

///|
pub fn[Node] DevtoolsWsHost::agent(
  self : DevtoolsWsHost[Node],
) -> UiHostDevtools[Node] {
  self.agent
}

///|
pub fn[Node] DevtoolsWsHost::server(
  self : DevtoolsWsHost[Node],
) -> WsDevtoolsServer[Node] {
  self.server
}

///|
pub fn[Node] DevtoolsWsHost::client_count(self : DevtoolsWsHost[Node]) -> Int32 {
  self.server.client_count()
}

///|
pub fn[Node] DevtoolsWsHost::publish_surface_now(
  self : DevtoolsWsHost[Node],
  now_ms~ : Double = 0.0,
  force~ : Bool = false,
) -> Bool {
  if self.closed {
    return false
  }
  guard self.publish_surface is Some(pub_fn) else { return false }
  guard self.capture_rgba_for_surface is Some(cap_fn) else { return false }
  if !force &&
    self.has_published_surface &&
    now_ms - self.last_publish_ms < self.surface_throttle_ms {
    return false
  }
  self.last_publish_ms = now_ms
  self.dirty_surface = false
  match cap_fn() {
    Ok((w, h, scale, rgba)) =>
      match pub_fn(w, h, scale, rgba) {
        Some(frame) => {
          self.has_published_surface = true
          publish_devtools_surface_metrics(self.agent, frame)
          self.pending_broadcast = true
          true
        }
        None => false
      }
    Err(_) => false
  }
}

///|
/// Call after rendering a UI frame: invalidates `ServeFrameSource`, syncs
/// layout trees (`UiHostDevtools::sync_frame`), marks surface preview dirty,
/// and services active WebSocket subscribers.
pub fn[Node] DevtoolsWsHost::notify_frame(
  self : DevtoolsWsHost[Node],
  now_ms~ : Double = 0.0,
) -> Unit {
  if self.closed {
    return
  }
  match self.serve_frames_ref() {
    Some(sf) => ignore(sf.present())
    None => ()
  }
  self.frame_seq = self.frame_seq + 1L
  self.agent.sync_frame(self.frame_seq)
  if self.server.client_count() > 0 {
    self.dirty_surface = true
    ignore(self.publish_surface_now(now_ms~))
    if self.pending_broadcast {
      self.pending_broadcast = false
      ignore(self.server.broadcast_frame_invalidated(reason="frame"))
    }
    ignore(self.server.poll())
  } else {
    self.dirty_surface = true
  }
}

///|
fn[Node] DevtoolsWsHost::serve_frames_ref(
  self : DevtoolsWsHost[Node],
) -> &ServeFrameSource? {
  self.agent.serve_frames
}

///|
/// Poll WebSocket requests/pushes, discovery beacons, and any deferred
/// scroll/env/surface invalidations.
pub fn[Node] DevtoolsWsHost::poll(
  self : DevtoolsWsHost[Node],
  now_ms~ : Double = 0.0,
) -> Int32 {
  if self.closed {
    return 0
  }
  let mut processed = self.server.poll()
  match self.announcer {
    Some(a) => ignore(a.tick(now_ms))
    None => ()
  }
  if self.server.client_count() == 0 {
    match self.dials {
      Some(d) => d.detach()
      None => ()
    }
    return processed
  }
  match self.dials {
    Some(d) =>
      match
        (if now_ms > 0.0 {
          d.take_changed_at(now_ms)
        } else {
          d.take_changed()
        }) {
        Some(json) =>
          ignore(
            self.server.broadcast_notification(
              dials_changed_tag,
              json,
              topic=dials_topic,
              metered=false,
            ),
          )
        None => ()
      }
    None => ()
  }
  if self.scroll_dirty.val {
    self.scroll_dirty.val = false
    self.frame_seq = self.frame_seq + 1L
    self.agent.sync_frame(self.frame_seq)
    self.dirty_surface = true
    self.pending_broadcast = true
  }
  if self.env_dirty.val {
    self.env_dirty.val = false
    self.frame_seq = self.frame_seq + 1L
    self.agent.sync_frame(self.frame_seq)
    self.dirty_surface = true
    self.pending_broadcast = true
  }
  if self.dirty_surface {
    ignore(self.publish_surface_now(now_ms~))
  }
  if self.pending_broadcast {
    self.pending_broadcast = false
    ignore(self.server.broadcast_frame_invalidated(reason="frame"))
    processed = processed + self.server.poll()
  }
  processed
}

///|
pub fn[Node] DevtoolsWsHost::close(self : DevtoolsWsHost[Node]) -> Unit {
  if self.closed {
    return
  }
  self.closed = true
  match self.dials {
    Some(d) => {
      self.dials = None
      d.close()
    }
    None => ()
  }
  (self.event_sink_unsub)()
  self.agent.set_env_override_handler(None)
  match self.announcer {
    Some(a) => a.close()
    None => ()
  }
  self.server.close()
}
