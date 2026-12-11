///|
test "WS accept requires explicit digest and propagates failure/length" {
  assert_eq(
    ws_accept_key("key", fn(_) { Err("provider unavailable") }),
    Err("provider unavailable"),
  )
  assert_eq(
    ws_accept_key("key", fn(_) { Ok(b"short") }),
    Err("ws accept sha1 len 5"),
  )
}
