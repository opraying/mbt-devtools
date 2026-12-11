///|
/// SchemaBinary `RpcMessage` envelope wire — fixed `RPC_MESSAGE` layout
/// (fingerprint
/// `0x6bff128648bf1fa7`). Encode/decode use tip `schema_binary_*` fingerprint
/// frames. Memory `RpcMessage` in `rpc.mbt` stays the typed RpcServer API;
/// this file is the Effect pipe envelope. B2 bridges serve onto these frames
/// via `rpc_conn.mbt` (`RpcTransportServe` + thin `RpcClient`). Probe flag:
/// `messageWireOk`.

///|
/// Effect `RpcMessage.EncodedSchema` layout fingerprint (LE on the wire after
/// the `0x21` envelope byte).
pub let rpc_message_fingerprint : UInt64 = 0x6bff128648bf1fa7UL

///|
/// `RequestId = Union([Number, String])`.
#derive(Debug)
pub(all) enum RpcRequestId {
  Number(Double)
  String(String)
}

///|
/// Wire Request (client → server). Holes `payload` hold evolution-mode frames.
#derive(Debug)
pub(all) struct RpcWireRequest {
  id : RpcRequestId
  tag : String
  payload : Bytes
  headers : Array[(String, String)]
  is_notification : Bool
  trace_id : String?
  span_id : String?
  sampled : Bool?
}

///|
/// Effect RPC envelope (fingerprint-mode SchemaBinary).
#derive(Debug)
pub(all) enum RpcWireMessage {
  Request(RpcWireRequest)
  Ack(RpcRequestId)
  Interrupt(RpcRequestId)
  Ping
  Eof
  Chunk(RpcRequestId, Bytes) // values: evolution frame of NonEmptyArray(success)
  Exit(RpcRequestId, Bytes) // exit: evolution frame of Rpc.exitSchema
  Defect(Bytes) // defect: evolution frame of Schema.Defect (JSON)
  Pong
}

///|
fn rpc_msg_field_id(name : String) -> UInt32 {
  schema_binary_field_id_from_name(name)
}

///|
fn rpc_msg_request_id_layout() -> SchemaBinaryLayout {
  Union([Number, Str])
}

///|
fn rpc_msg_headers_item_layout() -> SchemaBinaryLayout {
  Tuple([Str, Str])
}

///|
fn rpc_msg_headers_layout() -> SchemaBinaryLayout {
  Array(rpc_msg_headers_item_layout())
}

///|
fn rpc_msg_span_layout() -> SchemaBinaryLayout {
  Union([Undefined, Str])
}

///|
fn rpc_msg_sampled_layout() -> SchemaBinaryLayout {
  Union([Bool, Undefined])
}

///|
fn rpc_msg_is_notification_layout() -> SchemaBinaryLayout {
  Union([LiteralTrue, Undefined])
}

///|
fn rpc_msg_ack_fields() -> Array[SchemaBinaryField] {
  [
    {
      id: rpc_msg_field_id("requestId"),
      optional: false,
      layout: rpc_msg_request_id_layout(),
    },
  ]
}

///|
fn rpc_msg_exit_fields() -> Array[SchemaBinaryField] {
  [
    {
      id: rpc_msg_field_id("requestId"),
      optional: false,
      layout: rpc_msg_request_id_layout(),
    },
    { id: rpc_msg_field_id("exit"), optional: false, layout: Bytes, },
  ]
}

///|
fn rpc_msg_defect_fields() -> Array[SchemaBinaryField] {
  [{ id: rpc_msg_field_id("defect"), optional: false, layout: Bytes, }]
}

///|
fn rpc_msg_empty_fields() -> Array[SchemaBinaryField] {
  []
}

///|
fn rpc_msg_chunk_fields() -> Array[SchemaBinaryField] {
  [
    { id: rpc_msg_field_id("values"), optional: false, layout: Bytes, },
    {
      id: rpc_msg_field_id("requestId"),
      optional: false,
      layout: rpc_msg_request_id_layout(),
    },
  ]
}

