///|
/// B4: generator will emit these Hello layouts. Hand-built so the Memory
/// SchemaBinary codec can round-trip AppDevtools.Hello goldens before codegen.

///|
/// Platform string literals on `HelloResponse.platform` (sorted by Effect).
fn devtools_platform_lits() -> Array[@rpc.SchemaBinarySentinelLit] {
  [
    @rpc.SchemaBinarySentinelLit::Str("macos"),
    @rpc.SchemaBinarySentinelLit::Str("ios"),
    @rpc.SchemaBinarySentinelLit::Str("android"),
    @rpc.SchemaBinarySentinelLit::Str("linux"),
    @rpc.SchemaBinarySentinelLit::Str("windows"),
    @rpc.SchemaBinarySentinelLit::Str("web"),
    @rpc.SchemaBinarySentinelLit::Str("headless"),
  ]
}

///|
/// `HELLO_REQUEST` — fields already sorted by id.
fn devtools_hello_request_layout() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 691317607, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    {
      id: 1508557503,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Array(@rpc.SchemaBinaryLayout::Str),
    },
    { id: 2139599045, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3088387913, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
/// `HELLO_RESPONSE` — fields already sorted by id. `identity` is optional.
fn devtools_hello_response_layout() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 691317607, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    {
      id: 709505714,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Literal(
        @rpc.SchemaBinaryLayout::Str,
        devtools_platform_lits(),
      ),
    },
    { id: 1175939329, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 1508557503,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Array(@rpc.SchemaBinaryLayout::Str),
    },
    { id: 2037008455, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2139599045, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    // identity id=2839884955 optional — absent in the golden success value.
    {
      id: 2839884955,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Struct([]),
    },
  ])
}

///|
/// `@rpc.SchemaBinaryLayout::Exit(HELLO_RESPONSE, @rpc.SchemaBinaryLayout::Never, @rpc.SchemaBinaryLayout::Json)`.
fn devtools_hello_exit_layout() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    devtools_hello_response_layout(),
    @rpc.SchemaBinaryLayout::Never,
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
fn devtools_rec_str(
  pairs : Array[(UInt32, @rpc.SchemaBinaryValue)],
  id : UInt32,
) -> String? {
  match @rpc.schema_binary_rec_get(pairs, id) {
    Some(@rpc.SchemaBinaryValue::Str(s)) => Some(s)
    _ => None
  }
}

