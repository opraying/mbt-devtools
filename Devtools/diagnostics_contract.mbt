///|
/// Query only the requested real journal/view; a host metric poll must not also
/// serialize OTLP or walk the VM heap. Immutable snapshots retain no VM roots.
pub(all) enum DiagnosticQuery {
  HostJournal
  RuntimeConfiguration
  ExportMetrics
}

///|
/// What a guest engine exposes to the diagnostics pull transport.
pub(open) trait Diagnostics {
  fn snapshot(Self, query : DiagnosticQuery) -> Result[String, String]
  fn publish_frame(Self, nodes : UInt32, content_dirty : UInt32) -> Result[
    Unit,
    String,
  ]
  fn service(Self) -> Result[Bool, String]
}