///|
fn rpc_msg_request_fields() -> Array[SchemaBinaryField] {
  [
    {
      id: rpc_msg_field_id("spanId"),
      optional: true,
      layout: rpc_msg_span_layout(),
    },
    { id: rpc_msg_field_id("payload"), optional: false, layout: Bytes, },
    {
      id: rpc_msg_field_id("id"),
      optional: false,
      layout: rpc_msg_request_id_layout(),
    },
    {
      id: rpc_msg_field_id("sampled"),
      optional: true,
      layout: rpc_msg_sampled_layout(),
    },
    { id: rpc_msg_field_id("tag"), optional: false, layout: Str, },
    {
      id: rpc_msg_field_id("traceId"),
      optional: true,
      layout: rpc_msg_span_layout(),
    },
    {
      id: rpc_msg_field_id("headers"),
      optional: false,
      layout: rpc_msg_headers_layout(),
    },
    {
      id: rpc_msg_field_id("isNotification"),
      optional: true,
      layout: rpc_msg_is_notification_layout(),
    },
    {
      id: rpc_msg_field_id("discard"),
      optional: true,
      layout: rpc_msg_is_notification_layout(),
    },
  ]
}

///|
/// Fixed `RPC_MESSAGE` TaggedUnion (member order = ascending sentinel tag).
pub fn rpc_message_layout() -> SchemaBinaryLayout {
  TaggedUnion([
    schema_binary_tagged_variant_str("_tag", "Ack", rpc_msg_ack_fields()),
    schema_binary_tagged_variant_str("_tag", "Exit", rpc_msg_exit_fields()),
    schema_binary_tagged_variant_str("_tag", "Defect", rpc_msg_defect_fields()),
    schema_binary_tagged_variant_str("_tag", "Ping", rpc_msg_empty_fields()),
    schema_binary_tagged_variant_str("_tag", "Eof", rpc_msg_empty_fields()),
    schema_binary_tagged_variant_str("_tag", "Chunk", rpc_msg_chunk_fields()),
    schema_binary_tagged_variant_str("_tag", "Pong", rpc_msg_empty_fields()),
    schema_binary_tagged_variant_str(
      "_tag",
      "Request",
      rpc_msg_request_fields(),
    ),
    schema_binary_tagged_variant_str("_tag", "Interrupt", rpc_msg_ack_fields()),
  ])
}

///|
fn rpc_msg_request_id_value(id : RpcRequestId) -> SchemaBinaryValue {
  match id {
    Number(n) => Variant(0, Num(n))
    String(s) => Variant(1, Str(s))
  }
}

///|
fn rpc_msg_headers_value(
  headers : Array[(String, String)],
) -> SchemaBinaryValue {
  let items : Array[SchemaBinaryValue] = []
  let mut i = 0
  while i < headers.length() {
    let (k, v) = headers[i]
    items.push(Arr([Str(k), Str(v)]))
    i = i + 1
  }
  Arr(items)
}

///|
fn rpc_msg_to_value(msg : RpcWireMessage) -> SchemaBinaryValue {
  let id_tag = rpc_msg_field_id("_tag")
  match msg {
    Ping => Rec([(id_tag, Str("Ping"))])
    Pong => Rec([(id_tag, Str("Pong"))])
    Eof => Rec([(id_tag, Str("Eof"))])
    Ack(rid) =>
      Rec([
        (id_tag, Str("Ack")),
        (rpc_msg_field_id("requestId"), rpc_msg_request_id_value(rid)),
      ])
    Interrupt(rid) =>
      Rec([
        (id_tag, Str("Interrupt")),
        (rpc_msg_field_id("requestId"), rpc_msg_request_id_value(rid)),
      ])
    Chunk(rid, values) =>
      Rec([
        (id_tag, Str("Chunk")),
        (rpc_msg_field_id("requestId"), rpc_msg_request_id_value(rid)),
        (rpc_msg_field_id("values"), Bytes(values)),
      ])
    Exit(rid, exit) =>
      Rec([
        (id_tag, Str("Exit")),
        (rpc_msg_field_id("requestId"), rpc_msg_request_id_value(rid)),
        (rpc_msg_field_id("exit"), Bytes(exit)),
      ])
    Defect(defect) =>
      Rec([(id_tag, Str("Defect")), (rpc_msg_field_id("defect"), Bytes(defect))])
    Request(req) => {
      let pairs : Array[(UInt32, SchemaBinaryValue)] = [
        (id_tag, Str("Request")),
        (rpc_msg_field_id("id"), rpc_msg_request_id_value(req.id)),
        (rpc_msg_field_id("tag"), Str(req.tag)),
        (rpc_msg_field_id("payload"), Bytes(req.payload)),
        (rpc_msg_field_id("headers"), rpc_msg_headers_value(req.headers)),
      ]
      if req.is_notification {
        // Union([LiteralTrue, Undefined]) member 0.
        pairs.push((rpc_msg_field_id("isNotification"), Variant(0, Bool(true))))
      }
      match req.trace_id {
        None => ()
        Some(t) =>
          // Union([Undefined, Str]) member 1.
          pairs.push((rpc_msg_field_id("traceId"), Variant(1, Str(t))))
      }
      match req.span_id {
        None => ()
        Some(s) => pairs.push((rpc_msg_field_id("spanId"), Variant(1, Str(s))))
      }
      match req.sampled {
        None => ()
        Some(b) =>
          // Union([Bool, Undefined]) member 0.
          pairs.push((rpc_msg_field_id("sampled"), Variant(0, Bool(b))))
      }
      Rec(pairs)
    }
  }
}

