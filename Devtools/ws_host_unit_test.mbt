///|
/// Portable `native+js` tests for `requested_devtools_port` and `FnServeFrameSource`.

///|
test "requested_devtools_port resolves CLI flags and env vars with CLI precedence" {
  let empty_env = fn(_k : String) -> String? { None }
  assert_eq(@devtools.requested_devtools_port([], empty_env), None)
  assert_eq(
    @devtools.requested_devtools_port(["--devtools"][:], empty_env),
    Some(9466),
  )
  assert_eq(
    @devtools.requested_devtools_port(["--devtools=9500"][:], empty_env),
    Some(9500),
  )
  assert_eq(
    @devtools.requested_devtools_port(["--devtools-ws=9600"][:], empty_env),
    Some(9600),
  )
  assert_eq(
    @devtools.requested_devtools_port(["--devtools-ws", "9700"][:], empty_env),
    Some(9700),
  )
  assert_eq(
    @devtools.requested_devtools_port(["--devtools=0"][:], fn(k) {
      if k == "HOLT_DEVTOOLS" {
        Some("9800")
      } else {
        None
      }
    }),
    None,
  )
  assert_eq(
    @devtools.requested_devtools_port([], fn(k) {
      if k == "HOLT_DEVTOOLS" {
        Some("true")
      } else {
        None
      }
    }),
    Some(9466),
  )
  assert_eq(
    @devtools.requested_devtools_port([], fn(k) {
      if k == "DEVTOOLS_PORT" {
        Some("9911")
      } else {
        None
      }
    }),
    Some(9911),
  )
}

///|
test "FnServeFrameSource caches per frame sequence and invalidates on present" {
  let rgba_calls = Ref(0)
  let png_calls = Ref(0)
  let src = @devtools.FnServeFrameSource::new(
    capture_rgba=fn() {
      rgba_calls.val += 1
      let v = rgba_calls.val.to_byte()
      Ok((2, 1, 2.0, Bytes::make(8, v)))
    },
    capture_png=fn() {
      png_calls.val += 1
      let v = png_calls.val.to_byte()
      Ok((2, 1, 2.0, Bytes::from_array([b'\x89', b'P', b'N', b'G', v])))
    },
  )
  let r1 = @devtools.ServeFrameSource::capture(src, None, "rgba").unwrap()
  let r2 = @devtools.ServeFrameSource::capture(src, None, "rgba").unwrap()
  assert_eq(rgba_calls.val, 1)
  assert_eq(r1.bytes, r2.bytes)

  let p1 = @devtools.ServeFrameSource::capture(src, None, "png").unwrap()
  let p2 = @devtools.ServeFrameSource::capture(src, None, "png").unwrap()
  assert_eq(png_calls.val, 1)
  assert_eq(p1.bytes, p2.bytes)
  // PNG capture in the same frame seq must not invalidate rgba or vice versa;
  // check present() advances seq and triggers fresh captures.
  let next_seq = @devtools.ServeFrameSource::present(src)
  assert_eq(next_seq, 1UL)
  let r3 = @devtools.ServeFrameSource::capture(src, None, "rgba").unwrap()
  let p3 = @devtools.ServeFrameSource::capture(src, None, "png").unwrap()
  assert_eq(rgba_calls.val, 2)
  assert_eq(png_calls.val, 2)
  assert_true(r3.bytes[0] != r1.bytes[0])
  assert_true(p3.bytes[4] != p1.bytes[4])
}
