///|
test "tapeFromFrames inverts expandFrames" {
  let frames : Array[@tape.FrameInput] = [
    {
      touches: None,
      touch_surfaces: None,
      widgets: None,
      catch_up: 1,
      net: None,
      io: None,
      host: None,
    },
    {
      touches: Some([pack_touch_float(0.0, 5.0, 0.0, false)]),
      touch_surfaces: Some([1]),
      widgets: None,
      catch_up: 1,
      net: None,
      io: None,
      host: None,
    },
    {
      touches: None,
      touch_surfaces: None,
      widgets: Some([{ id: 3, k: 2, v: Some(1.0), t: None, }]),
      catch_up: 4,
      net: Some("x"),
      io: None,
      host: None,
    },
  ]
  let tape = @tape.tape_from_frames(frames, Some("demo"), None)
  // Direct struct checks
  assert_eq(tape.frames, 3)
  assert_eq(tape.app, Some("demo"))
  match tape.touch {
    Some(t) => assert_eq(t, [(1, [[0.0, 5.0, 0.0]])])
    None => fail("touch")
  }
  match tape.catch_up {
    Some(c) => assert_eq(c, [(2, 4)])
    None => fail("catchUp")
  }
  match tape.net {
    Some(n) => assert_eq(n, [(2, "x")])
    None => fail("net")
  }
  match @tape.expand_frames(tape) {
    Err(e) => fail(e)
    Ok(back) => {
      assert_eq(back.length(), 3)
      assert_eq(back[2].catch_up, 4)
      assert_eq(back[2].net, Some("x"))
      match back[1].touches {
        Some(w) => assert_eq(w.length(), 1)
        None => fail("touches back")
      }
    }
  }
}