///|
fn rpc_msg_parse_request_id(
  value : SchemaBinaryValue,
) -> Result[RpcRequestId, String] {
  match value {
    Variant(0, Num(n)) => Ok(Number(n))
    Variant(1, Str(s)) => Ok(String(s))
    Num(n) => Ok(Number(n))
    Str(s) => Ok(String(s))
    _ => Err("bad request id")
  }
}

///|
fn rpc_msg_rec_get(
  pairs : Array[(UInt32, SchemaBinaryValue)],
  id : UInt32,
) -> SchemaBinaryValue? {
  let mut i = 0
  while i < pairs.length() {
    let (fid, val) = pairs[i]
    if fid == id {
      return Some(val)
    }
    i = i + 1
  }
  None
}

///|
fn rpc_msg_rec_get_str(
  pairs : Array[(UInt32, SchemaBinaryValue)],
  id : UInt32,
) -> String? {
  match rpc_msg_rec_get(pairs, id) {
    Some(Str(s)) => Some(s)
    Some(Variant(1, Str(s))) => Some(s)
    _ => None
  }
}

///|
fn rpc_msg_rec_get_bytes(
  pairs : Array[(UInt32, SchemaBinaryValue)],
  id : UInt32,
) -> Result[Bytes, String] {
  match rpc_msg_rec_get(pairs, id) {
    Some(Bytes(b)) => Ok(b)
    Some(_) => Err("expected bytes")
    None => Err("missing bytes field")
  }
}

///|
fn rpc_msg_parse_headers(
  value : SchemaBinaryValue,
) -> Result[Array[(String, String)], String] {
  match value {
    Arr(items) => {
      let out : Array[(String, String)] = []
      let mut i = 0
      while i < items.length() {
        match items[i] {
          Arr(pair) => {
            if pair.length() != 2 {
              return Err("bad header pair len")
            }
            match (pair[0], pair[1]) {
              (Str(k), Str(v)) => out.push((k, v))
              _ => return Err("bad header pair")
            }
          }
          _ => return Err("bad header item")
        }
        i = i + 1
      }
      Ok(out)
    }
    _ => Err("bad headers")
  }
}

