///|
/// Memory stand-in for the host tree surfaces.
/// Kinds + Fixed/Memory CoreTrees publish + render guest relay.
/// The live UI walk / AppKit post-present publish stays in the host.

///|
/// Rows per chunk unless the caller asks otherwise (guest `TREE_CHUNK`).
pub const TREE_CHUNK : Int32 = 256

///|
/// One Trees kind column as the agent lists it.
pub(all) struct TreeKindInfo {
  kind : String
  label : String
  /// `"guest"` or `"native"`.
  source : String
  available : Bool
  reason : String?
}

///|
/// `render`, as the guest lists it.
pub fn trees_render_kind() -> TreeKindInfo {
  {
    kind: "render",
    label: "Render",
    source: "guest",
    available: true,
    reason: None,
  }
}

///|
/// Host-served kinds. `layout` / `draw` need a tree source; `native` /
/// `gpu` stay unavailable until a host source exists.
pub fn trees_native_kinds(has_source : Bool) -> Array[TreeKindInfo] {
  let reason = if has_source {
    None
  } else {
    Some("no tree source for this target")
  }
  [
    {
      kind: "layout",
      label: "Layout",
      source: "native",
      available: has_source,
      reason,
    },
    {
      kind: "draw",
      label: "Draw",
      source: "native",
      available: has_source,
      reason,
    },
    {
      kind: "native",
      label: "Native",
      source: "native",
      available: false,
      reason: Some("native overlays are not served yet"),
    },
    {
      kind: "gpu",
      label: "GPU",
      source: "native",
      available: false,
      reason: Some("gpu regions are not served yet"),
    },
  ]
}

///|
/// Kinds this agent advertises, then `render` (the guest's) first.
pub fn trees_kinds_for(has_source : Bool) -> Array[TreeKindInfo] {
  let kinds = [trees_render_kind()]
  let native = trees_native_kinds(has_source)
  let mut i = 0
  while i < native.length() {
    kinds.push(native[i])
    i = i + 1
  }
  kinds
}

///|
fn trees_find_kind(kinds : Array[TreeKindInfo], name : String) -> TreeKindInfo? {
  let mut i = 0
  while i < kinds.length() {
    if kinds[i].kind == name {
      return Some(kinds[i])
    }
    i = i + 1
  }
  None
}

///|
/// Empty Trees chunk stand-in (no rows).
fn trees_empty_snap(kind : String) -> String {
  "{\"kind\":\"\{kind}\",\"revision\":1,\"frame\":0,\"offset\":0,\"total\":0,\"nodes\":[]}"
}

///|
/// Snapshot / watch stand-in: layout/draw need a source; render is a
/// guest relay (Partial — use `trees_relay_render` with a guest table);
/// native/gpu stay unsupported.
pub fn trees_snapshot_or_unsupported(
  kind : String,
  has_source : Bool,
) -> Result[String, String] {
  if kind == "render" {
    return Err("relay:render")
  }
  if kind == "layout" || kind == "draw" {
    if has_source {
      return Ok(trees_empty_snap(kind))
    }
    return Err("unsupported:\{kind} is not served (no tree source)")
  }
  if kind == "native" || kind == "gpu" {
    return Err("unsupported:\{kind} is not served")
  }
  Err("unsupported:\{kind} is not served")
}

///|
/// One Memory tree row (subset of generated TreeRow for Fixed source).
pub(all) struct TreeRowMem {
  id : Int64
  parent_id : Int64
  depth : Int32
  kind : String
  name : String?
  box_x : Double
  box_y : Double
  box_w : Double
  box_h : Double
}

///|
pub fn TreeRowMem::new(
  id : Int64,
  parent_id : Int64,
  depth : Int32,
  kind : String,
  name~ : String? = None,
  box_x~ : Double = 0.0,
  box_y~ : Double = 0.0,
  box_w~ : Double = 0.0,
  box_h~ : Double = 0.0,
) -> TreeRowMem {
  { id, parent_id, depth, kind, name, box_x, box_y, box_w, box_h, }
}

