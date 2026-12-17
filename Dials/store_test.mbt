///|
fn sample_spec() -> @dials.DialPanelSpec {
  @dials.panel("scene:boids", "Boids", [
    @dials.toggle("paused", false),
    @dials.slider("speed", 1.0, min=0.0, max=4.0, step=0.05),
    @dials.folder("flock", [
      @dials.slider("separation", 0.05, min=0.0, max=0.4, step=0.001),
      @dials.folder("inner", [@dials.stepper("count", 3, min=1, max=9)]),
    ]),
    @dials.select("ink", "amber", [("amber", "Amber"), ("mono", "Mono")]),
    @dials.color("tint", "#FFCC00"),
    @dials.spring("motion"),
    @dials.point2d("center", 0.5, 0.25),
    @dials.action("respawn"),
  ])
}

///|
test "builders qualify folder paths and infer labels" {
  let spec = sample_spec()
  let flat = @dials.flatten_controls(spec.controls).map(fn(c) { c.path })
  assert_eq(flat, [
    "paused", "speed", "flock", "flock.separation", "flock.inner", "flock.inner.count",
    "ink", "tint", "motion", "motion.mode", "motion.duration", "motion.bounce", "motion.mass",
    "motion.tension", "motion.friction", "center", "center.x", "center.y", "respawn",
  ])
  guard @dials.find_control(spec.controls, "flock.inner.count") is Some(count) else {
    fail("missing count")
  }
  assert_eq(count.label, "Count")
  assert_eq(count.widget, "stepper")
  assert_eq(count.key(), "count")
  guard @dials.find_control(spec.controls, "tint") is Some(tint) else {
    fail("missing tint")
  }
  assert_eq(tint.default_value, Some(StrVal("#ffcc00")))
  guard @dials.find_control(spec.controls, "motion") is Some(motion) else {
    fail("missing motion")
  }
  assert_eq(motion.widget, "spring")
  assert_eq(motion.holds_value(), false)
}

///|
test "store normalizes writes and reports errors" {
  let store = @dials.DialStore::new()
  let h = store.register(sample_spec())
  assert_eq(h.num("speed"), 1.0)
  // clamp + snap to the 0.05 grid without float noise
  assert_true(h.set_num("speed", 1.234))
  assert_eq(h.num("speed"), 1.25)
  assert_true(h.set_num("speed", 9.0))
  assert_eq(h.num("speed"), 4.0)
  assert_false(h.set_num("speed", 4.0))
  assert_true(
    store.try_set_value("scene:boids", "ink", StrVal("nope")) is Err(_),
  )
  assert_true(
    store.try_set_value("scene:boids", "tint", StrVal("red")) is Err(_),
  )
  assert_true(store.try_set_value("scene:boids", "paused", Num(1.0)) is Err(_))
  assert_true(store.try_set_value("scene:boids", "flock", Num(1.0)) is Err(_))
  assert_true(store.try_set_value("nope", "speed", Num(1.0)) is Err(_))
  assert_true(h.set_str("tint", "#00FF0080"))
  let (r, g, b, a) = h.rgba("tint")
  assert_eq((r, g, b), (0.0, 1.0, 0.0))
  assert_true(a > 0.5 && a < 0.51)
  assert_eq(h.point2d("center"), (0.5, 0.25))
  assert_eq(h.spring("motion"), (1.0, 170.0, 26.0))
  assert_eq(store.modified_paths("scene:boids"), ["speed", "tint"])
}

