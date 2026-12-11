///|
/// Process-wide debug session: pause/step + whether DevTools RPC is mounted.
/// Platforms gate guest turns with `should_run_guest_turn`.

///|
struct DebugSession {
  mut paused : Bool
  mut step_pending : Bool
  mut dbg_active : Bool
}

///|
let debug_session : DebugSession = {
  paused: false,
  step_pending: false,
  dbg_active: false,
}

///|
pub fn set_dbg_active(on : Bool) -> Unit {
  debug_session.dbg_active = on
}

///|
pub fn dbg_active() -> Bool {
  debug_session.dbg_active
}

///|
pub fn debug_pause(on : Bool) -> Unit {
  debug_session.paused = on
  if !on {
    debug_session.step_pending = false
  }
}

///|
/// Arm exactly one guest turn while paused.
pub fn debug_step() -> Unit {
  if debug_session.paused {
    debug_session.step_pending = true
  }
}

///|
pub fn debug_paused() -> Bool {
  debug_session.paused
}

///|
/// Whether the display loop should run the guest turn this frame.
pub fn should_run_guest_turn() -> Bool {
  if !debug_session.paused {
    return true
  }
  if debug_session.step_pending {
    debug_session.step_pending = false
    return true
  }
  false
}
