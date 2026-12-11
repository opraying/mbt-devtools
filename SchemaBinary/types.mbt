///|
/// Contiguous stream framing (+ layout-driven SchemaBinary evolution +
/// fingerprint encode/decode for Null/Undefined/Bool/String/Int/Bytes/Number/
/// Array/Tuple/LiteralTrue/Literal/Struct/Union/TaggedUnion/Exit/Never/Json).
/// Memory + OS TCP `TransportConn` (loopback via `ByteTransport` /
/// `OsTcpByteTransport`; Memory TCP/stdio duplex retained). Effect FNV-32
/// field ids + tagged unions with multi-key / Str|Int|Bool sentinel inject +
/// discriminator. Nested fingerprint mode keeps positional unions/structs
/// (Effect RPC envelopes). Guest probe `__holtTransportProbe` (no bind*).
/// Deferred: OS process stdio adapters, multi-thread Channel readers,
/// number/symbol keys, bigint/symbol sentinel literals, full Cause/Option,
/// Json non-string round-trip.

///|
/// Effect SchemaBinary evolution envelope (`0x20`).
pub let schema_binary_envelope : Byte = b'\x20'

///|
/// Effect SchemaBinary fingerprint envelope (`0x21`).
pub let schema_binary_envelope_fp : Byte = b'\x21'

///|
/// Effect default `maxFrameSize` for `layerSchemaBinary` (16 MiB).
pub let schema_binary_default_max_frame : Int32 = 16777216

///|
/// One struct field in a Memory SchemaBinary layout (Effect `fieldId`).
#derive(Debug, Eq)
pub(all) struct SchemaBinaryField {
  /// Effect field id (explicit `fieldId(n)` or FNV-32 of UTF-8 name).
  id : UInt32
  optional : Bool
  layout : SchemaBinaryLayout
}

///|
/// Effect sentinel literal subset (string / number / boolean; no bigint/symbol).
#derive(Debug, Eq)
pub(all) enum SchemaBinarySentinelLit {
  Str(String)
  /// Effect `typeof === "number"` (hash kind 2); Memory whole-number subset.
  Int(Int32)
  Bool(Bool)
}

///|
/// One Effect sentinel (string keys; Str/Int/Bool literals). Multi-key variants
/// hash via sorted `sentinelSetHash`.
#derive(Debug, Eq)
pub(all) struct SchemaBinarySentinel {
  key : String
  literal : SchemaBinarySentinelLit
}

///|
/// Effect tagged-union variant (`K.variant` + u32le tag + struct payload
/// without sentinel keys). `tag` is `sentinelSetHash` (FNV-32). Sentinels are
/// stripped on encode and re-injected on decode (Effect `assignProperty`).
#derive(Debug, Eq)
pub(all) struct SchemaBinaryTaggedVariant {
  tag : UInt32
  sentinels : Array[SchemaBinarySentinel]
  fields : Array[SchemaBinaryField]
}

///|
/// Layout table subset for Memory SchemaBinary (mirrors Effect SchemaBinary
/// leaves + Array/Struct/Union). Decode is layout-driven — Int(0),
/// Bool(false), and empty Array share wire bytes.
#derive(Debug, Eq)
pub(all) enum SchemaBinaryLayout {
  Null
  /// Effect `Schema.Undefined` (fingerprint tag 3; zero-width).
  Undefined
  Bool
  Str
  Int
  Bytes
  /// Effect `Schema.Number` (varint / short-decimal / f64).
  Number
  /// Effect `Schema.Literal(true)` over Bool — RPC `isNotification` member.
  /// Fingerprint-equivalent to `Literal(Bool, [Bool(true)])`.
  LiteralTrue
  /// Uniform `Schema.Array(elem)` (`rest = [elem]`, count prefix).
  Array(SchemaBinaryLayout)
  /// Fixed-length tuple (`elements = […]`, no rest / no count) — header pairs.
  Tuple(Array[SchemaBinaryLayout])
  /// Effect `Schema.Struct` with field ids (explicit or FNV-32 name; sorted).
  Struct(Array[SchemaBinaryField])
  /// Effect `Schema.Union` kind-byte members (evolution: kind; fingerprint: index).
  Union(Array[SchemaBinaryLayout])
  /// Effect sentinel-tagged union variants (`K.variant` + u32le tag).
  TaggedUnion(Array[SchemaBinaryTaggedVariant])
  /// Effect `Schema.Never` (fingerprint tag 16). Encode/decode always fail.
  Never
  /// Effect `Schema.Json` (fingerprint tag 10). Wire is raw utf8 JSON text.
  Json
  /// Effect `Exit` (fingerprint tag 22): success, error, defect layouts.
  Exit(SchemaBinaryLayout, SchemaBinaryLayout, SchemaBinaryLayout)
  /// Effect `Schema.Literal` over a leaf plus the allowed sentinel values.
  Literal(SchemaBinaryLayout, Array[SchemaBinarySentinelLit])
}

