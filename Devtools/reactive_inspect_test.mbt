///|
/// Integration tests for DevTools reactive stats & tree snapshot serializers.

///|
test "DevTools reactive_stats_json and reactive_tree_snapshot_json serialize cleanly" {
  let g = @reactive.Graph::new()
  let s = g.signal((1, 2))
  let lm = g.lazy_memo(() => s.select(p => p.0) * 10)
  assert_eq(lm.get(), 10)
  ignore(s.set((1, 99)))
  assert_eq(lm.get(), 10)

  let kind_info = @devtools.trees_reactive_kind()
  assert_eq(kind_info.kind, "reactive")
  assert_eq(kind_info.source, "native")
  assert_true(kind_info.available)

  let stats_str = @devtools.reactive_stats_json(g)
  assert_true(stats_str.contains("\"evaluations\":1"))
  assert_true(stats_str.contains("\"projectionPrunes\":1"))
  assert_true(stats_str.contains("\"activeNodes\":2"))

  let tree_str = @devtools.reactive_tree_snapshot_json(g, revision=3, frame=42)
  assert_true(tree_str.contains("\"kind\":\"reactive\""))
  assert_true(tree_str.contains("\"revision\":3"))
  assert_true(tree_str.contains("\"frame\":42"))
  assert_true(tree_str.contains("\"total\":2"))
  assert_true(tree_str.contains("\"lazy\":true"))
}
