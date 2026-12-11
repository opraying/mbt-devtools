///|
test "recorder ring exports what it recorded" {
  let ring = @tape.create_tape_ring()
  @tape.record_tape_frame(ring, None, None, None)
  @tape.record_tape_frame(
    ring,
    Some([7.0]),
    Some([1]),
    Some([{ id: 0, k: 32, v: Some(2.0), t: None, }]),
  )
  let tape = @tape.export_tape_ring(ring, Some("demo"), None)
  assert_eq(tape.app, Some("demo"))
  assert_eq(tape.frames, 2)
  assert_eq(tape.start_frame, Some(0))
  match tape.touch {
    Some(t) => assert_eq(t, [(1, [[0.0, 7.0, 0.0]])])
    None => fail("expected touch")
  }
  match tape.touch_surfaces {
    Some(s) => assert_eq(s, [(1, [1])])
    None => fail("expected surfaces")
  }
  match tape.widgets {
    Some(w) => {
      assert_eq(w.length(), 1)
      let (frame, rows) = w[0]
      assert_eq(frame, 1)
      assert_eq(rows.length(), 1)
      assert_eq(rows[0].id, 0)
      assert_eq(rows[0].kind, 32)
      assert_eq(rows[0].value, @tape.Num(2.0))
    }
    None => fail("expected widgets")
  }
}

///|
test "catch-up net io land on the turn that read them" {
  let ring = @tape.create_tape_ring()
  @tape.record_tape_net(ring, "[]") // no turn yet
  @tape.record_tape_frame(ring, None, None, None)
  @tape.record_tape_catch_up(ring, 1.0)
  let nan = 0.0 / 0.0
  @tape.record_tape_catch_up(ring, nan)
  let t0 = @tape.export_tape_ring(ring, Some("demo"), None)
  assert_eq(t0.frames, 1)
  assert_eq(t0.catch_up, None)
  assert_eq(t0.net, None)
  @tape.record_tape_frame(ring, None, None, None)
  @tape.record_tape_catch_up(ring, 3.7)
  @tape.record_tape_net(ring, "[{\"t\":\"done\",\"h\":1,\"status\":200}]")
  @tape.record_tape_net(ring, "[{\"t\":\"error\",\"h\":2}]")
  @tape.record_tape_frame(ring, None, None, None)
  @tape.record_tape_catch_up(ring, 10000.0)
  @tape.record_tape_io(
    ring, "[{\"t\":\"open\",\"h\":1},{\"t\":\"message\",\"h\":1,\"data\":\"x\"}]",
  )
  let tape = @tape.export_tape_ring(ring, Some("demo"), None)
  match
    @tape.validate_tape(
      @json.parse("{\"app\":\"demo\",\"frames\":3}") catch {
        _ => fail("json")
      },
    ) {
    _ => ()
  }
  assert_eq(tape.frames, 3)
  match tape.catch_up {
    Some(c) => assert_eq(c, [(1, 3), (2, @tape.MAX_CATCH_UP)])
    None => fail("catchUp")
  }
  match tape.net {
    Some(n) => {
      assert_eq(n.length(), 1)
      let (frame, batch) = n[0]
      assert_eq(frame, 1)
      assert_true(
        batch.contains("\"t\":\"done\"") && batch.contains("\"t\":\"error\""),
      )
    }
    None => fail("net")
  }
  match tape.io {
    Some(io) => {
      assert_eq(io.length(), 1)
      let (frame, _) = io[0]
      assert_eq(frame, 2)
    }
    None => fail("io")
  }
}

///|
test "recordTapeHost stores facts on newest turn" {
  let ring = @tape.create_tape_ring()
  @tape.record_tape_frame(ring, None, None, None)
  let key = @json.parse(
    "{\"t\":\"key\",\"type\":\"keydown\",\"key\":\"a\",\"code\":\"KeyA\",\"mods\":1}",
  ) catch {
    _ => fail("json")
  }
  @tape.record_tape_host(ring, key)
  let tape = @tape.export_tape_ring(ring, Some("demo"), None)
  match tape.host {
    Some(h) => {
      assert_eq(h.length(), 1)
      let (frame, facts) = h[0]
      assert_eq(frame, 0)
      assert_eq(facts.length(), 1)
    }
    None => fail("expected host")
  }
}

///|
test "wrapped ring drops catch-up net io samples" {
  let ring = @tape.create_tape_ring()
  @tape.record_tape_frame(ring, None, None, None)
  @tape.record_tape_catch_up(ring, 2.0)
  @tape.record_tape_net(ring, "[]")
  @tape.record_tape_io(ring, "[]")
  for _ in 0..<@tape.TAPE_CAP {
    @tape.record_tape_frame(ring, None, None, None)
  }
  let wrapped = @tape.export_tape_ring(ring, Some("demo"), None)
  assert_eq(wrapped.frames, @tape.TAPE_CAP)
  assert_eq(wrapped.catch_up, None)
  assert_eq(wrapped.net, None)
  assert_eq(wrapped.io, None)
}

///|
test "mark injected stamps matching host facts and ignores fb" {
  let ring = @tape.create_tape_ring()
  @tape.record_tape_frame(ring, None, None, None)
  let key = @json.parse(
    "{\"t\":\"key\",\"type\":\"keydown\",\"key\":\"k\",\"code\":\"KeyK\",\"mods\":8,\"fb\":4,\"h\":true}",
  ) catch {
    _ => Json::null()
  }
  let wheel = @json.parse("{\"t\":\"wheel\",\"dx\":1,\"dy\":2,\"mods\":0}") catch {
    _ => Json::null()
  }
  @tape.record_tape_host(ring, key)
  @tape.record_tape_host(ring, wheel)
  let injected_key = @json.parse(
    "{\"t\":\"key\",\"type\":\"keydown\",\"key\":\"k\",\"code\":\"KeyK\",\"mods\":8}",
  ) catch {
    _ => Json::null()
  }
  let injected_wheel = @json.parse("{\"t\":\"wheel\",\"dx\":1,\"dy\":2}") catch {
    _ => Json::null()
  }
  @tape.mark_tape_host_injected(ring, [injected_key, injected_wheel])
  let tape = @tape.export_tape_ring(ring, Some("demo"), None)
  match tape.host {
    Some(rows) => {
      assert_eq(rows.length(), 1)
      let (_, facts) = rows[0]
      assert_eq(facts.length(), 2)
      assert_true(facts[0].stringify().contains("\"inj\":true"))
      assert_true(facts[0].stringify().contains("\"fb\":4"))
      assert_true(facts[1].stringify().contains("\"inj\":true"))
    }
    None => fail("expected host lane")
  }
}
