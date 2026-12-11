///|
fn sample_tape_json() -> String {
  "{\"app\":\"demo\",\"frames\":2,\"startFrame\":0}"
}

///|
test "validateTape accepts a synthetic tape" {
  match @tape.validate_tape_text(sample_tape_json()) {
    Err(e) => fail(e)
    Ok(tape) => {
      assert_eq(tape.frames, 2)
      assert_eq(tape.app, Some("demo"))
    }
  }
}

///|
test "validateTape fails closed on structure" {
  match @tape.validate_tape_text("null") {
    Ok(_) => fail("expected object error")
    Err(e) => assert_true(e.contains("must be an object"))
  }
  match @tape.validate_tape_text("{\"app\":\"demo\",\"frames\":2,\"v\":6}") {
    Ok(_) => fail("expected v error")
    Err(e) => assert_true(e.contains("tape v is gone"))
  }
  match
    @tape.validate_tape_text("{\"app\":\"demo\",\"frames\":2,\"tracks\":[]}") {
    Ok(_) => fail("expected unknown field")
    Err(e) => assert_true(e.contains("unknown field \"tracks\""))
  }
  match @tape.validate_tape_text("{\"app\":\"demo\",\"frames\":-1}") {
    Ok(_) => fail("expected frames error")
    Err(e) => assert_true(e.contains("frames must be a non-negative integer"))
  }
  match
    @tape.validate_tape_text(
      "{\"app\":\"demo\",\"frames\":2,\"analog\":[[0,2]]}",
    ) {
    Ok(_) => fail("expected unknown field analog")
    Err(e) => assert_true(e.contains("unknown field \"analog\""))
  }
}

///|
test "validateTape fails closed on touch" {
  let base = "{\"app\":\"demo\",\"frames\":2"
  match @tape.validate_tape_text(base + ",\"touch\":[[0,[1]]]}") {
    Ok(_) => fail("expected contact shape")
    Err(e) => assert_true(e.contains("must be [id 0..255, x, y]"))
  }
  match @tape.validate_tape_text(base + ",\"touch\":[[0,[[0,1.001,2]]]]}") {
    Ok(_) => fail("expected grid")
    Err(e) => assert_true(e.contains("1/128 grid"))
  }
  match @tape.validate_tape_text(base + ",\"touch\":[[0,[[0,16384,2]]]]}") {
    Ok(_) => fail("expected grid max")
    Err(e) => assert_true(e.contains("1/128 grid"))
  }
  match @tape.validate_tape_text(base + ",\"touch\":[[0,[[0,1,2,0]]]]}") {
    Ok(_) => fail("expected cancel shape")
    Err(e) => assert_true(e.contains("[id, x, y, 1]"))
  }
  match @tape.validate_tape_text(base + ",\"touch\":[[0,[]]]}") {
    Ok(_) => fail("expected empty contacts")
    Err(e) => assert_true(e.contains("1..16 contacts"))
  }
  match @tape.validate_tape_text(base + ",\"touch\":[[2,[[0,1,1]]]]}") {
    Ok(_) => fail("expected outside")
    Err(e) => assert_true(e.contains("outside 0..1"))
  }
  match
    @tape.validate_tape_text(base + ",\"touch\":[[0,[[1,0,0]]],[0,[[2,0,0]]]]}") {
    Ok(_) => fail("expected duplicate")
    Err(e) => assert_true(e.contains("duplicated or out of order"))
  }
}

