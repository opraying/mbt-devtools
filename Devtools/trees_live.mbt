///|
/// Full `(x, y, w, h)` node box snapshot collected from a `UiHostSession[Node]`.
pub(all) struct KernelNodeBox {
  id : Int32
  parent_id : Int32
  depth : Int32
  kind : String
  testid : String?
  x : Double
  y : Double
  w : Double
  h : Double
}

///|
pub fn normalize_node_kind_tag(raw : String) -> String {
  if raw.has_prefix("ui:custom:") {
    let custom = raw.clamped_view(start=10, end=raw.length()).to_owned()
    if custom != "" {
      custom
    } else {
      "custom"
    }
  } else if raw.has_prefix("ui:") {
    raw.clamped_view(start=3, end=raw.length()).to_owned()
  } else {
    raw
  }
}

///|
/// Walk `kernel` depth-first from `root_id()` and collect window-absolute layout boxes and testids.
pub fn[Node] collect_kernel_node_boxes(
  kernel : @UiHost.UiHostSession[Node],
) -> Array[KernelNodeBox] {
  let rows : Array[KernelNodeBox] = []
  fn walk(id : Int32, parent : Int32, depth : Int32, ox : Double, oy : Double) {
    let f = kernel.frame_of_id(id)
    let ax = ox + f.map_or(0.0, fn(r) { r.x })
    let ay = oy + f.map_or(0.0, fn(r) { r.y })
    let w = f.map_or(0.0, fn(r) { r.w })
    let h = f.map_or(0.0, fn(r) { r.h })
    rows.push({
      id,
      parent_id: parent,
      depth,
      kind: match kernel.node_kind_of(id) {
        Some(k) => normalize_node_kind_tag(k.tag())
        None => "unknown"
      },
      testid: kernel.node_testid_of(id),
      x: ax,
      y: ay,
      w,
      h,
    })
    let (child_ox, child_oy) = match kernel.get_node(id) {
      Some(live) =>
        if live.kind == Scroll {
          (ax - live.scroll_offset_x, ay - live.scroll_offset_y)
        } else {
          (ax, ay)
        }
      None => (ax, ay)
    }
    for ch in kernel.children_of(id) {
      walk(ch, id, depth + 1, child_ox, child_oy)
    }
  }
  walk(kernel.root_id(), -1, 0, 0.0, 0.0)
  rows
}

///|
/// Convert a `UiHostSession[Node]` tree into `TreeRowMem` rows for DevTools Trees.
pub fn[Node] collect_kernel_tree_rows(
  kernel : @UiHost.UiHostSession[Node],
) -> Array[TreeRowMem] {
  collect_kernel_node_boxes(kernel).map(fn(b) {
    {
      id: b.id.to_int64(),
      parent_id: b.parent_id.to_int64(),
      depth: b.depth,
      kind: b.kind,
      name: b.testid,
      box_x: b.x,
      box_y: b.y,
      box_w: b.w,
      box_h: b.h,
    }
  })
}

///|
fn upsert_attr_pair(
  pairs : Array[(String, String)],
  key : String,
  value : String,
  overwrite~ : Bool,
) -> Unit {
  let mut i = 0
  while i < pairs.length() {
    if pairs[i].0 == key {
      if overwrite {
        pairs[i] = (key, value)
      }
      return
    }
    i = i + 1
  }
  pairs.push((key, value))
}

///|
fn extract_node_text_preview(
  props : Map[String, @UiHostCore.HostProp],
) -> String {
  let raw = match props.get("text") {
    Some(Text(s)) => s
    Some(CustomProp(_, Str(s))) => s
    _ =>
      match props.get("title") {
        Some(Title(s)) => s
        Some(CustomProp(_, Str(s))) => s
        _ =>
          match props.get("value") {
            Some(Value(s)) => s
            Some(CustomProp(_, Str(s))) => s
            _ => ""
          }
      }
  }
  if raw == "" {
    return ""
  }
  let mut secure = false
  for skey in ["secure", "custom:secure"] {
    match props.get(skey) {
      Some(CustomProp(_, Bool(true))) | Some(CustomProp(_, Str("true"))) =>
        secure = true
      _ => ()
    }
  }
  if !secure {
    for tkey in ["type", "custom:type"] {
      match props.get(tkey) {
        Some(CustomProp(_, Str(t))) if t.to_lower() == "password" =>
          secure = true
        _ => ()
      }
    }
  }
  if secure {
    return "[redacted]"
  }
  if raw.length() > 80 {
    raw.clamped_view(start=0, end=80).to_owned()
  } else {
    raw
  }
}

///|
/// Sync live `class`, `role`, and `text` attributes from `UiHostSession` nodes
/// into `MemoryCoreTrees` without clobbering existing manually attached `attrs`.
pub fn[Node] sync_kernel_tree_attrs(
  trees : MemoryCoreTrees,
  kernel : @UiHost.UiHostSession[Node],
  target : String,
) -> Unit {
  let boxes = collect_kernel_node_boxes(kernel)
  for b in boxes {
    match kernel.get_node(b.id) {
      None => ()
      Some(live) => {
        let row_id = b.id.to_int64()
        let existing = trees.row_attrs(target, row_id)
        let merged : Array[(String, String)] = []
        for pair in existing {
          merged.push(pair)
        }
        let mut changed = false
        if live.class_name != "" {
          upsert_attr_pair(merged, "class", live.class_name, overwrite=true)
          changed = true
        }
        for rkey in ["role", "custom:role"] {
          match live.props.get(rkey) {
            Some(CustomProp(_, Str(r))) if r != "" => {
              upsert_attr_pair(merged, "role", r, overwrite=false)
              changed = true
            }
            _ => ()
          }
        }
        let text_preview = extract_node_text_preview(live.props)
        if text_preview != "" {
          upsert_attr_pair(merged, "text", text_preview, overwrite=true)
          changed = true
        }
        if changed {
          trees.set_row_attrs(target, row_id, merged)
        }
      }
    }
  }
}

///|
/// Publish the ui-host kernel tree (ids, kinds, testids, frames) into
/// `TreeSource` (Memory path) and the NativePanels trees table.
pub fn[Node] publish_kernel_trees(
  trees : &TreeSource,
  kernel : @UiHost.UiHostSession[Node],
  target : String,
  frame : Int64,
) -> Unit {
  let rows = collect_kernel_tree_rows(kernel)
  let snap = { frame, rows, }
  trees.publish(target, snap, snap)
  // SchemaServe NativePanels trees table (WatchTrees / ListTreeKinds).
  native_trees_publish(target, snap, snap)
  protocol_stats_note_frame(frame.to_int(), rows.length())
}