///|
test "drag sessions coalesce into one undo step" {
  let store = @dials.DialStore::new()
  let _ = store.register(sample_spec())
  let id = "scene:boids"
  let events : Array[@dials.DialEventKind] = []
  let dispose = store.subscribe(fn(ev) { events.push(ev.kind) }, panel_id=id)
  ignore(store.set_value(id, "speed", Num(1.5), phase=Begin))
  ignore(store.set_value(id, "speed", Num(2.0), phase=Update))
  ignore(store.set_value(id, "speed", Num(2.5), phase=Update))
  ignore(store.set_value(id, "speed", Num(3.0), phase=Commit))
  assert_eq(store.get_value(id, "speed"), Some(Num(3.0)))
  assert_true(store.can_undo(id))
  assert_true(store.undo(id))
  assert_eq(store.get_value(id, "speed"), Some(Num(1.0)))
  assert_false(store.can_undo(id))
  assert_true(store.redo(id))
  assert_eq(store.get_value(id, "speed"), Some(Num(3.0)))
  // a drag that ends where it started leaves no undo entry
  ignore(store.undo(id))
  ignore(store.set_value(id, "speed", Num(2.0), phase=Begin))
  ignore(store.set_value(id, "speed", Num(1.0), phase=Commit))
  assert_false(store.can_undo(id))
  dispose()
  let before = events.length()
  ignore(store.set_value(id, "speed", Num(2.0)))
  assert_eq(events.length(), before)
}

///|
test "reset, presets, actions, and re-registration reconcile" {
  let store = @dials.DialStore::new()
  let h = store.register(sample_spec())
  let id = h.panel_id
  ignore(h.set_num("speed", 2.0))
  ignore(h.set_num("flock.separation", 0.1))
  assert_true(store.save_preset(id, "fast"))
  assert_true(store.reset_panel(id, prefix="flock"))
  assert_eq(h.num("flock.separation"), 0.05)
  assert_eq(h.num("speed"), 2.0)
  assert_true(store.reset_panel(id))
  assert_eq(h.num("speed"), 1.0)
  assert_true(store.apply_preset(id, "fast"))
  assert_eq(h.num("speed"), 2.0)
  assert_eq(store.preset_names(id), ["fast"])
  let mut fired = 0
  let off = h.on_action("respawn", fn() { fired += 1 })
  assert_true(store.trigger_action(id, "respawn", source=Remote("studio")))
  assert_false(store.trigger_action(id, "speed"))
  assert_eq(fired, 1)
  off()
  // re-register with a narrower range: speed 2.0 is still valid, separation clamps
  let _ = store.register(
    @dials.panel(id, "Boids v2", [
      @dials.slider("speed", 1.0, min=0.0, max=3.0, step=0.5),
      @dials.folder("flock", [
        @dials.slider("separation", 0.05, min=0.0, max=0.08, step=0.01),
      ]),
    ]),
  )
  assert_eq(h.num("speed"), 2.0)
  assert_eq(h.num("flock.separation"), 0.08)
  assert_eq(store.get_value(id, "paused"), None)
  // ref-counted: two registrations need two unregistrations
  store.unregister(id)
  assert_true(store.has_panel(id))
  store.unregister(id)
  assert_false(store.has_panel(id))
}

///|
test "remote watchers are counted and released once" {
  let store = @dials.DialStore::new()
  assert_false(store.remote_attached())
  let release = store.add_remote_watcher()
  assert_true(store.remote_attached())
  release()
  release()
  assert_false(store.remote_attached())
}

///|
test "snapshot round-trips through JSON and rebuilds panel views" {
  let store = @dials.DialStore::new()
  let h = store.register(sample_spec())
  ignore(h.set_num("flock.inner.count", 7.0))
  ignore(store.save_preset(h.panel_id, "p1"))
  let snap = store.snapshot()
  let json = snap.to_json().stringify()
  let decoded = @dials.DialSnapshot::from_json(@json.parse(json)) catch {
    e => fail("parse failed: \{e}")
  }
  guard decoded is Ok(back) else { fail("decode failed") }
  assert_eq(back, snap)
  let panels = back.to_panels()
  assert_eq(panels.length(), 1)
  let mine = store.panels()[0]
  assert_eq(panels[0].controls, mine.controls)
  assert_eq(panels[0].value("flock.inner.count"), Some(Num(7.0)))
  assert_true(panels[0].is_modified("flock.inner.count"))
  assert_eq(panels[0].presets, ["p1"])
  assert_eq(panels[0].modified_count(), 1)
}