///|
fn rpc_msg_from_tagged(
  tag : UInt32,
  pairs : Array[(UInt32, SchemaBinaryValue)],
) -> Result[RpcWireMessage, String] {
  let tag_ack = schema_binary_sentinel_tag_str("_tag", "Ack")
  let tag_exit = schema_binary_sentinel_tag_str("_tag", "Exit")
  let tag_defect = schema_binary_sentinel_tag_str("_tag", "Defect")
  let tag_ping = schema_binary_sentinel_tag_str("_tag", "Ping")
  let tag_eof = schema_binary_sentinel_tag_str("_tag", "Eof")
  let tag_chunk = schema_binary_sentinel_tag_str("_tag", "Chunk")
  let tag_pong = schema_binary_sentinel_tag_str("_tag", "Pong")
  let tag_request = schema_binary_sentinel_tag_str("_tag", "Request")
  let tag_interrupt = schema_binary_sentinel_tag_str("_tag", "Interrupt")
  if tag == tag_ping {
    return Ok(Ping)
  }
  if tag == tag_pong {
    return Ok(Pong)
  }
  if tag == tag_eof {
    return Ok(Eof)
  }
  if tag == tag_ack {
    match rpc_msg_rec_get(pairs, rpc_msg_field_id("requestId")) {
      None => return Err("Ack missing requestId")
      Some(v) =>
        match rpc_msg_parse_request_id(v) {
          Err(e) => return Err(e)
          Ok(rid) => return Ok(Ack(rid))
        }
    }
  }
  if tag == tag_interrupt {
    match rpc_msg_rec_get(pairs, rpc_msg_field_id("requestId")) {
      None => return Err("Interrupt missing requestId")
      Some(v) =>
        match rpc_msg_parse_request_id(v) {
          Err(e) => return Err(e)
          Ok(rid) => return Ok(Interrupt(rid))
        }
    }
  }
  if tag == tag_chunk {
    let rid = match rpc_msg_rec_get(pairs, rpc_msg_field_id("requestId")) {
      None => return Err("Chunk missing requestId")
      Some(v) =>
        match rpc_msg_parse_request_id(v) {
          Err(e) => return Err(e)
          Ok(id) => id
        }
    }
    let values = match
      rpc_msg_rec_get_bytes(pairs, rpc_msg_field_id("values")) {
      Err(e) => return Err(e)
      Ok(b) => b
    }
    return Ok(Chunk(rid, values))
  }
  if tag == tag_exit {
    let rid = match rpc_msg_rec_get(pairs, rpc_msg_field_id("requestId")) {
      None => return Err("Exit missing requestId")
      Some(v) =>
        match rpc_msg_parse_request_id(v) {
          Err(e) => return Err(e)
          Ok(id) => id
        }
    }
    let exit = match rpc_msg_rec_get_bytes(pairs, rpc_msg_field_id("exit")) {
      Err(e) => return Err(e)
      Ok(b) => b
    }
    return Ok(Exit(rid, exit))
  }
  if tag == tag_defect {
    let defect = match
      rpc_msg_rec_get_bytes(pairs, rpc_msg_field_id("defect")) {
      Err(e) => return Err(e)
      Ok(b) => b
    }
    return Ok(Defect(defect))
  }
  if tag == tag_request {
    let id = match rpc_msg_rec_get(pairs, rpc_msg_field_id("id")) {
      None => return Err("Request missing id")
      Some(v) =>
        match rpc_msg_parse_request_id(v) {
          Err(e) => return Err(e)
          Ok(rid) => rid
        }
    }
    let tag_s = match rpc_msg_rec_get(pairs, rpc_msg_field_id("tag")) {
      Some(Str(s)) => s
      _ => return Err("Request missing tag")
    }
    let payload = match
      rpc_msg_rec_get_bytes(pairs, rpc_msg_field_id("payload")) {
      Err(e) => return Err(e)
      Ok(b) => b
    }
    let headers = match rpc_msg_rec_get(pairs, rpc_msg_field_id("headers")) {
      None => return Err("Request missing headers")
      Some(v) =>
        match rpc_msg_parse_headers(v) {
          Err(e) => return Err(e)
          Ok(h) => h
        }
    }
    let is_notification = match
      rpc_msg_rec_get(pairs, rpc_msg_field_id("isNotification")) {
      Some(Variant(0, Bool(true))) | Some(Bool(true)) => true
      _ => false
    }
    let trace_id = rpc_msg_rec_get_str(pairs, rpc_msg_field_id("traceId"))
    let span_id = rpc_msg_rec_get_str(pairs, rpc_msg_field_id("spanId"))
    let sampled = match rpc_msg_rec_get(pairs, rpc_msg_field_id("sampled")) {
      Some(Variant(0, Bool(b))) | Some(Bool(b)) => Some(b)
      _ => None
    }
    return Ok(
      Request({
        id,
        tag: tag_s,
        payload,
        headers,
        is_notification,
        trace_id,
        span_id,
        sampled,
      }),
    )
  }
  Err("unknown envelope tag \{tag}")
}

///|
fn rpc_msg_from_value(
  value : SchemaBinaryValue,
) -> Result[RpcWireMessage, String] {
  match value {
    Tagged(tag, pairs) => rpc_msg_from_tagged(tag, pairs)
    Rec(pairs) =>
      // Discriminator form: locate `_tag` string and rebuild via layout encode path.
      match rpc_msg_rec_get(pairs, rpc_msg_field_id("_tag")) {
        Some(Str(name)) => {
          let tag = schema_binary_sentinel_tag_str("_tag", name)
          rpc_msg_from_tagged(tag, pairs)
        }
        _ => Err("envelope missing _tag")
      }
    _ => Err("envelope not tagged")
  }
}

///|
/// Encode one complete fingerprint frame (`uvarint 0x21 fp body`).
pub fn RpcWireMessage::encode(self : RpcWireMessage) -> Result[Bytes, String] {
  schema_binary_encode_layout_fp(rpc_message_layout(), rpc_msg_to_value(self))
}

///|
/// Decode one complete fingerprint frame under `RPC_MESSAGE`.
pub fn RpcWireMessage::decode(frame : Bytes) -> Result[RpcWireMessage, String] {
  match schema_binary_decode_layout_fp(rpc_message_layout(), frame) {
    Err(e) => Err(e)
    Ok(v) => rpc_msg_from_value(v)
  }
}