///|
/// One Memory tree snapshot (Rust `TreeSnapshotData`).
pub(all) struct TreeSnapshotMem {
  frame : Int64
  rows : Array[TreeRowMem]
}

///|
/// Memory CoreTrees table — publish layout/draw rows per target.
/// Live Ui walk after present stays Keep-Rust (`host-runtime::trees`).
pub(all) struct MemoryCoreTrees {
  mut layout : Map[String, TreeSnapshotMem]
  mut draw : Map[String, TreeSnapshotMem]
  mut attrs : Map[String, Map[Int64, Array[(String, String)]]]
  mut stamp_kind : Bool
}

///|
pub fn MemoryCoreTrees::new() -> MemoryCoreTrees {
  { layout: Map([]), draw: Map([]), attrs: Map([]), stamp_kind: false, }
}

///|
/// Store redacted inspector attribute pairs for `(target, row_id)`.
pub fn MemoryCoreTrees::set_row_attrs(
  self : MemoryCoreTrees,
  target : String,
  row_id : Int64,
  pairs : Array[(String, String)],
) -> Unit {
  let table = match self.attrs.get(target) {
    Some(m) => m
    None => {
      let m : Map[Int64, Array[(String, String)]] = Map([])
      self.attrs.set(target, m)
      m
    }
  }
  table.set(row_id, redact_sensitive_pairs(pairs))
}

///|
/// Read redacted inspector attribute pairs for `(target, row_id)`.
pub fn MemoryCoreTrees::row_attrs(
  self : MemoryCoreTrees,
  target : String,
  row_id : Int64,
) -> Array[(String, String)] {
  match self.attrs.get(target) {
    Some(table) =>
      match table.get(row_id) {
        Some(pairs) => redact_sensitive_pairs(pairs)
        None => []
      }
    None => []
  }
}

///|
/// Clear stored inspector row attributes for `target`.
pub fn MemoryCoreTrees::clear_row_attrs(
  self : MemoryCoreTrees,
  target : String,
) -> Unit {
  self.attrs.remove(target)
}

///|
/// Publish layout + draw snapshots for `target` (Memory stand-in for
/// `host-runtime::trees::publish` after present).
pub fn MemoryCoreTrees::publish(
  self : MemoryCoreTrees,
  target : String,
  layout : TreeSnapshotMem,
  draw : TreeSnapshotMem,
) -> Unit {
  self.layout.set(target, layout)
  self.draw.set(target, draw)
}

///|
pub fn MemoryCoreTrees::snapshot(
  self : MemoryCoreTrees,
  target : String,
  kind : String,
) -> Result[TreeSnapshotMem?, String] {
  if kind != "layout" && kind != "draw" {
    return Err("unsupported:\{kind}")
  }
  let table = if kind == "layout" { self.layout } else { self.draw }
  match table.get(target) {
    None => Ok(None)
    Some(snap) => {
      // Preserve semantic node kinds for live trees; fixed source stamps kind.
      let rows : Array[TreeRowMem] = []
      let mut i = 0
      while i < snap.rows.length() {
        let r = snap.rows[i]
        let row_kind = if self.stamp_kind || r.kind == "" {
          kind
        } else {
          r.kind
        }
        rows.push({
          id: r.id,
          parent_id: r.parent_id,
          depth: r.depth,
          kind: row_kind,
          name: r.name,
          box_x: r.box_x,
          box_y: r.box_y,
          box_w: r.box_w,
          box_h: r.box_h,
        })
        i = i + 1
      }
      Ok(Some({ frame: snap.frame, rows, }))
    }
  }
}