///|
/// Encode/decode golden `hello-payload` and `hello-exit-success`.
pub fn devtools_hello_layout_smoke() -> Result[String, String] {
  let hello_payload_hex = "4420b9b695cd1402f8abd8fa2c1003046c6f6773046576616c0474617065a88cf6e13f0430306666c8f4a1855c17686f6c742d646576746f6f6c732d6875622f302e312e30"
  let hello_exit_hex = "432000b9b695cd140290abc6921503696f738890ed85230d6465762e686f6c742e63616665f8abd8fa2c0100b884c9da3c09436166c3a920e29895a88cf6e13f03616263"
  let req = devtools_hello_request_layout()
  let req_value = @rpc.SchemaBinaryValue::Rec([
    (691317607, @rpc.SchemaBinaryValue::Int(1)),
    (
      1508557503,
      @rpc.SchemaBinaryValue::Arr([
        @rpc.SchemaBinaryValue::Str("logs"),
        @rpc.SchemaBinaryValue::Str("eval"),
        @rpc.SchemaBinaryValue::Str("tape"),
      ]),
    ),
    (2139599045, @rpc.SchemaBinaryValue::Str("00ff")),
    (3088387913, @rpc.SchemaBinaryValue::Str("holt-devtools-hub/0.1.0")),
  ])
  let req_frame = match @rpc.schema_binary_encode_layout(req, req_value) {
    Err(e) => return Err("hello payload encode: \{e}")
    Ok(b) => b
  }
  let req_hex = @rpc.transport_hex(req_frame)
  if req_hex != hello_payload_hex {
    return Err("hello payload hex mismatch got=\{req_hex}")
  }
  match @rpc.schema_binary_decode_layout(req, req_frame) {
    Err(e) => return Err("hello payload decode: \{e}")
    Ok(@rpc.SchemaBinaryValue::Rec(pairs)) => {
      match @rpc.schema_binary_rec_get(pairs, 691317607) {
        Some(@rpc.SchemaBinaryValue::Int(1)) => ()
        _ => return Err("hello payload protocolVersion")
      }
      match @rpc.schema_binary_rec_get(pairs, 1508557503) {
        Some(Arr(items)) =>
          if items.length() != 3 {
            return Err("hello payload capabilities len")
          } else {
            match items[0] {
              Str("logs") => ()
              _ => return Err("hello payload capabilities[0]")
            }
          }
        _ => return Err("hello payload capabilities")
      }
      match devtools_rec_str(pairs, 2139599045) {
        Some("00ff") => ()
        _ => return Err("hello payload fingerprint")
      }
      match devtools_rec_str(pairs, 3088387913) {
        Some("holt-devtools-hub/0.1.0") => ()
        _ => return Err("hello payload peer")
      }
    }
    Ok(_) => return Err("hello payload not a record")
  }
  let exit_layout = devtools_hello_exit_layout()
  let success = @rpc.SchemaBinaryValue::Rec([
    (691317607, @rpc.SchemaBinaryValue::Int(1)),
    (709505714, @rpc.SchemaBinaryValue::Str("ios")),
    (1175939329, @rpc.SchemaBinaryValue::Str("dev.holt.cafe")),
    (1508557503, @rpc.SchemaBinaryValue::Arr([])),
    (2037008455, @rpc.SchemaBinaryValue::Str("Café ☕")),
    (2139599045, @rpc.SchemaBinaryValue::Str("abc")),
  ])
  let exit_frame = match
    @rpc.schema_binary_encode_layout(
      exit_layout,
      @rpc.SchemaBinaryValue::ExitOk(success),
    ) {
    Err(e) => return Err("hello exit encode: \{e}")
    Ok(b) => b
  }
  let exit_hex = @rpc.transport_hex(exit_frame)
  if exit_hex != hello_exit_hex {
    return Err("hello exit hex mismatch got=\{exit_hex}")
  }
  match @rpc.schema_binary_decode_layout(exit_layout, exit_frame) {
    Err(e) => return Err("hello exit decode: \{e}")
    Ok(@rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Rec(pairs))) => {
      match @rpc.schema_binary_rec_get(pairs, 691317607) {
        Some(@rpc.SchemaBinaryValue::Int(1)) => ()
        _ => return Err("hello exit protocolVersion")
      }
      match devtools_rec_str(pairs, 709505714) {
        Some("ios") => ()
        _ => return Err("hello exit platform")
      }
      match devtools_rec_str(pairs, 1175939329) {
        Some("dev.holt.cafe") => ()
        _ => return Err("hello exit appId")
      }
      match @rpc.schema_binary_rec_get(pairs, 1508557503) {
        Some(Arr(items)) =>
          if items.length() != 0 {
            return Err("hello exit capabilities")
          }
        _ => return Err("hello exit capabilities missing")
      }
      match devtools_rec_str(pairs, 2037008455) {
        Some("Café ☕") => ()
        _ => return Err("hello exit appName")
      }
      match devtools_rec_str(pairs, 2139599045) {
        Some("abc") => ()
        _ => return Err("hello exit fingerprint")
      }
      if @rpc.schema_binary_rec_get(pairs, 2839884955) is Some(_) {
        return Err("hello exit identity should be absent")
      }
    }
    Ok(_) => return Err("hello exit not ExitOk")
  }
  // Tag bytes 0/1 must both encode. Failure body is a minimal cause stub.
  let fail_body : Array[Byte] = []
  match
    @rpc.schema_binary_encode_value_mode(
      fail_body,
      exit_layout,
      @rpc.SchemaBinaryValue::ExitErr([
        @rpc.SchemaBinaryCauseReason::Die(@rpc.SchemaBinaryValue::Json("null")),
      ]),
      false,
    ) {
    Err(e) => return Err("hello exit fail encode: \{e}")
    Ok(_) =>
      if fail_body.length() < 1 || fail_body[0] != b'\x01' {
        return Err("hello exit fail tag")
      }
  }
  match @rpc.schema_binary_encode_value_mode(fail_body, Never, Null, false) {
    Err(_) => ()
    Ok(_) => return Err("never encode should fail")
  }
  Ok("{\"devtoolsLayoutOk\":true}")
}

///|
test "devtools hello layouts match golden hex" {
  assert_eq(devtools_hello_layout_smoke(), Ok("{\"devtoolsLayoutOk\":true}"))
}