///|
fn rpc_msg_hex_byte(n : Int32) -> Char {
  let n = n.land(0xf)
  if n < 10 {
    (0x30 + n).unsafe_to_char()
  } else {
    (0x61 + (n - 10)).unsafe_to_char()
  }
}

///|
fn rpc_msg_hex(bytes : Bytes) -> String {
  let out = StringBuilder()
  let mut i = 0
  while i < bytes.length() {
    let b = bytes[i].to_int()
    out.write_char(rpc_msg_hex_byte(b >> 4))
    out.write_char(rpc_msg_hex_byte(b))
    i = i + 1
  }
  out.to_string()
}

///|
fn rpc_msg_unhex(hex : String) -> Result[Bytes, String] {
  let chars = hex.to_array()
  if chars.length().land(1) != 0 {
    return Err("odd hex")
  }
  let out : Array[Byte] = []
  fn nibble(c : Char) -> Int32? {
    let n = c.to_int()
    if n >= 0x30 && n <= 0x39 {
      Some(n - 0x30)
    } else if n >= 0x61 && n <= 0x66 {
      Some(n - 0x61 + 10)
    } else if n >= 0x41 && n <= 0x46 {
      Some(n - 0x41 + 10)
    } else {
      None
    }
  }
  let mut i = 0
  while i < chars.length() {
    match (nibble(chars[i]), nibble(chars[i + 1])) {
      (Some(hi), Some(lo)) => out.push((hi << 4).lor(lo).to_byte())
      _ => return Err("bad hex")
    }
    i = i + 2
  }
  Ok(Bytes::from_array(out[:]))
}

///|
fn rpc_msg_bytes_from_hex_payload(hex : String) -> Result[Bytes, String] {
  if hex.length() == 0 {
    Ok(Bytes::make(0, b'\x00'))
  } else {
    rpc_msg_unhex(hex)
  }
}

///|
fn rpc_msg_assert_roundtrip(
  name : String,
  msg : RpcWireMessage,
  want_hex : String,
) -> Result[Unit, String] {
  let frame = match msg.encode() {
    Err(e) => return Err("\{name} encode: \{e}")
    Ok(b) => b
  }
  let got = rpc_msg_hex(frame)
  if got != want_hex {
    return Err("\{name} hex got=\{got} want=\{want_hex}")
  }
  let decoded = match RpcWireMessage::decode(frame) {
    Err(e) => return Err("\{name} decode: \{e}")
    Ok(m) => m
  }
  let again = match decoded.encode() {
    Err(e) => return Err("\{name} re-encode: \{e}")
    Ok(b) => b
  }
  if rpc_msg_hex(again) != want_hex {
    return Err("\{name} re-encode hex \{rpc_msg_hex(again)}")
  }
  // Golden fixture bytes must also decode.
  let golden = match rpc_msg_unhex(want_hex) {
    Err(e) => return Err("\{name} unhex: \{e}")
    Ok(b) => b
  }
  match RpcWireMessage::decode(golden) {
    Err(e) => return Err("\{name} golden decode: \{e}")
    Ok(_) => ()
  }
  Ok(())
}

