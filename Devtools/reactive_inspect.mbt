///|
/// Native reactive graph inspection & telemetry serializers for Holt DevTools.
/// Connects `@reactive.Graph::stats()` and `@reactive.Graph::snapshot()` to
/// DevTools `trees` (`kind="reactive"`) and `diagnostics` (`ExportMetrics`).

///|
fn reactive_kind_label(k : @reactive.Kind) -> String {
  match k {
    Signal => "signal"
    Memo => "memo"
    Effect => "render_effect"
    UserEffect => "effect"
    Root => "root"
    Free => "free"
  }
}

///|
fn reactive_state_label(state : Int32) -> String {
  match state {
    0 => "clean"
    1 => "stale"
    2 => "pending"
    _ => "unknown"
  }
}

///|
/// Advertises the native `"reactive"` topology tree kind for DevTools Trees.
pub fn trees_reactive_kind(available~ : Bool = true) -> TreeKindInfo {
  {
    kind: "reactive",
    label: "Reactive",
    source: "native",
    available,
    reason: if available {
      None
    } else {
      Some("no reactive graph attached")
    },
  }
}

///|
/// Serializes `@reactive.Graph::stats()` as a JSON metrics payload suitable for
/// DevTools `diagnostics` (`otlp` / `runtime`) snapshots.
pub fn reactive_stats_json(graph : @reactive.Graph) -> String {
  let s = graph.stats()
  let obj : Map[String, Json] = Map([])
  obj["activeNodes"] = Json::number(s.active_nodes.to_double())
  obj["totalSlots"] = Json::number(s.total_slots.to_double())
  obj["evaluations"] = Json::number(s.evaluations.to_double())
  obj["cacheHits"] = Json::number(s.cache_hits.to_double())
  obj["dirtyings"] = Json::number(s.dirtyings.to_double())
  obj["cleanings"] = Json::number(s.cleanings.to_double())
  obj["projectionPrunes"] = Json::number(s.projection_prunes.to_double())
  obj["edgeReuses"] = Json::number(s.edge_reuses.to_double())
  obj["edgeAllocs"] = Json::number(s.edge_allocs.to_double())
  obj["disposals"] = Json::number(s.disposals.to_double())
  Json::object(obj).stringify()
}

///|
/// Serializes a chunked DevTools Trees snapshot (`kind="reactive"`) from
/// `@reactive.Graph::snapshot()`, preserving dependency observation order.
pub fn reactive_tree_snapshot_json(
  graph : @reactive.Graph,
  revision~ : Int32 = 1,
  frame~ : Int32 = 0,
  offset~ : Int32 = 0,
  limit~ : Int32 = TREE_CHUNK,
) -> String {
  let snap = graph.snapshot()
  let total = snap.length()
  let start = if offset < 0 {
    0
  } else if offset > total {
    total
  } else {
    offset
  }
  let max_n = if limit <= 0 { TREE_CHUNK } else { limit }
  let end = (start + max_n).min(total)
  let nodes : Array[Json] = []
  for i in start..<end {
    let n = snap[i]
    let row : Map[String, Json] = Map([])
    row["id"] = Json::number(n.id.to_double())
    row["kind"] = Json::string(reactive_kind_label(n.kind))
    row["lazy"] = Json::boolean(n.lazy_eval)
    row["state"] = Json::string(reactive_state_label(n.state))
    row["owner"] = Json::number(n.owner.to_double())
    row["observerCount"] = Json::number(n.observer_count.to_double())
    row["dependencies"] = Json::array(
      n.dependencies.map(d => Json::number(d.to_double())),
    )
    row["disposed"] = Json::boolean(n.disposed)
    row["parked"] = Json::boolean(n.parked)
    nodes.push(Json::object(row))
  }
  let root : Map[String, Json] = Map([])
  root["kind"] = Json::string("reactive")
  root["revision"] = Json::number(revision.to_double())
  root["frame"] = Json::number(frame.to_double())
  root["offset"] = Json::number(start.to_double())
  root["total"] = Json::number(total.to_double())
  root["nodes"] = Json::array(nodes)
  Json::object(root).stringify()
}

///|
fn causal_event_kind_label(kind : @reactive.CausalEventKind) -> String {
  match kind {
    Fact(f) => "fact:\{f}"
    Consequence(c) => "consequence:\{c}"
  }
}

///|
/// Serialize a `@reactive.CausalRing` (enabled status, capacity, counts, and
/// causal chain entries) as JSON for DevTools telemetry & diagnostics.
pub fn reactive_causal_json(ring : @reactive.CausalRing) -> String {
  let entries_json : Array[Json] = []
  for entry in ring.entries() {
    let row : Map[String, Json] = Map([])
    row["seq"] = Json::number(entry.seq.to_double())
    row["cause"] = Json::number(entry.cause.raw().to_double())
    row["root"] = Json::number(entry.root.raw().to_double())
    row["parent"] = Json::number(entry.parent.raw().to_double())
    row["frame"] = Json::number(entry.frame.to_double())
    row["kind"] = Json::string(causal_event_kind_label(entry.kind))
    row["label"] = Json::string(entry.label)
    entries_json.push(Json::object(row))
  }
  let obj : Map[String, Json] = Map([])
  obj["enabled"] = Json::boolean(ring.is_enabled())
  obj["capacity"] = Json::number(ring.capacity().to_double())
  obj["len"] = Json::number(ring.len().to_double())
  obj["frame"] = Json::number(ring.frame().to_double())
  obj["totalRecorded"] = Json::number(ring.total_recorded().to_double())
  obj["droppedCount"] = Json::number(ring.dropped_count().to_double())
  obj["entries"] = Json::array(entries_json)
  Json::object(obj).stringify()
}

///|
/// Serialize strict read-guard untracked-read violations as JSON.
pub fn reactive_read_guard_json(violations : Array[String]) -> String {
  let obj : Map[String, Json] = Map([])
  obj["count"] = Json::number(violations.length().to_double())
  obj["violations"] = Json::array(violations.map(fn(v) { Json::string(v) }))
  Json::object(obj).stringify()
}