///|
/// Split rows into Trees chunks of `size` (at least one empty chunk).
pub fn trees_chunk_rows(
  kind : String,
  revision : Int64,
  frame : Int64,
  rows : Array[TreeRowMem],
  size : Int32,
) -> Array[String] {
  let step = if size < 1 { 1 } else { size }
  let out : Array[String] = []
  let total = rows.length()
  if total == 0 {
    out.push(
      "{\"kind\":\"\{kind}\",\"revision\":\{revision},\"frame\":\{frame},\"offset\":0,\"total\":0,\"nodes\":[]}",
    )
    return out
  }
  let mut offset = 0
  while offset < total {
    let end = if offset + step < total { offset + step } else { total }
    let mut nodes = "["
    let mut i = offset
    while i < end {
      if i > offset {
        nodes = nodes + ","
      }
      let r = rows[i]
      let name = match r.name {
        None => "null"
        Some(n) => "\"\{n}\""
      }
      nodes = nodes +
        "{\"id\":\{r.id},\"parent_id\":\{r.parent_id},\"depth\":\{r.depth},\"kind\":\"\{r.kind}\",\"name\":\{name},\"box\":{\"x\":\{r.box_x},\"y\":\{r.box_y},\"w\":\{r.box_w},\"h\":\{r.box_h}}}"
      i = i + 1
    }
    nodes = nodes + "]"
    out.push(
      "{\"kind\":\"\{kind}\",\"revision\":\{revision},\"frame\":\{frame},\"offset\":\{offset},\"total\":\{total},\"nodes\":\{nodes}}",
    )
    offset = end
  }
  out
}

///|
/// Split rows into Trees chunks of `size` with redacted `attrs` per row.
pub fn trees_chunk_rows_with_attrs(
  kind : String,
  revision : Int64,
  frame : Int64,
  rows : Array[TreeRowMem],
  size : Int32,
  row_attrs : Map[Int64, Array[(String, String)]],
) -> Array[String] {
  let step = if size < 1 { 1 } else { size }
  let out : Array[String] = []
  let total = rows.length()
  if total == 0 {
    out.push(
      "{\"kind\":\"\{kind}\",\"revision\":\{revision},\"frame\":\{frame},\"offset\":0,\"total\":0,\"nodes\":[]}",
    )
    return out
  }
  let mut offset = 0
  while offset < total {
    let end = if offset + step < total { offset + step } else { total }
    let nodes : Array[Json] = []
    let mut i = offset
    while i < end {
      let r = rows[i]
      let row_obj : Map[String, Json] = Map([])
      row_obj["id"] = Json::number(r.id.to_double())
      row_obj["parent_id"] = Json::number(r.parent_id.to_double())
      row_obj["depth"] = Json::number(r.depth.to_double())
      row_obj["kind"] = Json::string(r.kind)
      match r.name {
        None => row_obj["name"] = Json::null()
        Some(n) => row_obj["name"] = Json::string(n)
      }
      let box_obj : Map[String, Json] = Map([])
      box_obj["x"] = Json::number(r.box_x)
      box_obj["y"] = Json::number(r.box_y)
      box_obj["w"] = Json::number(r.box_w)
      box_obj["h"] = Json::number(r.box_h)
      row_obj["box"] = Json::object(box_obj)
      let attrs_arr : Array[Json] = []
      match row_attrs.get(r.id) {
        Some(pairs) =>
          for pair in redact_sensitive_pairs(pairs) {
            let a_obj : Map[String, Json] = Map([])
            a_obj["name"] = Json::string(pair.0)
            a_obj["value"] = Json::string(pair.1)
            attrs_arr.push(Json::object(a_obj))
          }
        None => ()
      }
      row_obj["attrs"] = Json::array(attrs_arr)
      nodes.push(Json::object(row_obj))
      i = i + 1
    }
    let chunk_obj : Map[String, Json] = Map([])
    chunk_obj["kind"] = Json::string(kind)
    chunk_obj["revision"] = Json::number(revision.to_double())
    chunk_obj["frame"] = Json::number(frame.to_double())
    chunk_obj["offset"] = Json::number(offset.to_double())
    chunk_obj["total"] = Json::number(total.to_double())
    chunk_obj["nodes"] = Json::array(nodes)
    out.push(Json::object(chunk_obj).stringify())
    offset = end
  }
  out
}

