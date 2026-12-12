///|
/// Incremental `TreeDiff` snapshot storage and O(N) diff computation for
/// `WatchTrees` / `GetTreeDiff` (`layout`, `draw`, `effect-ui`).

///|
pub(all) struct TreeSnapshotEntry {
  frame : Int64
  kind : String
  rows : Array[TreeRowMem]
  attrs : Map[Int64, Array[(String, String)]]
}

///|
fn approx_diff(a : Double, b : Double) -> Bool {
  (a - b).abs() > 0.01
}

///|
fn attrs_equal(
  a : Array[(String, String)],
  b : Array[(String, String)],
) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i in 0..<a.length() {
    if a[i].0 != b[i].0 || a[i].1 != b[i].1 {
      return false
    }
  }
  true
}

///|
fn tree_row_changed(
  prev : TreeRowMem,
  prev_attrs : Array[(String, String)],
  cur : TreeRowMem,
  cur_attrs : Array[(String, String)],
) -> Bool {
  prev.parent_id != cur.parent_id ||
  prev.depth != cur.depth ||
  prev.kind != cur.kind ||
  prev.name != cur.name ||
  approx_diff(prev.box_x, cur.box_x) ||
  approx_diff(prev.box_y, cur.box_y) ||
  approx_diff(prev.box_w, cur.box_w) ||
  approx_diff(prev.box_h, cur.box_h) ||
  !attrs_equal(prev_attrs, cur_attrs)
}

///|
fn tree_diff_row_json(
  row : TreeRowMem,
  attrs : Array[(String, String)],
) -> Json {
  let obj : Map[String, Json] = Map([])
  obj["id"] = Json::number(row.id.to_double())
  obj["parent_id"] = Json::number(row.parent_id.to_double())
  obj["depth"] = Json::number(row.depth.to_double())
  obj["kind"] = Json::string(row.kind)
  obj["name"] = Json::string(row.name.unwrap_or(""))
  obj["x"] = Json::number(row.box_x)
  obj["y"] = Json::number(row.box_y)
  obj["width"] = Json::number(row.box_w)
  obj["height"] = Json::number(row.box_h)
  let attr_arr : Array[Json] = []
  for pair in redact_sensitive_pairs(attrs) {
    let ap : Map[String, Json] = Map([])
    ap["name"] = Json::string(pair.0)
    ap["value"] = Json::string(pair.1)
    attr_arr.push(Json::object(ap))
  }
  obj["attrs"] = Json::array(attr_arr)
  Json::object(obj)
}

///|
/// Compute an incremental `TreeDiff` JSON payload from `base` (`since_frame`)
/// to `cur`. Falls back to `"full"` when `since_frame <= 0`, `base` is missing,
/// or more than half of the nodes changed.
pub fn compute_tree_diff_json(
  kind : String,
  since_frame : Int64,
  cur : TreeSnapshotEntry,
  base : TreeSnapshotEntry?,
) -> String {
  if since_frame > 0L && since_frame == cur.frame && cur.frame > 0L {
    let out : Map[String, Json] = Map([])
    out["mode"] = Json::string("unchanged")
    out["kind"] = Json::string(kind)
    out["base_frame"] = Json::number(cur.frame.to_double())
    out["frame"] = Json::number(cur.frame.to_double())
    out["total"] = Json::number(cur.rows.length().to_double())
    out["order_changed"] = Json::boolean(false)
    out["order"] = Json::array([])
    out["upserts"] = Json::array([])
    out["removes"] = Json::array([])
    return Json::object(out).stringify()
  }
  let encode_full = fn() -> String {
    let upserts : Array[Json] = []
    let order : Array[Json] = []
    for row in cur.rows {
      let attrs = cur.attrs.get(row.id).unwrap_or([])
      upserts.push(tree_diff_row_json(row, attrs))
      order.push(Json::number(row.id.to_double()))
    }
    let out : Map[String, Json] = Map([])
    out["mode"] = Json::string("full")
    out["kind"] = Json::string(kind)
    out["base_frame"] = Json::number(0.0)
    out["frame"] = Json::number(cur.frame.to_double())
    out["total"] = Json::number(cur.rows.length().to_double())
    out["order_changed"] = Json::boolean(true)
    out["order"] = Json::array(order)
    out["upserts"] = Json::array(upserts)
    out["removes"] = Json::array([])
    Json::object(out).stringify()
  }
  if since_frame <= 0L {
    return encode_full()
  }
  let prev = match base {
    Some(b) => b
    None => return encode_full()
  }
  let prev_by_id : Map[Int64, (TreeRowMem, Array[(String, String)])] = Map([])
  for r in prev.rows {
    prev_by_id[r.id] = (r, prev.attrs.get(r.id).unwrap_or([]))
  }
  let cur_ids : Map[Int64, Bool] = Map([])
  let upserts : Array[Json] = []
  let mut order_changed = prev.rows.length() != cur.rows.length()
  let mut i = 0
  while i < cur.rows.length() {
    let row = cur.rows[i]
    cur_ids[row.id] = true
    if !order_changed && prev.rows[i].id != row.id {
      order_changed = true
    }
    let cur_attrs = cur.attrs.get(row.id).unwrap_or([])
    match prev_by_id.get(row.id) {
      Some((pr, pattrs)) =>
        if tree_row_changed(pr, pattrs, row, cur_attrs) {
          upserts.push(tree_diff_row_json(row, cur_attrs))
        }
      None => upserts.push(tree_diff_row_json(row, cur_attrs))
    }
    i = i + 1
  }
  let removes : Array[Json] = []
  for r in prev.rows {
    if !cur_ids.get(r.id).unwrap_or(false) {
      removes.push(Json::number(r.id.to_double()))
    }
  }
  if cur.rows.length() > 0 &&
    upserts.length() + removes.length() > cur.rows.length() / 2 + 1 {
    return encode_full()
  }
  let order : Array[Json] = if order_changed {
    cur.rows.map(fn(r) { Json::number(r.id.to_double()) })
  } else {
    []
  }
  let out : Map[String, Json] = Map([])
  out["mode"] = Json::string("delta")
  out["kind"] = Json::string(kind)
  out["base_frame"] = Json::number(prev.frame.to_double())
  out["frame"] = Json::number(cur.frame.to_double())
  out["total"] = Json::number(cur.rows.length().to_double())
  out["order_changed"] = Json::boolean(order_changed)
  out["order"] = Json::array(order)
  out["upserts"] = Json::array(upserts)
  out["removes"] = Json::array(removes)
  Json::object(out).stringify()
}