///|
test "validateTape fails closed on catchUp widgets host env" {
  let base = "{\"app\":\"demo\",\"frames\":2"
  match @tape.validate_tape_text(base + ",\"catchUp\":[[0,0]]}") {
    Ok(_) => fail("expected catchUp")
    Err(e) => assert_true(e.contains("steps must be an integer"))
  }
  match @tape.validate_tape_text(base + ",\"widgets\":[[0,[[1,2]]]]}") {
    Ok(_) => fail("expected widgets")
    Err(e) => assert_true(e.contains("[id, kind, value"))
  }
  match
    @tape.validate_tape_text(
      base + ",\"host\":[[0,[{\"t\":\"tilt\",\"x\":1}]]]}",
    ) {
    Ok(_) => fail("expected tilt")
    Err(e) => assert_true(e.contains("unknown host fact kind \"tilt\""))
  }
  match
    @tape.validate_tape_text(
      base + ",\"host\":[[0,[{\"t\":\"cmd\",\"id\":\"x\",\"extra\":1}]]]}",
    ) {
    Ok(_) => fail("expected extra")
    Err(e) => assert_true(e.contains("unknown field \"extra\""))
  }
  match @tape.validate_tape_text(base + ",\"host\":[[0,[]]]}") {
    Ok(_) => fail("expected empty host")
    Err(e) => assert_true(e.contains("non-empty fact list"))
  }
  match
    @tape.validate_tape_text(
      base +
      ",\"host\":[[0,[{\"t\":\"key\",\"type\":\"keydown\",\"key\":\"a\",\"code\":\"KeyA\",\"mods\":16}]]]}",
    ) {
    Ok(_) => fail("expected mods")
    Err(e) => assert_true(e.contains("mods must be an integer 0..15"))
  }
  match
    @tape.validate_tape_text(
      base + ",\"host\":[[0,[{\"t\":\"viewport\",\"w\":0,\"h\":10}]]]}",
    ) {
    Ok(_) => fail("expected viewport")
    Err(e) => assert_true(e.contains("viewport.w must be"))
  }
  match
    @tape.validate_tape_text(
      base +
      ",\"host\":[[0,[{\"t\":\"pointer\",\"x\":1.005,\"y\":0,\"down\":0}]]]}",
    ) {
    Ok(_) => fail("expected decimals")
    Err(e) => assert_true(e.contains("2 decimals"))
  }
  match
    @tape.validate_tape_text(
      base +
      ",\"host\":[[0,[{\"t\":\"wheel\",\"dx\":1,\"dy\":0},{\"t\":\"wheel\",\"dx\":1,\"dy\":0}]]]}",
    ) {
    Ok(_) => fail("expected wheel cap")
    Err(e) => assert_true(e.contains("more than 1 wheel"))
  }
  match
    @tape.validate_tape_text(
      base + ",\"env\":{\"viewport\":{\"w\":1,\"h\":1,\"density\":0}}}",
    ) {
    Ok(_) => fail("expected density")
    Err(e) => assert_true(e.contains("density must be a positive number"))
  }
  match
    @tape.validate_tape_text(
      base +
      ",\"env\":{\"viewport\":{\"w\":1,\"h\":1,\"density\":1},\"gps\":1}}",
    ) {
    Ok(_) => fail("expected gps")
    Err(e) => assert_true(e.contains("unknown field \"gps\""))
  }
}

///|
test "validateTape accepts host facts and env" {
  let text = "{\"app\":\"demo\",\"frames\":2,\"host\":[[1,[{\"t\":\"key\",\"type\":\"keydown\",\"key\":\"k\",\"code\":\"KeyK\",\"mods\":9},{\"t\":\"pointer\",\"x\":10.5,\"y\":4,\"down\":0}]]],\"env\":{\"viewport\":{\"w\":480,\"h\":272,\"density\":2}}}"
  match @tape.validate_tape_text(text) {
    Err(e) => fail(e)
    Ok(tape) => {
      assert_eq(tape.frames, 2)
      assert_true(tape.host is Some(_))
      assert_true(tape.env is Some(_))
    }
  }
  match
    @tape.validate_tape_text(
      "{\"frames\":1,\"origin\":{\"calls\":[[\"x\",1]],\"polls\":[]}}",
    ) {
    Ok(_) => fail("expected origin.calls error")
    Err(e) => assert_true(e.contains("origin.calls"))
  }
  match
    @tape.validate_tape_text(
      "{\"frames\":1,\"env\":{\"viewport\":{\"w\":1,\"h\":1},\"navigator\":{\"nope\":1}}}",
    ) {
    Ok(_) => fail("expected navigator error")
    Err(e) => assert_true(e.contains("navigator"))
  }
}
