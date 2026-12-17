///|
/// Coverage for the extended control vocabulary: colors, gradients, paths,
/// transitions, monitors, playback, and their wire round-trip.

///|
test "css colors parse and convert between notations" {
  let near = fn(a : Double, b : Double) { (a - b).abs() < 0.01 }
  guard @dials.parse_css_color("rgb(255 128 0 / 50%)") is Some((r, g, b, a)) else {
    fail("rgb")
  }
  assert_true(near(r, 1.0) && near(g, 0.502) && near(b, 0.0) && near(a, 0.5))
  guard @dials.parse_css_color("hsl(210, 50%, 40%)") is Some((hr, hg, hb, _)) else {
    fail("hsl")
  }
  assert_true(near(hr, 0.2) && near(hg, 0.4) && near(hb, 0.6))
  // oklch round-trip through sRGB
  let ok = @dials.convert_css_color("#3366cc", @dials.DialColorFormat::Oklch).unwrap()
  assert_true(ok.has_prefix("oklch("))
  assert_eq(@dials.convert_css_color(ok, Hex), Some("#3366cc"))
  let p3 = @dials.convert_css_color("#ff0000", P3).unwrap()
  assert_true(p3.has_prefix("color(display-p3 "))
  assert_eq(@dials.convert_css_color(p3, Hex), Some("#ff0000"))
  assert_eq(@dials.parse_css_color("nope"), None)
  assert_eq(@dials.detect_color_format("oklch(0.5 0.1 20)"), Oklch)
}

///|
test "gradients parse, sample and re-emit" {
  guard @dials.parse_css_gradient(
      "linear-gradient(to right, #000000, rgb(255 255 255) 50%, #ff0000)",
    )
    is Some(g) else {
    fail("linear")
  }
  assert_eq(g.kind, Linear)
  assert_eq(g.angle, 90.0)
  assert_eq(g.stops.map(fn(s) { s.position }), [0.0, 0.5, 1.0])
  let (r, _, _, _) = g.sample(0.25)
  assert_true((r - 0.5).abs() < 0.01)
  assert_eq(
    g.to_css(),
    "linear-gradient(90deg, #000000 0%, rgb(255 255 255) 50%, #ff0000 100%)",
  )
  guard @dials.parse_css_gradient(
      "conic-gradient(from 45deg at 25% 75%, #283568, #ffce82)",
    )
    is Some(c) else {
    fail("conic")
  }
  assert_eq((c.kind, c.angle, c.cx, c.cy), (Conic, 45.0, 0.25, 0.75))
  guard @dials.parse_css_gradient(
      "radial-gradient(circle at top left, red, blue)",
    )
    is None else {
    fail("named colors are not supported")
  }
  // fills accept gradients; plain colors reject them
  let store = @dials.DialStore::new()
  ignore(
    store.register(
      @dials.panel("p", "P", [
        @dials.fill("bg", "#000000"),
        @dials.color("ink", "#ffffff"),
      ]),
    ),
  )
  let grad = "linear-gradient(120deg, #283568 0%, #ffce82 100%)"
  assert_true(store.set_value("p", "bg", StrVal(grad)))
  assert_false(store.set_value("p", "ink", StrVal(grad)))
  assert_true(store.set_value("p", "ink", StrVal("oklch(0.7 0.1 145)")))
}

///|
test "svg paths parse, sample and serialize" {
  guard @dials.parse_svg_path("M 0 0 L 100 0 C 100 50 50 100 0 100 Z")
    is Some(p) else {
    fail("path")
  }
  assert_eq(p.nodes.length(), 3)
  assert_true(p.closed)
  assert_eq(p.point_at(0.0), (0.0, 0.0))
  let (x, y) = p.point_at(1.0 / 3.0)
  assert_true((x - 100.0).abs() < 1.0e-6 && y.abs() < 1.0e-6)
  let again = @dials.parse_svg_path(p.to_svg()).unwrap()
  assert_eq(again.nodes.length(), 3)
  assert_eq(@dials.parse_svg_path("M 1 2 x"), None)
}

///|
test "transitions resolve springs and easing curves" {
  let (k, c) = @dials.spring_from_duration(0.5, 0.25)
  let (d, b) = @dials.spring_duration_from_physics(1.0, k, c)
  assert_true((d - 0.5).abs() < 1.0e-6 && (b - 0.25).abs() < 1.0e-6)
  let settled = @dials.spring_position(1.0, k, c, 5.0)
  assert_true((settled - 1.0).abs() < 1.0e-3)
  assert_true(@dials.spring_position(1.0, 170.0, 5.0, 0.3) > 1.0) // overshoots
  assert_eq(
    (@dials.cubic_bezier_at(0.0, 0.0, 1.0, 1.0, 0.3) * 1000.0) |> Double::round,
    300.0,
  )
  let store = @dials.DialStore::new()
  let h = store.register(
    @dials.panel("m", "Motion", [
      @dials.spring("enter", duration=0.4, bounce=0.3),
      @dials.easing("exit", duration=0.6),
      @dials.transition("swap", mode="easing"),
    ]),
  )
  guard h.transition("enter") is Spring(duration~, bounce~, ..) else {
    fail("spring")
  }
  assert_true((duration - 0.4).abs() < 1.0e-9 && (bounce - 0.3).abs() < 1.0e-9)
  guard h.transition("exit") is Easing(duration~, ..) else { fail("easing") }
  assert_eq(duration, 0.6)
  assert_true(h.transition("swap") is Easing(..))
  assert_true(h.set_str("swap.mode", "physics"))
  assert_true(h.transition("swap") is Spring(..))
}