///|
/// Fixed CoreTrees factory (Rust test `Fixed`).
pub fn trees_fixed_source(
  frame : Int64,
  rows : Array[TreeRowMem],
) -> MemoryCoreTrees {
  let src = MemoryCoreTrees::new()
  src.stamp_kind = true
  let snap = { frame, rows, }
  src.publish("1", snap, snap)
  src
}

///|
/// Memory guest render table — agent relays TreeSnapshot for `render`.
pub(all) struct TreesRenderGuest {
  mut snaps : Map[String, String]
}

///|
pub fn TreesRenderGuest::new() -> TreesRenderGuest {
  { snaps: Map([]), }
}

///|
/// Guest installs a render snapshot for `target` (Memory panel-server).
pub fn TreesRenderGuest::serve_render(
  self : TreesRenderGuest,
  target : String,
  snap_json : String,
) -> Unit {
  self.snaps.set(target, snap_json)
}

///|
/// Agent-side render relay (beyond `relay:render` stub). Missing guest →
/// same error as unsupported stub; present guest → chunk JSON.
pub fn trees_relay_render(
  guest : TreesRenderGuest,
  target : String,
) -> Result[String, String] {
  match guest.snaps.get(target) {
    None => Err("relay:render")
    Some(snap) => Ok(snap)
  }
}

///|
/// Cheap generated-layout presence check (Trees group name + fingerprint).
fn trees_layout_ok() -> Bool {
  let g = trees_group()
  g.name == "Trees" && g.fingerprint == TREES_FINGERPRINT && TREE_CHUNK == 256
}