///|
/// SchemaBinary value kinds for Memory smoke (evolution / fingerprint body).
#derive(Debug)
pub(all) enum SchemaBinaryValue {
  Null
  Undefined
  Bool(Bool)
  Str(String)
  Int(Int32)
  Bytes(Bytes)
  Num(Double)
  Arr(Array[SchemaBinaryValue])
  /// Struct fields as `(field_id, value)` pairs (present keys only).
  Rec(Array[(UInt32, SchemaBinaryValue)])
  /// Union member `index` into the layout's member list + payload.
  Variant(Int32, SchemaBinaryValue)
  /// Tagged-union variant: Effect sentinel hash tag + payload field pairs.
  Tagged(UInt32, Array[(UInt32, SchemaBinaryValue)])
  /// Effect `Json` payload stored as utf8 JSON text (not re-parsed).
  Json(String)
  /// Effect `Exit` success (wire tag byte `0` + success value).
  ExitOk(SchemaBinaryValue)
  /// Effect `Exit` failure (wire tag byte `1` + cause reasons).
  /// Hello goldens only exercise success; failure encode/decode is present.
  ExitErr(Array[SchemaBinaryCauseReason])
}

///|
/// One Effect Cause reason (subset). Tag bytes: 0 fail, 1 die, 2 interrupt,
/// 3 interrupt+fiberId. Full Cause layout fingerprint is deferred.
#derive(Debug)
pub(all) enum SchemaBinaryCauseReason {
  Fail(SchemaBinaryValue)
  Die(SchemaBinaryValue)
  Interrupt
  InterruptFiber(Double)
}

///|
pub fn transport_bytes_eq(a : Bytes, b : Bytes) -> Bool {
  if a.length() != b.length() {
    return false
  }
  let mut i = 0
  while i < a.length() {
    if a[i] != b[i] {
      return false
    }
    i = i + 1
  }
  true
}

///|
pub fn transport_bytes_concat(a : Bytes, b : Bytes) -> Bytes {
  let n = a.length() + b.length()
  if n == 0 {
    return Bytes::make(0, b'\x00')
  }
  let arr : Array[Byte] = Array::make(n, b'\x00')
  let mut i = 0
  while i < a.length() {
    arr[i] = a[i]
    i = i + 1
  }
  let mut j = 0
  while j < b.length() {
    arr[i + j] = b[j]
    j = j + 1
  }
  Bytes::from_array(arr[:])
}

///|
pub fn transport_bytes_slice(src : Bytes, start : Int32, end : Int32) -> Bytes {
  let mut s = start
  let mut e = end
  if s < 0 {
    s = 0
  }
  if e > src.length() {
    e = src.length()
  }
  if e < s {
    return Bytes::make(0, b'\x00')
  }
  let n = e - s
  if n == 0 {
    return Bytes::make(0, b'\x00')
  }
  let arr : Array[Byte] = Array::make(n, b'\x00')
  let mut i = 0
  while i < n {
    arr[i] = src[s + i]
    i = i + 1
  }
  Bytes::from_array(arr[:])
}

///|
pub fn transport_hex(bytes : Bytes) -> String {
  let digits = "0123456789abcdef"
  let out = StringBuilder()
  let mut i = 0
  while i < bytes.length() {
    let c = bytes[i].to_int()
    let hi = (c >> 4).land(0xf)
    let lo = c.land(0xf)
    out.write_view(digits[hi:hi + 1])
    out.write_view(digits[lo:lo + 1])
    i = i + 1
  }
  out.to_string()
}

///|
/// Append unsigned LEB128 / Effect uvarint.
fn transport_push_uvarint(arr : Array[Byte], n0 : Int32) -> Unit {
  // n is treated as unsigned magnitude for framing sizes (≥0).
  let mut n = n0
  while n > 0x7f {
    arr.push(n.land(0x7f).lor(0x80).to_byte())
    n = n >> 7
  }
  arr.push(n.to_byte())
}

///|
/// Decode uvarint at `pos`; returns (value, bytes_consumed) or None on short /
/// overlong header.
fn transport_read_uvarint(bytes : Bytes, pos : Int32) -> (Int32, Int32)? {
  let mut len = 0
  let mut i = 0
  while i < 10 {
    if pos + i >= bytes.length() {
      return None
    }
    let b = bytes[pos + i].to_int()
    len = len.lor(b.land(0x7f) << (7 * i))
    if b.land(0x80) == 0 {
      return Some((len, i + 1))
    }
    i = i + 1
  }
  None
}

///|
/// Effect `numberVarint` (sign-magnitude): `uvarint(|n| * 2 + [n < 0]).
fn transport_push_number_varint(arr : Array[Byte], n : Int32) -> Unit {
  let negative = n < 0
  let magnitude = if negative { 0 - n } else { n }
  let sign_bit = if negative { 1 } else { 0 }
  transport_push_uvarint(arr, magnitude * 2 + sign_bit)
}

///|
/// Decode one `numberVarint` at `pos`.
fn transport_read_number_varint(bytes : Bytes, pos : Int32) -> (Int32, Int32)? {
  match transport_read_uvarint(bytes, pos) {
    None => None
    Some((code, n)) => {
      let negative = code.land(1) == 1
      let magnitude = code >> 1
      let value = if negative { 0 - magnitude } else { magnitude }
      Some((value, n))
    }
  }
}

