///|
/// Encode a value under `layout` into `arr` (no frame / envelope).
fn schema_binary_encode_value(
  arr : Array[Byte],
  layout : SchemaBinaryLayout,
  value : SchemaBinaryValue,
) -> Result[Unit, String] {
  schema_binary_encode_value_mode(arr, layout, value, false)
}

///|
fn schema_binary_encode_tuple(
  arr : Array[Byte],
  elems : Array[SchemaBinaryLayout],
  items : Array[SchemaBinaryValue],
  positional : Bool,
) -> Result[Unit, String] {
  if items.length() != elems.length() {
    return Err("tuple length mismatch")
  }
  let mut i = 0
  while i < elems.length() {
    if schema_binary_layout_inline(elems[i]) {
      match
        schema_binary_encode_value_mode(arr, elems[i], items[i], positional) {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
    } else {
      match
        schema_binary_encode_sized_mode(arr, elems[i], items[i], positional) {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
    }
    i = i + 1
  }
  Ok(())
}

///|
fn schema_binary_encode_array(
  arr : Array[Byte],
  elem : SchemaBinaryLayout,
  items : Array[SchemaBinaryValue],
  positional : Bool,
) -> Result[Unit, String] {
  transport_push_uvarint(arr, items.length())
  let inline = schema_binary_layout_inline(elem)
  let mut i = 0
  while i < items.length() {
    if inline {
      match schema_binary_encode_value_mode(arr, elem, items[i], positional) {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
    } else {
      match schema_binary_encode_sized_mode(arr, elem, items[i], positional) {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
    }
    i = i + 1
  }
  Ok(())
}

///|
fn schema_binary_encode_number(
  arr : Array[Byte],
  n : Double,
) -> Result[Unit, String] {
  if transport_num_is_varint_int(n) {
    transport_push_number_varint(arr, n.to_int())
    return Ok(())
  }
  let scale = transport_decimal_scale(n)
  if scale > 0 {
    let mantissa = (n * transport_pow10(scale)).round().to_int()
    transport_push_number_varint(arr, mantissa)
    arr.push(scale.to_byte())
    Ok(())
  } else {
    transport_push_f64(arr, n)
    Ok(())
  }
}

///|
fn schema_binary_encode_sized(
  arr : Array[Byte],
  layout : SchemaBinaryLayout,
  value : SchemaBinaryValue,
) -> Result[Unit, String] {
  schema_binary_encode_sized_mode(arr, layout, value, false)
}

///|
fn schema_binary_encode_sized_mode(
  arr : Array[Byte],
  layout : SchemaBinaryLayout,
  value : SchemaBinaryValue,
  positional : Bool,
) -> Result[Unit, String] {
  let inner : Array[Byte] = []
  match schema_binary_encode_value_mode(inner, layout, value, positional) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  transport_push_uvarint(arr, inner.length())
  let mut i = 0
  while i < inner.length() {
    arr.push(inner[i])
    i = i + 1
  }
  Ok(())
}

///|
pub fn schema_binary_rec_get(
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
fn schema_binary_sorted_field_indices(
  fields : Array[SchemaBinaryField],
) -> Array[Int32] {
  let idxs : Array[Int32] = []
  let mut i = 0
  while i < fields.length() {
    idxs.push(i)
    i = i + 1
  }
  // Insertion sort by field id (ascending) — Effect encodes by sorted id.
  let mut a = 1
  while a < idxs.length() {
    let mut b = a
    while b > 0 {
      let left = fields[idxs[b - 1]].id
      let right = fields[idxs[b]].id
      if left <= right {
        break
      }
      let tmp = idxs[b - 1]
      idxs[b - 1] = idxs[b]
      idxs[b] = tmp
      b = b - 1
    }
    a = a + 1
  }
  idxs
}

///|
fn schema_binary_encode_struct_field(
  arr : Array[Byte],
  field : SchemaBinaryField,
  value : SchemaBinaryValue,
) -> Result[Unit, String] {
  // Literal fields use the leaf's wire kind (`field_wire_mask` follows leaf).
  match field.layout {
    Literal(leaf, lits) => {
      if !schema_binary_lit_allows(lits, value) {
        return Err("struct literal field")
      }
      let peeled = { ..field, layout: leaf, }
      return schema_binary_encode_struct_field(arr, peeled, value)
    }
    _ => ()
  }
  match field.layout {
    Bool =>
      match value {
        Bool(b) => {
          let kind = if b { field_wire_true } else { field_wire_false }
          transport_push_uvarint64(arr, schema_binary_field_tag(field.id, kind))
          Ok(())
        }
        _ => Err("struct bool field")
      }
    Int =>
      match value {
        Int(n) => {
          transport_push_uvarint64(
            arr,
            schema_binary_field_tag(field.id, field_wire_varint),
          )
          transport_push_number_varint(arr, n)
          Ok(())
        }
        _ => Err("struct int field")
      }
    Number =>
      match value {
        Num(n) =>
          if transport_num_is_varint_int(n) {
            transport_push_uvarint64(
              arr,
              schema_binary_field_tag(field.id, field_wire_varint),
            )
            transport_push_number_varint(arr, n.to_int())
            Ok(())
          } else {
            let scale = transport_decimal_scale(n)
            if scale > 0 {
              transport_push_uvarint64(
                arr,
                schema_binary_field_tag(field.id, field_wire_decimal),
              )
              let mantissa = (n * transport_pow10(scale)).round().to_int()
              transport_push_number_varint(arr, mantissa)
              transport_push_uvarint(arr, scale)
              Ok(())
            } else {
              transport_push_uvarint64(
                arr,
                schema_binary_field_tag(field.id, field_wire_fixed64),
              )
              transport_push_f64(arr, n)
              Ok(())
            }
          }
        Int(n) => {
          transport_push_uvarint64(
            arr,
            schema_binary_field_tag(field.id, field_wire_varint),
          )
          transport_push_number_varint(arr, n)
          Ok(())
        }
        _ => Err("struct number field")
      }
    _ => {
      // SIZED: tag uses SIZED kind, then length-prefixed payload.
      transport_push_uvarint64(
        arr,
        schema_binary_field_tag(field.id, field_wire_sized),
      )
      schema_binary_encode_sized(arr, field.layout, value)
    }
  }
}

///|
fn schema_binary_encode_struct(
  arr : Array[Byte],
  fields : Array[SchemaBinaryField],
  pairs : Array[(UInt32, SchemaBinaryValue)],
  positional : Bool,
) -> Result[Unit, String] {
  if positional {
    // Fingerprint mode: optional presence bitmap + positional payloads.
    let mut optional_count = 0
    let mut i = 0
    while i < fields.length() {
      if fields[i].optional {
        optional_count = optional_count + 1
      }
      i = i + 1
    }
    let bitmap_bytes = (optional_count + 7) >> 3
    let bitmap_start = arr.length()
    let mut b = 0
    while b < bitmap_bytes {
      arr.push(b'\x00')
      b = b + 1
    }
    let mut optional_index = 0
    i = 0
    while i < fields.length() {
      let field = fields[i]
      match schema_binary_rec_get(pairs, field.id) {
        None => {
          if !field.optional {
            return Err("missing required field \{field.id}")
          }
          optional_index = optional_index + 1
        }
        Some(val) => {
          if field.optional {
            let byte_i = optional_index >> 3
            let bit = 1 << optional_index.land(7)
            let cur = arr[bitmap_start + byte_i].to_int()
            arr[bitmap_start + byte_i] = cur.lor(bit).to_byte()
            optional_index = optional_index + 1
          }
          if schema_binary_layout_inline(field.layout) {
            match
              schema_binary_encode_value_mode(arr, field.layout, val, true) {
              Err(e) => return Err(e)
              Ok(_) => ()
            }
          } else {
            match
              schema_binary_encode_sized_mode(arr, field.layout, val, true) {
              Err(e) => return Err(e)
              Ok(_) => ()
            }
          }
        }
      }
      i = i + 1
    }
    Ok(())
  } else {
    let order = schema_binary_sorted_field_indices(fields)
    let mut i = 0
    while i < order.length() {
      let field = fields[order[i]]
      match schema_binary_rec_get(pairs, field.id) {
        None =>
          if !field.optional {
            return Err("missing required field \{field.id}")
          }
        Some(val) =>
          match schema_binary_encode_struct_field(arr, field, val) {
            Err(e) => return Err(e)
            Ok(_) => ()
          }
      }
      i = i + 1
    }
    Ok(())
  }
}

///|
fn schema_binary_encode_union(
  arr : Array[Byte],
  members : Array[SchemaBinaryLayout],
  index : Int32,
  payload : SchemaBinaryValue,
  positional : Bool,
) -> Result[Unit, String] {
  if index < 0 || index >= members.length() {
    return Err("union index out of range")
  }
  let union_member = members[index]
  if positional {
    transport_push_uvarint(arr, index)
  } else {
    match schema_binary_union_kind(union_member) {
      Err(e) => return Err(e)
      Ok(kind) => arr.push(kind.to_byte())
    }
  }
  schema_binary_encode_value(arr, union_member, payload)
}

///|
fn schema_binary_find_tagged(
  variants : Array[SchemaBinaryTaggedVariant],
  tag : UInt32,
) -> SchemaBinaryTaggedVariant? {
  let mut i = 0
  while i < variants.length() {
    if variants[i].tag == tag {
      return Some(variants[i])
    }
    i = i + 1
  }
  None
}

///|
fn schema_binary_tagged_sorted_indices(
  variants : Array[SchemaBinaryTaggedVariant],
) -> Array[Int32] {
  let idxs : Array[Int32] = []
  let mut i = 0
  while i < variants.length() {
    idxs.push(i)
    i = i + 1
  }
  let mut a = 1
  while a < idxs.length() {
    let mut b = a
    while b > 0 {
      let left = variants[idxs[b - 1]].tag
      let right = variants[idxs[b]].tag
      if left <= right {
        break
      }
      let tmp = idxs[b - 1]
      idxs[b - 1] = idxs[b]
      idxs[b] = tmp
      b = b - 1
    }
    a = a + 1
  }
  idxs
}

///|
/// Effect tagged-union encode: evolution `K.variant` + u32le tag + struct
/// payload; fingerprint uses sorted-tag position uvarint.
fn schema_binary_encode_tagged_union(
  arr : Array[Byte],
  variants : Array[SchemaBinaryTaggedVariant],
  tag : UInt32,
  pairs : Array[(UInt32, SchemaBinaryValue)],
  positional : Bool,
) -> Result[Unit, String] {
  match schema_binary_find_tagged(variants, tag) {
    None => return Err("unknown variant tag \{tag}")
    Some(variant) => {
      if positional {
        let order = schema_binary_tagged_sorted_indices(variants)
        let mut pos = -1
        let mut i = 0
        while i < order.length() {
          if variants[order[i]].tag == tag {
            pos = i
            break
          }
          i = i + 1
        }
        if pos < 0 {
          return Err("variant position")
        }
        transport_push_uvarint(arr, pos)
      } else {
        arr.push(union_kind_variant.to_byte())
        transport_push_u32_le_u(arr, tag)
      }
      let stripped = schema_binary_strip_sentinels(variant, pairs)
      schema_binary_encode_struct(arr, variant.fields, stripped, positional)
    }
  }
}

///|
/// Encode one complete SchemaBinary evolution frame under an explicit layout:
/// `uvarint(len) 0x20 body`.
pub fn schema_binary_encode_layout(
  layout : SchemaBinaryLayout,
  value : SchemaBinaryValue,
) -> Result[Bytes, String] {
  let body : Array[Byte] = []
  body.push(schema_binary_envelope)
  match schema_binary_encode_value(body, layout, value) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let out : Array[Byte] = []
  transport_push_uvarint(out, body.length())
  let mut i = 0
  while i < body.length() {
    out.push(body[i])
    i = i + 1
  }
  Ok(Bytes::from_array(out[:]))
}

///|
/// Encode one complete SchemaBinary evolution frame, inferring layout from the
/// value (Null/Bool/Str/Int/Bytes/uniform Arr).
pub fn schema_binary_encode_evolution(value : SchemaBinaryValue) -> Bytes {
  match schema_binary_encode_layout(schema_binary_infer_layout(value), value) {
    Ok(b) => b
    Err(_) =>
      // Infer always matches the value shape; keep a Null frame if somehow not.
      match schema_binary_encode_layout(Null, Null) {
        Ok(b) => b
        Err(_) => Bytes::make(0, b'\x00')
      }
  }
}

///|
pub fn schema_binary_encode_value_mode(
  arr : Array[Byte],
  layout : SchemaBinaryLayout,
  value : SchemaBinaryValue,
  positional : Bool,
) -> Result[Unit, String] {
  match (layout, value) {
    (Null, Null) => Ok(())
    (Undefined, Undefined) | (Undefined, Null) => Ok(())
    (Bool, Bool(b)) => {
      arr.push(if b { b'\x01' } else { b'\x00' })
      Ok(())
    }
    (LiteralTrue, Bool(true)) => {
      arr.push(b'\x01')
      Ok(())
    }
    (Literal(leaf, lits), value) => {
      if !schema_binary_lit_allows(lits, value) {
        return Err("literal not allowed")
      }
      schema_binary_encode_value_mode(arr, leaf, value, positional)
    }
    (Never, _) => Err("Expected never")
    (Json, Json(text)) => {
      schema_binary_append_bytes(arr, @utf8.encode(text))
      Ok(())
    }
    (Json, Str(text)) => {
      schema_binary_append_bytes(arr, @utf8.encode(text))
      Ok(())
    }
    (Exit(success, _, _), ExitOk(v)) => {
      arr.push(b'\x00')
      schema_binary_encode_value_mode(arr, success, v, positional)
    }
    (Exit(_, error, defect), ExitErr(reasons)) => {
      arr.push(b'\x01')
      schema_binary_encode_cause(arr, error, defect, reasons, positional)
    }
    (Int, Int(n)) => {
      transport_push_number_varint(arr, n)
      Ok(())
    }
    (Str, Str(s)) => {
      schema_binary_append_bytes(arr, @utf8.encode(s))
      Ok(())
    }
    (Bytes, Bytes(b)) => {
      schema_binary_append_bytes(arr, b)
      Ok(())
    }
    (Number, Num(n)) => schema_binary_encode_number(arr, n)
    (Number, Int(n)) => {
      transport_push_number_varint(arr, n)
      Ok(())
    }
    (Array(elem), Arr(items)) =>
      schema_binary_encode_array(arr, elem, items, positional)
    (Tuple(elems), Arr(items)) =>
      schema_binary_encode_tuple(arr, elems, items, positional)
    (Struct(fields), Rec(pairs)) =>
      schema_binary_encode_struct(arr, fields, pairs, positional)
    (Union(members), Variant(index, payload)) =>
      schema_binary_encode_union(arr, members, index, payload, positional)
    (TaggedUnion(variants), Tagged(tag, pairs)) =>
      schema_binary_encode_tagged_union(arr, variants, tag, pairs, positional)
    (TaggedUnion(variants), Rec(pairs)) =>
      schema_binary_encode_tagged_union_from_rec(
        arr, variants, pairs, positional,
      )
    _ => Err("layout/value mismatch")
  }
}

///|
/// Encode one fingerprint frame: `uvarint(len) 0x21 fingerprint[8] body`.
pub fn schema_binary_encode_layout_fp(
  layout : SchemaBinaryLayout,
  value : SchemaBinaryValue,
) -> Result[Bytes, String] {
  let fp = schema_binary_layout_fingerprint(layout)
  let body : Array[Byte] = []
  body.push(schema_binary_envelope_fp)
  schema_binary_append_bytes(body, fp)
  match schema_binary_encode_value_mode(body, layout, value, true) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let out : Array[Byte] = []
  transport_push_uvarint(out, body.length())
  let mut i = 0
  while i < body.length() {
    out.push(body[i])
    i = i + 1
  }
  Ok(Bytes::from_array(out[:]))
}
