///|
/// Effect `sentinelLiteralString` / kind byte for Memory lit subset.
fn schema_binary_sentinel_lit_kind(lit : SchemaBinarySentinelLit) -> Byte {
  match lit {
    Str(_) => b'\x01'
    Int(_) => b'\x02'
    Bool(_) => b'\x03'
  }
}

///|
fn schema_binary_sentinel_lit_string(lit : SchemaBinarySentinelLit) -> String {
  match lit {
    Str(s) => s
    Int(n) => n.to_string()
    Bool(b) => if b { "true" } else { "false" }
  }
}

///|
fn schema_binary_sentinel_lit_value(
  lit : SchemaBinarySentinelLit,
) -> SchemaBinaryValue {
  match lit {
    Str(s) => Str(s)
    Int(n) => Int(n)
    Bool(b) => Bool(b)
  }
}

///|
fn schema_binary_sentinel_lit_eq(
  a : SchemaBinarySentinelLit,
  b : SchemaBinarySentinelLit,
) -> Bool {
  match (a, b) {
    (Str(x), Str(y)) => x == y
    (Int(x), Int(y)) => x == y
    (Bool(x), Bool(y)) => x == y
    _ => false
  }
}

///|
/// Sort string-key sentinels by UTF-8 key (Effect number keys sort first —
/// Memory string-key subset only).
fn schema_binary_sentinels_sorted(
  sentinels : Array[SchemaBinarySentinel],
) -> Array[SchemaBinarySentinel] {
  let out : Array[SchemaBinarySentinel] = []
  let mut i = 0
  while i < sentinels.length() {
    out.push(sentinels[i])
    i = i + 1
  }
  let mut a = 1
  while a < out.length() {
    let mut b = a
    while b > 0 {
      let left = @utf8.encode(out[b - 1].key)
      let right = @utf8.encode(out[b].key)
      // Effect compareBytes: first differing byte, else length.
      let mut cmp = 0
      let n = if left.length() < right.length() {
        left.length()
      } else {
        right.length()
      }
      let mut k = 0
      while k < n {
        if left[k] != right[k] {
          if left[k].to_int() < right[k].to_int() {
            cmp = -1
          } else {
            cmp = 1
          }
          break
        }
        k = k + 1
      }
      if cmp == 0 {
        if left.length() < right.length() {
          cmp = -1
        } else if left.length() > right.length() {
          cmp = 1
        }
      }
      if cmp <= 0 {
        break
      }
      let tmp = out[b - 1]
      out[b - 1] = out[b]
      out[b] = tmp
      b = b - 1
    }
    a = a + 1
  }
  out
}

///|
/// Effect `sentinelSetHash` (sorted multi-key; string keys + Str/Int/Bool lits).
pub fn schema_binary_sentinel_set_hash(
  sentinels : Array[SchemaBinarySentinel],
) -> UInt32 {
  let sorted = schema_binary_sentinels_sorted(sentinels)
  let out : Array[Byte] = []
  let mut i = 0
  while i < sorted.length() {
    let s = sorted[i]
    let key_bytes = @utf8.encode(s.key)
    out.push(b'\x01') // string key (number keys deferred)
    transport_push_u32_le_u(out, key_bytes.length().reinterpret_as_uint())
    let mut j = 0
    while j < key_bytes.length() {
      out.push(key_bytes[j])
      j = j + 1
    }
    let lit_bytes = @utf8.encode(schema_binary_sentinel_lit_string(s.literal))
    out.push(schema_binary_sentinel_lit_kind(s.literal))
    transport_push_u32_le_u(out, lit_bytes.length().reinterpret_as_uint())
    j = 0
    while j < lit_bytes.length() {
      out.push(lit_bytes[j])
      j = j + 1
    }
    i = i + 1
  }
  transport_fnv32(Bytes::from_array(out[:]))
}

