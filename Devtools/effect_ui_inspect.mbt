///|
/// Effect UI component tree & MessageLog inspection serializers for Holt DevTools.
/// Parallel to `reactive_inspect.mbt`: advertises `kind="effect-ui"` for
/// `ListTreeKinds` / `WatchTrees` and encodes chunked JSON tree snapshots.

///|
/// Snapshot of one mounted Effect UI component instance.
pub(all) struct EffectUiNodeSnapshot {
  id : Int32
  parent_id : Int32
  depth : Int32
  path : String
  component : String
  model_json : String
  last_msg : String
  seq : Int32
  commands : Int32
  subscriptions : Int32
}

///|
/// Advertises the guest `"effect-ui"` tree kind for DevTools Trees.
pub fn trees_effect_ui_kind(available~ : Bool = false) -> TreeKindInfo {
  {
    kind: "effect-ui",
    label: "Effect UI",
    source: "guest",
    available,
    reason: if available {
      None
    } else {
      Some("no Effect UI root mounted")
    },
  }
}

///|
/// Serializes a chunked DevTools Trees snapshot (`kind="effect-ui"`) from
/// mounted Effect UI component instance snapshots.
pub fn effect_ui_tree_snapshot_json(
  nodes : Array[EffectUiNodeSnapshot],
  revision~ : Int32 = 1,
  frame~ : Int32 = 0,
  offset~ : Int32 = 0,
  limit~ : Int32 = TREE_CHUNK,
) -> String {
  let total = nodes.length()
  let start = if offset < 0 {
    0
  } else if offset > total {
    total
  } else {
    offset
  }
  let max_n = if limit <= 0 { TREE_CHUNK } else { limit }
  let end = (start + max_n).min(total)
  let rows : Array[Json] = []
  for i in start..<end {
    let n = nodes[i]
    let attrs : Array[Json] = [
      Json::object(
        Map([
          ("name", Json::string("component")),
          ("value", Json::string(n.component)),
        ]),
      ),
      Json::object(
        Map([("name", Json::string("path")), ("value", Json::string(n.path))]),
      ),
      Json::object(
        Map([
          ("name", Json::string("model")),
          ("value", Json::string(redact_json_text(n.model_json))),
        ]),
      ),
      Json::object(
        Map([
          ("name", Json::string("lastMessage")),
          ("value", Json::string(n.last_msg)),
        ]),
      ),
      Json::object(
        Map([
          ("name", Json::string("seq")),
          ("value", Json::number(n.seq.to_double())),
        ]),
      ),
      Json::object(
        Map([
          ("name", Json::string("commands")),
          ("value", Json::number(n.commands.to_double())),
        ]),
      ),
      Json::object(
        Map([
          ("name", Json::string("subscriptions")),
          ("value", Json::number(n.subscriptions.to_double())),
        ]),
      ),
    ]
    let row : Map[String, Json] = Map([])
    row["id"] = Json::number(n.id.to_double())
    row["parentId"] = Json::number(n.parent_id.to_double())
    row["depth"] = Json::number(n.depth.to_double())
    row["kind"] = Json::string(n.component)
    row["name"] = Json::string(n.path)
    row["attrs"] = Json::array(attrs)
    rows.push(Json::object(row))
  }
  let root : Map[String, Json] = Map([])
  root["kind"] = Json::string("effect-ui")
  root["revision"] = Json::number(revision.to_double())
  root["frame"] = Json::number(frame.to_double())
  root["offset"] = Json::number(start.to_double())
  root["total"] = Json::number(total.to_double())
  root["nodes"] = Json::array(rows)
  Json::object(root).stringify()
}

///|
/// Convert one Effect UI node snapshot to a `WatchTrees` row for the
/// SchemaBinary `effect-ui` tree kind (same shape `WatchTrees` layout rows
/// use: `kind` is the component name, `name` is the instance path).
pub fn effect_ui_tree_row(n : EffectUiNodeSnapshot) -> TreeRowMem {
  {
    id: n.id.to_int64(),
    parent_id: n.parent_id.to_int64(),
    depth: n.depth,
    kind: n.component,
    name: Some(n.path),
    box_x: 0.0,
    box_y: 0.0,
    box_w: 0.0,
    box_h: 0.0,
  }
}

///|
/// One recorded Effect UI runtime log entry (causal MessageLog row) for the
/// Effect UI inspector's Messages/Commands timeline. `kind` mirrors the
/// runtime's entry kinds (`"msg"` / `"cmd"` / `"service"` / `"host"` /
/// `"shared"`); `model_json` is the instance model JSON recorded at entry
/// time (empty when the host recorded no snapshot for this entry).
pub(all) struct EffectUiEntrySnapshot {
  seq : Int32
  path : String
  kind : String
  detail : String
  model_json : String
}

///|
/// Serialize recorded Effect UI entries as one JSON document
/// (`kind="effect-ui-entries"`, redacted `model` per row).
pub fn effect_ui_entries_json(
  entries : Array[EffectUiEntrySnapshot],
  revision~ : Int32 = 1,
  frame~ : Int32 = 0,
) -> String {
  let rows : Array[Json] = []
  for e in entries {
    let row : Map[String, Json] = Map([])
    row["seq"] = Json::number(e.seq.to_double())
    row["path"] = Json::string(e.path)
    row["kind"] = Json::string(e.kind)
    row["detail"] = Json::string(e.detail)
    row["model"] = Json::string(redact_json_text(e.model_json))
    rows.push(Json::object(row))
  }
  let root : Map[String, Json] = Map([])
  root["kind"] = Json::string("effect-ui-entries")
  root["revision"] = Json::number(revision.to_double())
  root["frame"] = Json::number(frame.to_double())
  root["total"] = Json::number(entries.length().to_double())
  root["entries"] = Json::array(rows)
  Json::object(root).stringify()
}

///|
/// Inspector attributes for one Effect UI node snapshot, mirroring the JSON
/// serializer above (`component` / `path` / redacted `model` / `lastMessage`
/// / `seq` / `commands` / `subscriptions`).
pub fn effect_ui_node_attrs(
  n : EffectUiNodeSnapshot,
) -> Array[(String, String)] {
  [
    ("component", n.component),
    ("path", n.path),
    ("model", redact_json_text(n.model_json)),
    ("lastMessage", n.last_msg),
    ("seq", n.seq.to_string()),
    ("commands", n.commands.to_string()),
    ("subscriptions", n.subscriptions.to_string()),
  ]
}
