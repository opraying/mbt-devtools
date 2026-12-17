///|
/// High-rate dial changes (monitor samples, drags) are coalesced; commits push
/// immediately.

///|
test "dials pushes coalesce samples but not commits" {
  let store = @dials.DialStore::new()
  ignore(
    store.register(
      @dials.panel("perf", "Perf", [
        @dials.monitor("fps"),
        @dials.slider("gain", 0.5, min=0.0, max=1.0),
      ]),
    ),
  )
  let d = @devtools.DevtoolsDials::new(store)
  assert_true(d.take_changed_at(990.0) is None)
  ignore(store.push_sample("perf", "fps", 59.0))
  assert_true(d.take_changed_at(1000.0) is Some(_))
  ignore(store.push_sample("perf", "fps", 60.0))
  assert_true(d.take_changed_at(1010.0) is None)
  ignore(store.push_sample("perf", "fps", 61.0))
  assert_true(d.take_changed_at(1060.0) is Some(_))
  ignore(store.push_sample("perf", "fps", 62.0))
  ignore(store.set_value("perf", "gain", Num(0.7)))
  assert_true(d.take_changed_at(1061.0) is Some(_))
  assert_true(d.take_changed_at(1062.0) is None)
}