///|
/// Effect SchemaBinary field wire kinds (`FIELD_WIRE_*`).
let field_wire_sized : Int32 = 0

///|
let field_wire_varint : Int32 = 1

///|
let field_wire_fixed64 : Int32 = 2

///|
let field_wire_false : Int32 = 3

///|
let field_wire_true : Int32 = 4

///|
let field_wire_decimal : Int32 = 5

///|
/// Effect union member kind tags (`K.*`) for evolution mode.
let union_kind_bool : Int32 = 1

///|
let union_kind_null : Int32 = 2

///|
let union_kind_number : Int32 = 4

///|
let union_kind_string : Int32 = 5

///|
let union_kind_bytes : Int32 = 6

///|
let union_kind_struct : Int32 = 9

///|
let union_kind_variant : Int32 = 10

///|
let union_kind_array : Int32 = 11

///|
/// Fingerprint structure tags (`F.*`) for layout FNV-64.
let fp_tag_bool : Int32 = 1

///|
let fp_tag_null : Int32 = 2

///|
let fp_tag_undefined : Int32 = 3

///|
let fp_tag_number : Int32 = 4

///|
let fp_tag_int : Int32 = 5

///|
let fp_tag_string : Int32 = 6

///|
let fp_tag_bytes : Int32 = 8

///|
let fp_tag_struct : Int32 = 17

///|
let fp_tag_array : Int32 = 18

///|
let fp_tag_union : Int32 = 19

///|
let fp_tag_literal : Int32 = 25

///|
/// Effect fingerprint tag for `Schema.Json`.
let fp_tag_json : Int32 = 10

///|
/// Effect fingerprint tag for `Schema.Never`.
let fp_tag_never : Int32 = 16

///|
/// Effect fingerprint tag for `Schema.Exit`.
let fp_tag_exit : Int32 = 22

///|
let union_kind_undefined : Int32 = 3

///|
let decimal_scale_max : Int32 = 8

///|
let number_varint_max_bytes : Int32 = 7

///|
fn transport_pow10(scale : Int32) -> Double {
  match scale {
    1 => 10.0
    2 => 100.0
    3 => 1000.0
    4 => 10000.0
    5 => 100000.0
    6 => 1000000.0
    7 => 10000000.0
    8 => 100000000.0
    _ => 1.0
  }
}

///|
fn transport_push_f64(arr : Array[Byte], n : Double) -> Unit {
  schema_binary_append_bytes(arr, n.reinterpret_as_uint64().to_le_bytes())
}

///|
fn transport_read_f64(bytes : Bytes, pos : Int32) -> Double? {
  if pos + 8 > bytes.length() {
    return None
  }
  let bits = bytes[pos]
    .to_uint64()
    .lor(bytes[pos + 1].to_uint64() << 8)
    .lor(bytes[pos + 2].to_uint64() << 16)
    .lor(bytes[pos + 3].to_uint64() << 24)
    .lor(bytes[pos + 4].to_uint64() << 32)
    .lor(bytes[pos + 5].to_uint64() << 40)
    .lor(bytes[pos + 6].to_uint64() << 48)
    .lor(bytes[pos + 7].to_uint64() << 56)
  Some(bits.reinterpret_as_double())
}

///|
/// Short-decimal scale for Effect Number, or 0 when f64 is required.
fn transport_decimal_scale(value : Double) -> Int32 {
  let mut scale = 1
  while scale <= decimal_scale_max {
    let factor = transport_pow10(scale)
    let mantissa = (value * factor).round()
    // mantissa must stay inside Effect's 41-bit short-decimal bound roughly;
    // Memory smoke stays well below that.
    if mantissa / factor == value {
      return scale
    }
    scale = scale + 1
  }
  0
}

///|
fn transport_num_is_varint_int(value : Double) -> Bool {
  if value.is_nan() || value.is_inf() {
    return false
  }
  let as_int = value.to_int()
  as_int.to_double() == value
}

///|
fn transport_fnv64(bytes : Array[Byte]) -> UInt64 {
  let mut hash : UInt64 = 14695981039346656037UL
  let prime : UInt64 = 1099511628211UL
  let mut i = 0
  while i < bytes.length() {
    hash = (hash ^ bytes[i].to_uint64()) * prime
    i = i + 1
  }
  hash
}

///|
/// Effect `fnv32` (unsigned wrap) — field-id-from-name + sentinelSetHash.
fn transport_fnv32(bytes : Bytes) -> UInt32 {
  let mut hash : UInt32 = 2166136261U // 0x811C9DC5
  let prime : UInt32 = 16777619U // 0x01000193
  let mut i = 0
  while i < bytes.length() {
    hash = (hash ^ bytes[i].to_uint()) * prime
    i = i + 1
  }
  hash
}

///|
/// Effect field id from property name: `fnv32(utf8(name))` (no explicit fieldId).
pub fn schema_binary_field_id_from_name(name : String) -> UInt32 {
  transport_fnv32(@utf8.encode(name))
}