///|
/// Effect `sentinelSetHash` for one string-key / string-literal sentinel.
pub fn schema_binary_sentinel_tag_str(key : String, literal : String) -> UInt32 {
  schema_binary_sentinel_set_hash([{ key, literal: Str(literal), }])
}

///|
/// Build a tagged variant from one or more sentinels (tag = sentinelSetHash).
pub fn schema_binary_tagged_variant(
  sentinels : Array[SchemaBinarySentinel],
  fields : Array[SchemaBinaryField],
) -> SchemaBinaryTaggedVariant {
  { tag: schema_binary_sentinel_set_hash(sentinels), sentinels, fields, }
}

///|
/// Build a one-sentinel tagged variant (Effect `_tag: "A"` style).
pub fn schema_binary_tagged_variant_str(
  key : String,
  literal : String,
  fields : Array[SchemaBinaryField],
) -> SchemaBinaryTaggedVariant {
  schema_binary_tagged_variant([{ key, literal: Str(literal), }], fields)
}

///|
fn schema_binary_sentinel_field_id(s : SchemaBinarySentinel) -> UInt32 {
  schema_binary_field_id_from_name(s.key)
}

///|
fn schema_binary_pairs_sorted(
  pairs : Array[(UInt32, SchemaBinaryValue)],
) -> Array[(UInt32, SchemaBinaryValue)] {
  let out : Array[(UInt32, SchemaBinaryValue)] = []
  let mut i = 0
  while i < pairs.length() {
    out.push(pairs[i])
    i = i + 1
  }
  let mut a = 1
  while a < out.length() {
    let mut b = a
    while b > 0 {
      let (lid, _) = out[b - 1]
      let (rid, _) = out[b]
      if lid <= rid {
        break
      }
      let tmp = out[b - 1]
      out[b - 1] = out[b]
      out[b] = tmp
      b = b - 1
    }
    a = a + 1
  }
  out
}

///|
/// Effect decode inject: assign sentinel literals onto payload field pairs.
fn schema_binary_inject_sentinels(
  variant : SchemaBinaryTaggedVariant,
  pairs : Array[(UInt32, SchemaBinaryValue)],
) -> Array[(UInt32, SchemaBinaryValue)] {
  let out : Array[(UInt32, SchemaBinaryValue)] = []
  let mut i = 0
  while i < pairs.length() {
    out.push(pairs[i])
    i = i + 1
  }
  i = 0
  while i < variant.sentinels.length() {
    let s = variant.sentinels[i]
    let sid = schema_binary_sentinel_field_id(s)
    // Skip if already present (idempotent re-inject).
    let mut found = false
    let mut j = 0
    while j < out.length() {
      let (fid, _) = out[j]
      if fid == sid {
        found = true
        break
      }
      j = j + 1
    }
    if !found {
      out.push((sid, schema_binary_sentinel_lit_value(s.literal)))
    }
    i = i + 1
  }
  schema_binary_pairs_sorted(out)
}

///|
/// Strip sentinel field ids from pairs before encoding the wire payload.
fn schema_binary_strip_sentinels(
  variant : SchemaBinaryTaggedVariant,
  pairs : Array[(UInt32, SchemaBinaryValue)],
) -> Array[(UInt32, SchemaBinaryValue)] {
  let out : Array[(UInt32, SchemaBinaryValue)] = []
  let mut i = 0
  while i < pairs.length() {
    let (fid, val) = pairs[i]
    let mut is_sent = false
    let mut j = 0
    while j < variant.sentinels.length() {
      if schema_binary_sentinel_field_id(variant.sentinels[j]) == fid {
        is_sent = true
        break
      }
      j = j + 1
    }
    if !is_sent {
      out.push((fid, val))
    }
    i = i + 1
  }
  out
}