///|
test "commands round-trip and apply with remote source" {
  let store = @dials.DialStore::new()
  let h = store.register(sample_spec())
  let sources : Array[@dials.DialSource] = []
  let _ = store.subscribe(fn(ev) { sources.push(ev.source) })
  let cmds : Array[@dials.DialCommand] = [
    SetValue(panel_id="scene:boids", path="speed", value=Num(2.0), phase=Commit),
    TriggerAction(panel_id="scene:boids", path="respawn"),
    ResetValue(panel_id="scene:boids", path="speed"),
    ResetPanel(panel_id="scene:boids"),
    Undo(panel_id="scene:boids"),
    Redo(panel_id="scene:boids"),
    SavePreset(panel_id="scene:boids", name="a"),
    ApplyPreset(panel_id="scene:boids", name="a"),
    DeletePreset(panel_id="scene:boids", name="a"),
  ]
  for cmd in cmds {
    let text = cmd.to_json().stringify()
    let back = @dials.DialCommand::from_json(@json.parse(text)) catch {
      _ => fail("bad json")
    }
    assert_eq(back, Ok(cmd))
  }
  let r = store.apply_command(cmds[0], source=Remote("studio"))
  assert_eq(r, Ok(true))
  assert_eq(h.num("speed"), 2.0)
  assert_eq(sources.last(), Some(Remote("studio")))
  assert_true(store.apply_command(ResetPanel(panel_id="missing")) is Err(_))
  // legacy plain-string options are accepted when decoding
  assert_eq(
    @dials.DialCommand::from_json(
      @json.parse("{\"op\":\"undo\",\"panelId\":\"x\"}"),
    ),
    Ok(Undo(panel_id="x")),
  )
}

///|
test "export and import values" {
  let store = @dials.DialStore::new()
  let h = store.register(sample_spec())
  ignore(h.set_num("speed", 2.0))
  ignore(h.set_bool("paused", true))
  let modified = store.export_json(h.panel_id, only_modified=true).stringify()
  assert_eq(modified, "{\"paused\":true,\"speed\":2}")
  ignore(store.reset_panel(h.panel_id))
  let n = store.import_json(
    h.panel_id,
    @json.parse(modified) catch {
      _ => Json::null()
    },
  )
  assert_eq(n, 2)
  assert_eq(h.num("speed"), 2.0)
  ignore(store.undo(h.panel_id))
  assert_eq(h.num("speed"), 1.0)
  assert_eq(h.bool("paused"), false)
  let code = store.export_mbt(h.panel_id)
  assert_true(code.contains("@dials.panel(\"scene:boids\", \"Boids\", ["))
  assert_true(
    code.contains("@dials.slider(\"speed\", 1.0, min=0.0, max=4.0, step=0.05),"),
  )
  assert_true(code.contains("], widget=\"spring\"),"))
}

///|
test "number and color formatting helpers" {
  assert_eq(@dials.step_decimals(0.05), 2)
  assert_eq(@dials.step_decimals(1.0), 0)
  assert_eq(@dials.step_decimals(0.0001), 4)
  assert_eq(@dials.format_dial_number(1.0, 0.05), "1.00")
  assert_eq(@dials.format_dial_number(-0.125, 0.01), "-0.13")
  assert_eq(@dials.format_dial_number(170.0, 1.0), "170")
  assert_eq(@dials.format_hex_color(1.0, 0.8, 0.0), "#ffcc00")
  assert_eq(@dials.format_hex_color(0.0, 0.0, 0.0, a=0.5), "#00000080")
  assert_eq(@dials.parse_hex_color("#fff"), Some((1.0, 1.0, 1.0, 1.0)))
  assert_eq(@dials.parse_hex_color("red"), None)
}

///|
test "filtering matches option labels and keeps folder structure" {
  let spec = sample_spec()
  let hits = @dials.filter_controls(spec.controls, "mono")
  assert_eq(hits.map(fn(c) { c.path }), ["ink"])
  let nested = @dials.filter_controls(spec.controls, "count")
  assert_eq(nested.length(), 1)
  assert_eq(nested[0].path, "flock")
  assert_eq(nested[0].children()[0].children()[0].path, "flock.inner.count")
}
