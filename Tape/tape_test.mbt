///|
test "fnv1a known vectors" {
  // Empty → 811c9dc5
  assert_eq(fnv1a(Bytes::make(0, b'\x00')), "811c9dc5")
  assert_eq(fnv1a(b"a"), "e40c292c")
  assert_eq(fnv1a(b"hello"), "4f9f2cab")
}

///|
test "tapeContact / contactWord round-trip float word" {
  let word = pack_touch_float(0.0, 5.0, 0.0, false)
  let tuple = tape_contact(word)
  assert_eq(tuple.length(), 3)
  assert_eq(tuple[0], 0.0)
  assert_eq(tuple[1], 5.0)
  assert_eq(tuple[2], 0.0)
  assert_eq(contact_word(tuple), word)
  let cancel = pack_touch_float(1.0, 2.0, 3.0, true)
  let t2 = tape_contact(cancel)
  assert_eq(t2.length(), 4)
  assert_eq(t2[3], 1.0)
  assert_eq(contact_word(t2), cancel)
}

///|
test "expandTapeTouch sparse frames" {
  let tape : TapeTracks = {
    frames: 3,
    touch: Some([(1, [[0.0, 5.0, 0.0]])]),
    touch_surfaces: Some([(1, [1])]),
  }
  assert_eq(tape_tracks_frame_count(tape), 3)
  let touches = expand_tape_touch(tape)
  assert_eq(touches[0], None)
  match touches[1] {
    None => fail("expected contact at frame 1")
    Some(words) => {
      assert_eq(words.length(), 1)
      assert_eq(words[0], pack_touch_float(0.0, 5.0, 0.0, false))
    }
  }
  assert_eq(touches[2], None)
  let surfaces = expand_tape_touch_surfaces(tape)
  assert_eq(surfaces[1], Some([1]))
}

///|
test "constants match contracts" {
  assert_eq(MAX_CATCH_UP, 480)
  assert_eq(TAPE_CAP, 36000)
  assert_eq(TAPE_WIDGET_KIND_CHROME_TAB, 32)
  assert_eq(TAPE_WIDGET_KIND_ROUTE, 33)
}