///|
test "monitors keep bounded samples outside values" {
  let store = @dials.DialStore::new()
  ignore(
    store.register(
      @dials.panel("perf", "Perf", [
        @dials.monitor("fps", min=0.0, max=120.0, unit=" fps", history=3),
      ]),
    ),
  )
  let events : Array[@dials.DialEventKind] = []
  let _ = store.subscribe(fn(ev) { events.push(ev.kind) })
  for v in [10.0, 20.0, 30.0, 40.0] {
    assert_true(store.push_sample("perf", "fps", v))
  }
  assert_eq(store.samples("perf", "fps"), [20.0, 30.0, 40.0])
  assert_eq(store.get_value("perf", "fps"), None)
  assert_false(store.set_value("perf", "fps", Num(1.0)))
  assert_eq(events.length(), 4)
  assert_true(events.iter().all(fn(k) { k == Sampled }))
  let panel = store.panel("perf").unwrap()
  assert_eq(panel.samples.get("fps"), Some([20.0, 30.0, 40.0]))
}

///|
test "progress playback advances with tick and time scale" {
  let store = @dials.DialStore::new()
  ignore(
    store.register(
      @dials.panel("t", "Time", [
        @dials.progress("travel", duration=2.0),
        @dials.progress("spin", duration=1.0, looping=true, value=0.9),
      ]),
    ),
  )
  assert_true(store.set_playing("t", "travel", true))
  assert_true(store.set_playing("t", "spin", true))
  assert_true(store.tick(0.5))
  assert_eq(store.get_value("t", "travel"), Some(Num(0.25)))
  let spin = store.get_value("t", "spin").unwrap().as_num().unwrap()
  assert_true((spin - 0.4).abs() < 1.0e-9)
  assert_true(store.set_time_scale(0.25))
  ignore(store.tick(2.0))
  assert_eq(store.get_value("t", "travel"), Some(Num(0.5)))
  ignore(store.set_time_scale(1.0))
  ignore(store.tick(5.0))
  assert_eq(store.get_value("t", "travel"), Some(Num(1.0)))
  assert_false(store.is_playing("t", "travel"))
  // playing from the end restarts
  assert_true(store.set_playing("t", "travel", true))
  assert_eq(store.get_value("t", "travel"), Some(Num(0.0)))
  // playback does not create undo entries
  assert_false(store.can_undo("t"))
}

///|
test "new controls survive the wire round-trip" {
  let store = @dials.DialStore::new()
  ignore(
    store.register(
      @dials.panel("all", "All", [
        @dials.angle("tilt", 35.0),
        @dials.seed("pattern"),
        @dials.progress("travel", duration=2.0, looping=true),
        @dials.range("fade", 20.0, 80.0),
        @dials.vector("scale", [1.0, 1.0, 1.0], linked=true),
        @dials.pad("pos", 0.2, -0.4),
        @dials.anchor("origin"),
        @dials.transition("enter"),
        @dials.monitor("fps", unit=" fps"),
        @dials.image("cover", options=[("/a.jpg", "A"), ("/b.jpg", "B")]),
        @dials.path("trail", "M 0 0 C 30 0 70 100 100 100"),
        @dials.fill("bg", "linear-gradient(90deg, #000000 0%, #ffffff 100%)"),
      ]),
    ),
  )
  ignore(store.push_sample("all", "fps", 59.5))
  ignore(store.set_playing("all", "travel", true))
  ignore(store.set_time_scale(0.25))
  let snap = store.snapshot()
  let back = @dials.DialSnapshot::from_json(snap.to_json()).unwrap()
  assert_eq(back, snap)
  let panels = back.to_panels()
  let mine = store.panels()
  assert_eq(panels[0].controls, mine[0].controls)
  assert_eq(panels[0].samples.get("fps"), Some([59.5]))
  assert_eq(panels[0].playing, ["travel"])
  assert_eq(back.time_scale, 0.25)
  guard @dials.find_control(panels[0].controls, "scale") is Some(v) else {
    fail("vector")
  }
  assert_eq(v.widget, "vec3")
  assert_true(v.attr_bool("linked"))
  // image accepts URLs outside the option list
  assert_true(
    store.set_value("all", "cover", StrVal("data:image/png;base64,AA")),
  )
  assert_false(store.set_value("all", "trail", StrVal("M 0 0 Q")))
  // remote commands
  let cmd = @dials.DialCommand::SetPlaying(
    panel_id="all",
    path="travel",
    playing=false,
  )
  let parsed = @dials.DialCommand::from_json(cmd.to_json()).unwrap()
  assert_eq(parsed, cmd)
  assert_eq(store.apply_command(parsed), Ok(true))
  let many = @dials.DialCommand::SetValues(
    panel_id="all",
    values=[("pos.x", Num(0.5)), ("pos.y", Num(0.25))],
    phase=Update,
  )
  assert_eq(@dials.DialCommand::from_json(many.to_json()), Ok(many))
  assert_eq(store.apply_command(many), Ok(true))
  let undo_depth_probe = store.apply_command(
    SetValues(
      panel_id="all",
      values=[("pos.x", Num(0.6)), ("pos.y", Num(0.3))],
      phase=Commit,
    ),
  )
  assert_eq(undo_depth_probe, Ok(true))
  assert_eq(store.get_value("all", "pos.y"), Some(Num(0.3)))
  assert_true(store.undo("all"))
  // one drag session = one undo step back to the pre-drag pad position
  assert_eq(store.get_value("all", "pos.x"), Some(Num(0.2)))
  assert_eq(store.get_value("all", "pos.y"), Some(Num(-0.4)))
  let ts = @dials.DialCommand::SetTimeScale(scale=0.05)
  assert_eq(@dials.DialCommand::from_json(ts.to_json()), Ok(ts))
  assert_eq(store.apply_command(ts), Ok(true))
  assert_eq(store.time_scale(), 0.05)
}