///|
/// Memory Trees smoke flags for `__holtRpcProbe`.
pub fn rpc_devtools_trees_smoke() -> Result[String, String] {
  let kinds = trees_kinds_for(false)
  if kinds.length() != 5 {
    return Err("trees kinds len \{kinds.length()} want 5")
  }
  match trees_find_kind(kinds, "render") {
    None => return Err("render kind missing")
    Some(k) =>
      if !k.available || k.source != "guest" {
        return Err("render should be available guest")
      }
  }
  match trees_find_kind(kinds, "layout") {
    None => return Err("layout kind missing")
    Some(k) => {
      if k.available {
        return Err("layout available without source")
      }
      match k.reason {
        Some("no tree source for this target") => ()
        Some(other) => return Err("layout reason \{other}")
        None => return Err("layout reason missing")
      }
    }
  }
  match trees_find_kind(kinds, "draw") {
    None => return Err("draw kind missing")
    Some(k) => {
      if k.available {
        return Err("draw available without source")
      }
      match k.reason {
        Some("no tree source for this target") => ()
        Some(other) => return Err("draw reason \{other}")
        None => return Err("draw reason missing")
      }
    }
  }
  match trees_find_kind(kinds, "native") {
    None => return Err("native kind missing")
    Some(k) => {
      if k.available {
        return Err("native should be unavailable")
      }
      match k.reason {
        Some("native overlays are not served yet") => ()
        Some(other) => return Err("native reason \{other}")
        None => return Err("native reason missing")
      }
    }
  }
  match trees_find_kind(kinds, "gpu") {
    None => return Err("gpu kind missing")
    Some(k) => {
      if k.available {
        return Err("gpu should be unavailable")
      }
      match k.reason {
        Some("gpu regions are not served yet") => ()
        Some(other) => return Err("gpu reason \{other}")
        None => return Err("gpu reason missing")
      }
    }
  }

  match trees_snapshot_or_unsupported("layout", false) {
    Ok(_) => return Err("layout snap should be unsupported without source")
    Err(msg) =>
      if msg.find("unsupported:") is None || msg.find("no tree source") is None {
        return Err("layout unsupported msg \{msg}")
      }
  }
  match trees_snapshot_or_unsupported("draw", false) {
    Ok(_) => return Err("draw snap should be unsupported without source")
    Err(msg) =>
      if msg.find("unsupported:") is None {
        return Err("draw unsupported msg \{msg}")
      }
  }
  match trees_snapshot_or_unsupported("layout", true) {
    Err(e) => return Err("layout with source: \{e}")
    Ok(snap) =>
      if snap.find("\"total\":0") is None {
        return Err("layout empty snap \{snap}")
      }
  }
  match trees_snapshot_or_unsupported("render", false) {
    Ok(_) => return Err("render should relay")
    Err(msg) =>
      if msg.find("relay:render") is None {
        return Err("render relay msg \{msg}")
      }
  }

  // --- Fixed CoreTrees + Memory publish (live Ui Keep-Rust) ---
  let row0 : TreeRowMem = {
    id: 1L,
    parent_id: 0L,
    depth: 0,
    kind: "view",
    name: Some("root"),
    box_x: 0.0,
    box_y: 0.0,
    box_w: 10.0,
    box_h: 4.0,
  }
  let row1 : TreeRowMem = {
    id: 2L,
    parent_id: 1L,
    depth: 1,
    kind: "view",
    name: None,
    box_x: 2.0,
    box_y: 3.0,
    box_w: 8.0,
    box_h: 2.0,
  }
  let fixed = trees_fixed_source(5L, [row0, row1])
  let with_src = trees_kinds_for(true)
  match trees_find_kind(with_src, "layout") {
    None => return Err("layout kind with source")
    Some(k) =>
      if !k.available {
        return Err("layout should be available with source")
      }
  }
  let layout_snap = match fixed.snapshot("1", "layout") {
    Err(e) => return Err("fixed layout: \{e}")
    Ok(None) => return Err("fixed layout none")
    Ok(Some(s)) => s
  }
  if layout_snap.frame != 5L || layout_snap.rows.length() != 2 {
    return Err("fixed layout shape")
  }
  if layout_snap.rows[0].kind != "layout" {
    return Err("fixed stamps kind")
  }
  let chunks = trees_chunk_rows(
    "layout",
    1L,
    layout_snap.frame,
    layout_snap.rows,
    1,
  )
  if chunks.length() != 2 {
    return Err("chunk_rows len \{chunks.length()} want 2")
  }
  if chunks[0].find("\"total\":2") is None ||
    chunks[0].find("\"offset\":0") is None {
    return Err("chunk0 \{chunks[0]}")
  }
  if chunks[1].find("\"offset\":1") is None {
    return Err("chunk1 \{chunks[1]}")
  }
  // Re-publish draw with a different frame.
  fixed.publish("1", layout_snap, { frame: 9L, rows: [row0], })
  match fixed.snapshot("1", "draw") {
    Err(e) => return Err("draw snap: \{e}")
    Ok(None) => return Err("draw none")
    Ok(Some(d)) =>
      if d.frame != 9L || d.rows.length() != 1 {
        return Err("draw publish")
      }
  }

  // --- render guest relay beyond stub ---
  let guest = TreesRenderGuest::new()
  match trees_relay_render(guest, "1") {
    Ok(_) => return Err("relay without guest should fail")
    Err(msg) =>
      if msg.find("relay:render") is None {
        return Err("relay miss msg \{msg}")
      }
  }
  let render_snap = "{\"kind\":\"render\",\"revision\":1,\"frame\":0,\"offset\":0,\"total\":1,\"nodes\":[{\"id\":1}]}"
  guest.serve_render("1", render_snap)
  match trees_relay_render(guest, "1") {
    Err(e) => return Err("relay render: \{e}")
    Ok(got) => if got != render_snap { return Err("relay render mismatch") }
  }

  let layout = if trees_layout_ok() { "true" } else { "false" }
  Ok(
    "{\"devtoolsTreesKindsNoSourceOk\":true,\"devtoolsTreesLayoutUnsupportedOk\":true,\"devtoolsTreesLayoutOk\":" +
    layout +
    ",\"devtoolsTreesFixedSourceOk\":true,\"devtoolsTreesRenderRelayOk\":true}",
  )
}
