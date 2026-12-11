///|
/// Unit tests for DevTools Effect UI tree kind metadata and chunked JSON snapshot serializer.

///|
test "DevTools trees_effect_ui_kind and effect_ui_tree_snapshot_json serialize cleanly" {
  let off = @devtools.trees_effect_ui_kind()
  assert_eq(off.kind, "effect-ui")
  assert_eq(off.source, "guest")
  assert_false(off.available)
  assert_eq(off.reason, Some("no Effect UI root mounted"))

  let on = @devtools.trees_effect_ui_kind(available=true)
  assert_true(on.available)
  assert_eq(on.reason, None)

  let nodes : Array[@devtools.EffectUiNodeSnapshot] = [
    {
      id: 1,
      parent_id: 0,
      depth: 0,
      path: "/",
      component: "Counter",
      model_json: "42",
      last_msg: "Increment",
      seq: 7,
      commands: 0,
      subscriptions: 1,
    },
    {
      id: 2,
      parent_id: 1,
      depth: 1,
      path: "/Row:0",
      component: "Row",
      model_json: "{\"open\":true}",
      last_msg: "Mounted",
      seq: 8,
      commands: 1,
      subscriptions: 0,
    },
  ]
  let snap = @devtools.effect_ui_tree_snapshot_json(
    nodes,
    revision=2,
    frame=15,
    offset=0,
    limit=1,
  )
  assert_true(snap.contains("\"kind\":\"effect-ui\""))
  assert_true(snap.contains("\"revision\":2"))
  assert_true(snap.contains("\"frame\":15"))
  assert_true(snap.contains("\"total\":2"))
  assert_true(snap.contains("\"component\""))
  assert_true(snap.contains("\"Counter\""))
  assert_true(snap.contains("\"lastMessage\""))
  assert_true(snap.contains("\"Increment\""))
  assert_false(snap.contains("\"Row\""))
}

///|
test "DevTools effect_ui_tree_row and effect_ui_node_attrs convert snapshots for WatchTrees" {
  let node : @devtools.EffectUiNodeSnapshot = {
    id: 3,
    parent_id: 1,
    depth: 2,
    path: "root/Row",
    component: "Row",
    model_json: "{\"api_key\":\"secret123\",\"open\":true}",
    last_msg: "Toggled",
    seq: 5,
    commands: 2,
    subscriptions: 1,
  }
  let row = @devtools.effect_ui_tree_row(node)
  assert_eq(row.id, 3L)
  assert_eq(row.parent_id, 1L)
  assert_eq(row.depth, 2)
  assert_eq(row.kind, "Row")
  assert_eq(row.name, Some("root/Row"))

  let attrs = @devtools.effect_ui_node_attrs(node)
  let by_key = Map([])
  for (k, v) in attrs {
    by_key[k] = v
  }
  assert_eq(by_key["component"], "Row")
  assert_eq(by_key["path"], "root/Row")
  assert_eq(by_key["lastMessage"], "Toggled")
  assert_eq(by_key["seq"], "5")
  assert_eq(by_key["commands"], "2")
  assert_eq(by_key["subscriptions"], "1")
  assert_false(by_key["model"].contains("secret123"))
  assert_true(by_key["model"].contains("[redacted]"))
}