///|
/// Effect `findDiscriminator`: shared sentinel key with a unique literal per
/// variant (Str/Int/Bool literals).
fn schema_binary_tagged_discriminator_key(
  variants : Array[SchemaBinaryTaggedVariant],
) -> String? {
  if variants.length() < 2 {
    return None
  }
  let first = variants[0].sentinels
  if first.length() == 0 {
    return None
  }
  let mut c = 0
  while c < first.length() {
    let key = first[c].key
    let literals : Array[SchemaBinarySentinelLit] = []
    let mut ok = true
    let mut v = 0
    while v < variants.length() {
      let mut found : SchemaBinarySentinelLit? = None
      let mut s = 0
      while s < variants[v].sentinels.length() {
        let sent = variants[v].sentinels[s]
        if sent.key == key {
          found = Some(sent.literal)
          break
        }
        s = s + 1
      }
      match found {
        None => {
          ok = false
          break
        }
        Some(lit) => {
          let mut dup = false
          let mut d = 0
          while d < literals.length() {
            if schema_binary_sentinel_lit_eq(literals[d], lit) {
              dup = true
              break
            }
            d = d + 1
          }
          if dup {
            ok = false
            break
          }
          literals.push(lit)
        }
      }
      v = v + 1
    }
    if ok && literals.length() == variants.length() {
      return Some(key)
    }
    c = c + 1
  }
  None
}

///|
/// Match a Rec field value against a sentinel literal (discriminator sugar).
fn schema_binary_value_matches_sentinel_lit(
  val : SchemaBinaryValue,
  lit : SchemaBinarySentinelLit,
) -> Bool {
  match (val, lit) {
    (Str(x), Str(y)) => x == y
    (Int(x), Int(y)) => x == y
    (Bool(x), Bool(y)) => x == y
    // Accept Num whole numbers as Int discriminator (Schema.Number → lit Int).
    (Num(x), Int(y)) => x == y.to_double()
    _ => false
  }
}

///|
/// Discriminator encode sugar: pick variant from Rec sentinel field, strip
/// sentinels, then write K.variant wire (mirrors Effect encodeUnion).
fn schema_binary_encode_tagged_union_from_rec(
  arr : Array[Byte],
  variants : Array[SchemaBinaryTaggedVariant],
  pairs : Array[(UInt32, SchemaBinaryValue)],
  positional : Bool,
) -> Result[Unit, String] {
  match schema_binary_tagged_discriminator_key(variants) {
    None => Err("tagged union Rec encode needs discriminator")
    Some(key) => {
      let kid = schema_binary_field_id_from_name(key)
      match schema_binary_rec_get(pairs, kid) {
        None => Err("missing discriminator \{key}")
        Some(val) => {
          let mut matched : SchemaBinaryTaggedVariant? = None
          let mut i = 0
          while i < variants.length() {
            let mut s = 0
            while s < variants[i].sentinels.length() {
              let sent = variants[i].sentinels[s]
              if sent.key == key &&
                schema_binary_value_matches_sentinel_lit(val, sent.literal) {
                matched = Some(variants[i])
                break
              }
              s = s + 1
            }
            match matched {
              Some(_) => break
              None => ()
            }
            i = i + 1
          }
          match matched {
            None => Err("no variant for discriminator \{key}")
            Some(variant) => {
              let stripped = schema_binary_strip_sentinels(variant, pairs)
              schema_binary_encode_tagged_union(
                arr,
                variants,
                variant.tag,
                stripped,
                positional,
              )
            }
          }
        }
      }
    }
  }
}

///|
/// Field-tag uvarint (Effect tags up to ~35 bits = id*8+kind).
fn transport_push_uvarint64(arr : Array[Byte], n0 : UInt64) -> Unit {
  let mut n = n0
  while n > 0x7FUL {
    let low = n.land(0x7FUL).to_int().lor(0x80)
    arr.push(low.to_byte())
    n = n >> 7
  }
  arr.push(n.to_byte())
}

