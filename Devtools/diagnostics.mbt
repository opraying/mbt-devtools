///|
/// Session-level diagnostics capability descriptor installed by hosts.
pub(all) struct DiagnosticsService {
  name : String
  ops : Array[String]
  dispatch : (String, Array[@HostValue.HostArg]) -> Result[
    @HostValue.HostRet,
    String,
  ]
  stop : () -> Result[Unit, String]
}

///|
/// Abstract host capable of installing a session-scoped diagnostics service.
pub(open) trait DiagnosticsCapHost {
  fn install_diagnostics_service(Self, DiagnosticsService) -> Result[
    Unit,
    String,
  ]
}

///|
/// Build a lifecycle-guarded `"diagnostics"` service over `&Diagnostics`.
pub fn make_diagnostics_service(source : &Diagnostics) -> DiagnosticsService {
  let active = Ref(true)
  {
    name: "diagnostics",
    ops: ["host", "runtime", "otlp", "debugger"],
    dispatch: fn(op, _args) {
      if !active.val {
        return Err("diagnostic target retired")
      }
      if op == "debugger" {
        return source.service().map(fn(on) { @HostValue.HostRet::Bool(on) })
      }
      let query : DiagnosticQuery = match op {
        "host" => HostJournal
        "runtime" => RuntimeConfiguration
        "otlp" => ExportMetrics
        _ => return Err("unknown diagnostic operation")
      }
      source.snapshot(query).map(fn(text) { @HostValue.HostRet::Str(text) })
    },
    stop: fn() {
      active.val = false
      Ok(())
    },
  }
}

///|
/// Per-session diagnostics journal pull transport, replacing legacy `@bindings.Session`.
pub fn install_diagnostics_on(
  host : &DiagnosticsCapHost,
  source : &Diagnostics,
) -> Result[Unit, String] {
  host.install_diagnostics_service(make_diagnostics_service(source))
}
