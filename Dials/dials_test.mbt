///|
test "dials_presets and dials_schema helpers match TS edge semantics" {
  assert_eq(@dials.format_label("bgColorTint"), "Bg Color Tint")
  assert_eq(@dials.format_label("opacity"), "Opacity")
  assert_eq(@dials.infer_range(0.5), (0.0, 1.0, 0.01))
  assert_eq(@dials.infer_range(5.0), (0.0, 15.0, 0.1))
  assert_eq(@dials.infer_range(-4.0), (-12.0, 12.0, 1.0))
  assert_true(@dials.is_hex_color("#fff"))
  assert_true(@dials.is_hex_color("#1a2B3c4d"))
  assert_false(@dials.is_hex_color("#1234"))
  assert_eq(@dials.parent_path("a.b.c"), Some("a.b"))
  assert_eq(@dials.parent_path("fps"), None)
  assert_eq(@dials.wire_kind("gradientStops"), "text")
  assert_eq(@dials.wire_kind("spring"), "folder")
  let ribbon = @dials.shape3d_presets()[0].json
  assert_eq(
    @dials.shape3d_default_json(Some("{\"type\":\"sphere\"}"), None),
    @dials.shape3d_presets()[1].json,
  )
  assert_eq(@dials.shape3d_default_json(None, None), ribbon)
  let stops = @dials.encode_gradient_stops(
    Some([{ color: "#fff", position: 0.25, }]),
  )
  match @dials.decode_gradient_stops(stops) {
    Ok(Some(list)) => {
      assert_eq(list.length(), 1)
      assert_eq(list[0].color, "#fff")
      assert_eq(list[0].position, 0.25)
    }
    _ => fail("expected decoded color stops")
  }
}
