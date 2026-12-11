///|
/// Shared `debugInspect` / `debugRectXY` / `debugRectWH` dispatch for every
/// platform host. Platforms supply frame resolve + optional paint.

///|
/// Pack `(a, b)` as i16 halves in one i32 — matches Rust `Ui::debug_rect_*`.
pub fn pack_i16_pair(a : Double, b : Double) -> Int32 {
  let ai = a.to_int().reinterpret_as_uint().land(0xffffU)
  let bi = b.to_int().reinterpret_as_uint().land(0xffffU)
  (ai | (bi << 16)).reinterpret_as_int()
}

///|
/// Map a ui-host kernel node's last layout frame into `InspectRect`.
pub fn[Node] resolve_kernel_frame(
  kernel : @UiHost.UiHostSession[Node],
  node_id : Int32,
) -> InspectRect? {
  kernel
  .frame_of_id(node_id)
  .map(fn(fr) { { x: fr.x, y: fr.y, w: fr.w, h: fr.h, } })
}

///|
fn debug_arg_f64(args : Array[@HostValue.HostArg], index : Int32) -> Double {
  match args.get(index) {
    Some(@HostValue.HostArg::Number(n)) => n
    _ => 0.0
  }
}

///|
/// Returns `Some` when `name` is a debug inspect op handled here.
pub fn try_debug_ui_op(
  inspect : &InspectOverlay,
  resolve : (Int32) -> InspectRect?,
  paint : (InspectRect?) -> Unit,
  name : String,
  args : Array[@HostValue.HostArg],
) -> Result[@HostValue.HostRet, String]? {
  if name == "debugInspect" {
    let id = debug_arg_f64(args, 0).to_int()
    let frame = if id == 0 { None } else { resolve(id) }
    inspect.set_highlight(id, frame)
    paint(frame)
    return Some(Ok(@HostValue.HostRet::Void))
  }
  if name == "debugPause" {
    let on = debug_arg_f64(args, 0) != 0.0
    debug_pause(on)
    return Some(Ok(@HostValue.HostRet::Void))
  }
  if name == "debugStep" {
    debug_step()
    return Some(Ok(@HostValue.HostRet::Void))
  }
  if name == "__dbgActive" {
    return Some(Ok(@HostValue.HostRet::Bool(dbg_active())))
  }
  if name == "debugRectXY" {
    match inspect.last_rect() {
      None => return Some(Ok(@HostValue.HostRet::Number(-1.0)))
      Some(r) => {
        let packed = pack_i16_pair(r.x, r.y)
        return Some(Ok(@HostValue.HostRet::Number(packed.to_double())))
      }
    }
  }
  if name == "debugRectWH" {
    match inspect.last_rect() {
      None => return Some(Ok(@HostValue.HostRet::Number(-1.0)))
      Some(r) => {
        let packed = pack_i16_pair(r.w, r.h)
        return Some(Ok(@HostValue.HostRet::Number(packed.to_double())))
      }
    }
  }
  None
}

///|
/// No-op paint for Memory / platforms without chrome yet.
pub fn paint_noop(_ : InspectRect?) -> Unit {

}