///|
/// SchemaBinary RpcMessage wire smoke + FrameParser feed of golden frames.
/// Returns JSON fragment flags for `__holtRpcProbe` (`messageWireOk`).
pub fn rpc_message_wire_smoke() -> Result[String, String] {
  let layout = rpc_message_layout()
  let fp = schema_binary_layout_fingerprint(layout)
  let fp_hex = rpc_msg_hex(fp)
  if fp_hex != "a71fbf488612ff6b" {
    return Err("RPC_MESSAGE fingerprint \{fp_hex} (want a71fbf488612ff6b)")
  }
  // Tag hashes must match the generated layout.
  if schema_binary_sentinel_tag_str("_tag", "Ack") != 617551858U {
    return Err("Ack tag")
  }
  if schema_binary_sentinel_tag_str("_tag", "Request") != 3414600198U {
    return Err("Request tag")
  }
  if schema_binary_sentinel_tag_str("_tag", "Interrupt") != 3660986442U {
    return Err("Interrupt tag")
  }

  // Golden fixtures (envelope).
  match rpc_msg_assert_roundtrip("ping", Ping, "0a21a71fbf488612ff6b03") {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match rpc_msg_assert_roundtrip("pong", Pong, "0a21a71fbf488612ff6b06") {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match rpc_msg_assert_roundtrip("eof", Eof, "0a21a71fbf488612ff6b04") {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match
    rpc_msg_assert_roundtrip(
      "ack-number",
      Ack(Number(0.0)),
      "0d21a71fbf488612ff6b00020000",
    ) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match
    rpc_msg_assert_roundtrip(
      "ack-string",
      Ack(String("req-7")),
      "1121a71fbf488612ff6b0006017265712d37",
    ) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match
    rpc_msg_assert_roundtrip(
      "interrupt",
      Interrupt(Number(3.0)),
      "0d21a71fbf488612ff6b08020006",
    ) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let payload_min = match rpc_msg_bytes_from_hex_payload("010203") {
    Err(e) => return Err(e)
    Ok(b) => b
  }
  match
    rpc_msg_assert_roundtrip(
      "request-minimal",
      Request({
        id: Number(1.0),
        tag: "Hello",
        payload: payload_min,
        headers: [],
        is_notification: false,
        trace_id: None,
        span_id: None,
        sampled: None,
      }),
      "1a21a71fbf488612ff6b0700030102030200020548656c6c6f0100",
    ) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let payload_empty = Bytes::make(0, b'\x00')
  match
    rpc_msg_assert_roundtrip(
      "request-full",
      Request({
        id: Number(4096.0),
        tag: "Logs",
        payload: payload_empty,
        headers: [("x-holt", "1"), ("k", "v")],
        is_notification: false,
        trace_id: Some("0af7651916cd43dd8448eb211c80319c"),
        span_id: Some("b7ad6b7169203331"),
        sampled: Some(true),
      }),
      "5d21a71fbf488612ff6b07071101623761643662373136393230333333310003008040020001044c6f67732101306166373635313931366364343364643834343865623231316338303331396310020906782d686f6c74013104016b0176",
    ) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let payload_notif = match rpc_msg_bytes_from_hex_payload("09") {
    Err(e) => return Err(e)
    Ok(b) => b
  }
  match
    rpc_msg_assert_roundtrip(
      "request-notification",
      Request({
        id: String("n"),
        tag: "Eval",
        payload: payload_notif,
        headers: [],
        is_notification: true,
        trace_id: None,
        span_id: None,
        sampled: None,
      }),
      "1a21a71fbf488612ff6b0708010902016e044576616c0100020001",
    ) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let exit_bytes = match rpc_msg_bytes_from_hex_payload("042000") {
    Err(e) => return Err(e)
    Ok(b) => b
  }
  match
    rpc_msg_assert_roundtrip(
      "exit",
      Exit(Number(2.0), exit_bytes),
      "1121a71fbf488612ff6b0102000403042000",
    ) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let defect_bytes = match rpc_msg_bytes_from_hex_payload("072022626f6f6d22") {
    Err(e) => return Err(e)
    Ok(b) => b
  }
  match
    rpc_msg_assert_roundtrip(
      "defect",
      Defect(defect_bytes),
      "1321a71fbf488612ff6b0208072022626f6f6d22",
    ) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }

  // FrameParser: feed concatenated golden Ping + Pong frames.
  let ping_msg : RpcWireMessage = RpcWireMessage::Ping
  let pong_msg : RpcWireMessage = RpcWireMessage::Pong
  let ping = match ping_msg.encode() {
    Err(e) => return Err(e)
    Ok(b) => b
  }
  let pong = match pong_msg.encode() {
    Err(e) => return Err(e)
    Ok(b) => b
  }
  let joined = rpc_bytes_concat(ping, pong)
  let parser = FrameParser::default()
  let frames = match parser.feed(joined) {
    Err(e) => return Err("FrameParser: \{e}")
    Ok(fs) => fs
  }
  if frames.length() != 2 {
    return Err("FrameParser frame count \{frames.length()}")
  }
  match RpcWireMessage::decode(frames[0]) {
    Ok(RpcWireMessage::Ping) => ()
    Ok(_) => return Err("FrameParser frame0 not Ping")
    Err(e) => return Err("FrameParser decode0: \{e}")
  }
  match RpcWireMessage::decode(frames[1]) {
    Ok(RpcWireMessage::Pong) => ()
    Ok(_) => return Err("FrameParser frame1 not Pong")
    Err(e) => return Err("FrameParser decode1: \{e}")
  }

  Ok(
    "{\"messageWireOk\":true,\"fingerprintOk\":true,\"goldenOk\":true,\"parserOk\":true}",
  )
}