///|
fn transport_read_uvarint64(bytes : Bytes, pos : Int32) -> (UInt64, Int32)? {
  let mut len : UInt64 = 0UL
  let mut i = 0
  while i < 10 {
    if pos + i >= bytes.length() {
      return None
    }
    let b = bytes[pos + i].to_uint64()
    len = len.lor(b.land(0x7FUL) << (7 * i))
    if b.land(0x80UL) == 0UL {
      return Some((len, i + 1))
    }
    i = i + 1
  }
  None
}

///|
fn transport_push_u32_le_u(arr : Array[Byte], n : UInt32) -> Unit {
  arr.push(n.land(0xffU).to_byte())
  arr.push((n >> 8).land(0xffU).to_byte())
  arr.push((n >> 16).land(0xffU).to_byte())
  arr.push((n >> 24).land(0xffU).to_byte())
}

///|
fn transport_read_u32_le(bytes : Bytes, pos : Int32) -> UInt32? {
  if pos + 4 > bytes.length() {
    return None
  }
  let b0 = bytes[pos].to_uint()
  let b1 = bytes[pos + 1].to_uint()
  let b2 = bytes[pos + 2].to_uint()
  let b3 = bytes[pos + 3].to_uint()
  Some(b0.lor(b1 << 8).lor(b2 << 16).lor(b3 << 24))
}

///|
fn schema_binary_field_tag(id : UInt32, kind : Int32) -> UInt64 {
  id.to_uint64() * 8UL + kind.to_uint64()
}

///|
fn transport_push_u64_le(arr : Array[Byte], n : UInt64) -> Unit {
  schema_binary_append_bytes(arr, n.to_le_bytes())
}

///|
fn schema_binary_union_kind(
  layout : SchemaBinaryLayout,
) -> Result[Int32, String] {
  match layout {
    Null => Ok(union_kind_null)
    Undefined => Ok(union_kind_undefined)
    Bool | LiteralTrue => Ok(union_kind_bool)
    Literal(leaf, _) => schema_binary_union_kind(leaf)
    Int | Number => Ok(union_kind_number)
    Str => Ok(union_kind_string)
    Bytes => Ok(union_kind_bytes)
    Struct(_) => Ok(union_kind_struct)
    Array(_) | Tuple(_) => Ok(union_kind_array)
    Json => Err("json union kind unsupported")
    Never | Exit(_, _, _) | Union(_) | TaggedUnion(_) =>
      Err("nested union kind unsupported")
  }
}

///|
/// `isInlineSlot` for the Memory layout subset (Bool packed, Int self-delimiting,
/// Null/Undefined zero-width, LiteralTrue packed as Bool).
fn schema_binary_layout_inline(layout : SchemaBinaryLayout) -> Bool {
  match layout {
    Null | Undefined | Bool | LiteralTrue | Int => true
    Literal(leaf, _) => schema_binary_layout_inline(leaf)
    Str
    | Bytes
    | Number
    | Array(_)
    | Tuple(_)
    | Struct(_)
    | Union(_)
    | TaggedUnion(_)
    | Never
    | Json
    | Exit(_, _, _) => false
  }
}

///|
/// Infer a uniform layout from a value (encode path without an explicit table).
fn schema_binary_infer_layout(value : SchemaBinaryValue) -> SchemaBinaryLayout {
  match value {
    Null => Null
    Undefined => Undefined
    Bool(_) => Bool
    Str(_) => Str
    Int(_) => Int
    Bytes(_) => Bytes
    Num(_) => Number
    Arr(items) =>
      if items.length() == 0 {
        Array(Null)
      } else {
        Array(schema_binary_infer_layout(items[0]))
      }
    Json(_) => Json
    ExitOk(_) | ExitErr(_) => Null // Exit needs an explicit layout table
    Rec(_) | Variant(_, _) | Tagged(_, _) => Null // Struct/Union need an explicit layout table
  }
}

///|
fn schema_binary_append_bytes(arr : Array[Byte], raw : Bytes) -> Unit {
  let mut i = 0
  while i < raw.length() {
    arr.push(raw[i])
    i = i + 1
  }
}
