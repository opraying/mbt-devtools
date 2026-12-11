///|
/// Split a full frame into (envelope, fp_start?, body_start, body_end).
/// Evolution: `0x20` then body. Fingerprint: `0x21` + 8-byte hash then body.
fn schema_binary_frame_parts(
  bytes : Bytes,
) -> Result[(Byte, Int32, Int32, Int32), String] {
  match transport_read_uvarint(bytes, 0) {
    None => Err("Expected uvarint")
    Some((payload_len, header)) => {
      if payload_len == 0 {
        return Err("Expected nonzero frame length")
      }
      let total = header + payload_len
      if bytes.length() != total {
        return Err("Expected no leftover bytes")
      }
      if header >= bytes.length() {
        return Err("Expected version 2 envelope")
      }
      let envelope = bytes[header]
      if envelope == schema_binary_envelope {
        let body_start = header + 1
        let body_end = header + payload_len
        if body_end < body_start {
          return Err("Expected envelope body")
        }
        Ok((envelope, -1, body_start, body_end))
      } else if envelope == schema_binary_envelope_fp {
        if payload_len < 9 {
          return Err("Expected fingerprint")
        }
        let fp_start = header + 1
        let body_start = header + 1 + 8
        let body_end = header + payload_len
        if body_end < body_start {
          return Err("Expected envelope body")
        }
        Ok((envelope, fp_start, body_start, body_end))
      } else {
        Err("Expected version 2 envelope")
      }
    }
  }
}

///|
/// Split a full evolution frame into (body_start, body_end) after the `0x20`
/// envelope; errors on short / leftover / wrong envelope.
fn schema_binary_frame_body(bytes : Bytes) -> Result[(Int32, Int32), String] {
  match schema_binary_frame_parts(bytes) {
    Err(e) => Err(e)
    Ok((envelope, _, body_start, body_end)) => {
      if envelope != schema_binary_envelope {
        return Err("Expected version 2 envelope, flags 0")
      }
      Ok((body_start, body_end))
    }
  }
}

///|
/// Decode exactly one fingerprint frame under an explicit layout.
pub fn schema_binary_decode_layout_fp(
  layout : SchemaBinaryLayout,
  bytes : Bytes,
) -> Result[SchemaBinaryValue, String] {
  match schema_binary_frame_parts(bytes) {
    Err(e) => Err(e)
    Ok((envelope, fp_start, body_start, body_end)) => {
      if envelope != schema_binary_envelope_fp {
        return Err("Expected version 2 envelope, flags 1")
      }
      if fp_start < 0 {
        return Err("Expected fingerprint")
      }
      let expected = schema_binary_layout_fingerprint(layout)
      let got = transport_bytes_slice(bytes, fp_start, fp_start + 8)
      if !transport_bytes_eq(got, expected) {
        return Err(
          "fingerprint mismatch got=\{transport_hex(got)} want=\{transport_hex(expected)}",
        )
      }
      match layout {
        Struct(fields) =>
          match
            schema_binary_decode_struct(
              fields, bytes, body_start, body_end, true, true,
            ) {
            Err(e) => Err(e)
            Ok((value, _)) => Ok(value)
          }
        Union(members) =>
          match
            schema_binary_decode_union(
              members, bytes, body_start, body_end, true, true,
            ) {
            Err(e) => Err(e)
            Ok((value, _)) => Ok(value)
          }
        TaggedUnion(variants) =>
          match
            schema_binary_decode_tagged_union(
              variants, bytes, body_start, body_end, true, true,
            ) {
            Err(e) => Err(e)
            Ok((value, _)) => Ok(value)
          }
        Exit(_, _, _)
        | Never
        | Json
        | Literal(_, _)
        | LiteralTrue
        | Array(_)
        | Tuple(_)
        | Null
        | Undefined
        | Bool
        | Str
        | Int
        | Bytes
        | Number =>
          match
            schema_binary_decode_value_mode(
              layout, bytes, body_start, body_end, true, true,
            ) {
            Err(e) => Err(e)
            Ok((value, _)) => Ok(value)
          }
      }
    }
  }
}

///|
/// Decode `layout` from `bytes[start:end)` (exclusive end). Returns
/// (value, new_pos) or Err. When `consume_all` is set, requires `pos == end`.
fn schema_binary_decode_value(
  layout : SchemaBinaryLayout,
  bytes : Bytes,
  start : Int32,
  end : Int32,
  consume_all : Bool,
) -> Result[(SchemaBinaryValue, Int32), String] {
  schema_binary_decode_value_mode(layout, bytes, start, end, consume_all, false)
}

///|
fn schema_binary_decode_tuple(
  elems : Array[SchemaBinaryLayout],
  bytes : Bytes,
  start : Int32,
  end : Int32,
  consume_all : Bool,
  positional : Bool,
) -> Result[(SchemaBinaryValue, Int32), String] {
  let items : Array[SchemaBinaryValue] = []
  let mut pos = start
  let mut i = 0
  while i < elems.length() {
    if schema_binary_layout_inline(elems[i]) {
      match
        schema_binary_decode_value_mode(
          elems[i],
          bytes,
          pos,
          end,
          false,
          positional,
        ) {
        Err(e) => return Err(e)
        Ok((v, next)) => {
          items.push(v)
          pos = next
        }
      }
    } else {
      match transport_read_uvarint(bytes, pos) {
        None => return Err("Expected sized length")
        Some((size, size_n)) => {
          let size_pos = pos + size_n
          let size_end = size_pos + size
          if size < 0 || size_end > end {
            return Err("Expected sized length")
          }
          match
            schema_binary_decode_value_mode(
              elems[i],
              bytes,
              size_pos,
              size_end,
              true,
              positional,
            ) {
            Err(e) => return Err(e)
            Ok((v, _)) => {
              items.push(v)
              pos = size_end
            }
          }
        }
      }
    }
    i = i + 1
  }
  if consume_all && pos != end {
    return Err("Expected no leftover bytes")
  }
  Ok((Arr(items), pos))
}

///|
/// Decode under evolution (`positional=false`) or fingerprint positional mode.
fn schema_binary_decode_value_mode(
  layout : SchemaBinaryLayout,
  bytes : Bytes,
  start : Int32,
  end : Int32,
  consume_all : Bool,
  positional : Bool,
) -> Result[(SchemaBinaryValue, Int32), String] {
  if start < 0 || end > bytes.length() || start > end {
    return Err("Expected bounds")
  }
  match layout {
    Null => {
      if consume_all && start != end {
        return Err("Expected empty")
      }
      Ok((Null, start))
    }
    Undefined => {
      if consume_all && start != end {
        return Err("Expected empty")
      }
      Ok((Undefined, start))
    }
    Bool => {
      if end - start < 1 {
        return Err("Expected bool")
      }
      if consume_all && end - start != 1 {
        return Err("Expected bool")
      }
      let b = bytes[start]
      if b == b'\x00' {
        Ok((Bool(false), start + 1))
      } else if b == b'\x01' {
        Ok((Bool(true), start + 1))
      } else {
        Err("Expected bool")
      }
    }
    LiteralTrue => {
      if end - start < 1 {
        return Err("Expected literal true")
      }
      if consume_all && end - start != 1 {
        return Err("Expected literal true")
      }
      if bytes[start] != b'\x01' {
        return Err("Expected literal true")
      }
      Ok((Bool(true), start + 1))
    }
    Int =>
      match transport_read_number_varint(bytes, start) {
        None => Err("Expected integer")
        Some((n, consumed)) => {
          let pos = start + consumed
          if pos > end {
            return Err("Expected integer")
          }
          if consume_all && pos != end {
            return Err("Expected no leftover bytes")
          }
          Ok((Int(n), pos))
        }
      }
    Str => {
      let raw = transport_bytes_slice(bytes, start, end)
      Ok((Str(@utf8.decode_lossy(raw)), end))
    }
    Bytes => {
      let raw = transport_bytes_slice(bytes, start, end)
      Ok((Bytes(raw), end))
    }
    Array(elem) =>
      match transport_read_uvarint(bytes, start) {
        None => Err("Expected array count")
        Some((count, consumed)) => {
          if count < 0 {
            return Err("Expected array count")
          }
          let mut pos = start + consumed
          if pos > end {
            return Err("Expected array count")
          }
          let items : Array[SchemaBinaryValue] = []
          let inline = schema_binary_layout_inline(elem)
          let mut i = 0
          while i < count {
            if inline {
              match
                schema_binary_decode_value_mode(
                  elem, bytes, pos, end, false, positional,
                ) {
                Err(e) => return Err(e)
                Ok((v, next)) => {
                  items.push(v)
                  pos = next
                }
              }
            } else {
              match transport_read_uvarint(bytes, pos) {
                None => return Err("Expected sized length")
                Some((size, size_n)) => {
                  let size_pos = pos + size_n
                  let size_end = size_pos + size
                  if size < 0 || size_end > end {
                    return Err("Expected sized length")
                  }
                  match
                    schema_binary_decode_value_mode(
                      elem, bytes, size_pos, size_end, true, positional,
                    ) {
                    Err(e) => return Err(e)
                    Ok((v, _)) => {
                      items.push(v)
                      pos = size_end
                    }
                  }
                }
              }
            }
            i = i + 1
          }
          if consume_all && pos != end {
            return Err("Expected no leftover bytes")
          }
          Ok((Arr(items), pos))
        }
      }
    Tuple(elems) =>
      schema_binary_decode_tuple(
        elems, bytes, start, end, consume_all, positional,
      )
    Number => schema_binary_decode_number(bytes, start, end, consume_all)
    Struct(fields) =>
      schema_binary_decode_struct(
        fields, bytes, start, end, consume_all, positional,
      )
    Union(members) =>
      schema_binary_decode_union(
        members, bytes, start, end, consume_all, positional,
      )
    TaggedUnion(variants) =>
      schema_binary_decode_tagged_union(
        variants, bytes, start, end, consume_all, positional,
      )
    Never => Err("Expected never")
    Json => {
      let raw = transport_bytes_slice(bytes, start, end)
      Ok((Json(@utf8.decode_lossy(raw)), end))
    }
    Exit(success, error, defect) =>
      schema_binary_decode_exit(
        success, error, defect, bytes, start, end, consume_all, positional,
      )
    Literal(leaf, lits) =>
      schema_binary_decode_literal(
        leaf, lits, bytes, start, end, consume_all, positional,
      )
  }
}

///|
fn schema_binary_decode_number(
  bytes : Bytes,
  start : Int32,
  end : Int32,
  consume_all : Bool,
) -> Result[(SchemaBinaryValue, Int32), String] {
  let len = end - start
  if len == 8 {
    match transport_read_f64(bytes, start) {
      None => Err("Expected f64")
      Some(n) => {
        if consume_all && start + 8 != end {
          return Err("Expected no leftover bytes")
        }
        Ok((Num(n), start + 8))
      }
    }
  } else if len == 0 || len > number_varint_max_bytes {
    Err("Expected f64")
  } else {
    match transport_read_number_varint(bytes, start) {
      None => Err("Expected number")
      Some((mantissa, consumed)) => {
        let pos = start + consumed
        if pos > end {
          return Err("Expected number")
        }
        if pos == end {
          if consume_all && pos != end {
            return Err("Expected no leftover bytes")
          }
          Ok((Num(mantissa.to_double()), pos))
        } else {
          if end - pos < 1 {
            return Err("Expected decimal")
          }
          let scale = bytes[pos].to_int()
          let next = pos + 1
          if next != end || scale == 0 || scale > decimal_scale_max {
            return Err("Expected decimal")
          }
          if consume_all && next != end {
            return Err("Expected no leftover bytes")
          }
          Ok((Num(mantissa.to_double() / transport_pow10(scale)), next))
        }
      }
    }
  }
}

///|
fn schema_binary_find_field(
  fields : Array[SchemaBinaryField],
  id : UInt32,
) -> SchemaBinaryField? {
  let mut i = 0
  while i < fields.length() {
    if fields[i].id == id {
      return Some(fields[i])
    }
    i = i + 1
  }
  None
}

///|
fn schema_binary_decode_struct(
  fields : Array[SchemaBinaryField],
  bytes : Bytes,
  start : Int32,
  end : Int32,
  consume_all : Bool,
  positional : Bool,
) -> Result[(SchemaBinaryValue, Int32), String] {
  if positional {
    let mut optional_count = 0
    let mut i = 0
    while i < fields.length() {
      if fields[i].optional {
        optional_count = optional_count + 1
      }
      i = i + 1
    }
    let bitmap_bytes = (optional_count + 7) >> 3
    if start + bitmap_bytes > end {
      return Err("Expected presence bitmap")
    }
    let mut pos = start + bitmap_bytes
    let pairs : Array[(UInt32, SchemaBinaryValue)] = []
    let mut optional_index = 0
    i = 0
    while i < fields.length() {
      let field = fields[i]
      let present = if field.optional {
        let byte_i = optional_index >> 3
        let bit = 1 << optional_index.land(7)
        optional_index = optional_index + 1
        bytes[start + byte_i].to_int().land(bit) != 0
      } else {
        true
      }
      if present {
        if schema_binary_layout_inline(field.layout) {
          match
            schema_binary_decode_value_mode(
              field.layout,
              bytes,
              pos,
              end,
              false,
              true,
            ) {
            Err(e) => return Err(e)
            Ok((v, next)) => {
              pairs.push((field.id, v))
              pos = next
            }
          }
        } else {
          match transport_read_uvarint(bytes, pos) {
            None => return Err("Expected sized length")
            Some((size, size_n)) => {
              let size_pos = pos + size_n
              let size_end = size_pos + size
              if size < 0 || size_end > end {
                return Err("Expected sized length")
              }
              match
                schema_binary_decode_value_mode(
                  field.layout,
                  bytes,
                  size_pos,
                  size_end,
                  true,
                  true,
                ) {
                Err(e) => return Err(e)
                Ok((v, _)) => {
                  pairs.push((field.id, v))
                  pos = size_end
                }
              }
            }
          }
        }
      }
      i = i + 1
    }
    if consume_all && pos != end {
      return Err("Expected no leftover bytes")
    }
    Ok((Rec(pairs), pos))
  } else {
    let mut pos = start
    let pairs : Array[(UInt32, SchemaBinaryValue)] = []
    while pos < end {
      match transport_read_uvarint64(bytes, pos) {
        None => return Err("Expected field tag")
        Some((code, n)) => {
          pos = pos + n
          let id = (code / 8UL).to_uint()
          let kind = (code - id.to_uint64() * 8UL).to_int()
          match schema_binary_find_field(fields, id) {
            None => return Err("unknown field id \{id}")
            Some(field) =>
              if kind == field_wire_false {
                match field.layout {
                  Literal(_, lits) =>
                    if !schema_binary_lit_allows(lits, Bool(false)) {
                      return Err("Expected a literal")
                    }
                  _ => ()
                }
                pairs.push((id, Bool(false)))
              } else if kind == field_wire_true {
                match field.layout {
                  Literal(_, lits) =>
                    if !schema_binary_lit_allows(lits, Bool(true)) {
                      return Err("Expected a literal")
                    }
                  _ => ()
                }
                pairs.push((id, Bool(true)))
              } else if kind == field_wire_varint {
                match transport_read_number_varint(bytes, pos) {
                  None => return Err("Expected varint field")
                  Some((v, consumed)) => {
                    pos = pos + consumed
                    match field.layout {
                      Int => pairs.push((id, Int(v)))
                      Number => pairs.push((id, Num(v.to_double())))
                      _ => pairs.push((id, Int(v)))
                    }
                  }
                }
              } else if kind == field_wire_fixed64 {
                match transport_read_f64(bytes, pos) {
                  None => return Err("Expected fixed64 field")
                  Some(v) => {
                    pos = pos + 8
                    pairs.push((id, Num(v)))
                  }
                }
              } else if kind == field_wire_decimal {
                match transport_read_number_varint(bytes, pos) {
                  None => return Err("Expected decimal mantissa")
                  Some((mantissa, consumed)) => {
                    pos = pos + consumed
                    match transport_read_uvarint(bytes, pos) {
                      None => return Err("Expected decimal scale")
                      Some((scale, sn)) => {
                        pos = pos + sn
                        if scale == 0 || scale > decimal_scale_max {
                          return Err("Expected decimal scale")
                        }
                        pairs.push(
                          (
                            id,
                            Num(mantissa.to_double() / transport_pow10(scale)),
                          ),
                        )
                      }
                    }
                  }
                }
              } else if kind == field_wire_sized {
                match transport_read_uvarint(bytes, pos) {
                  None => return Err("Expected sized length")
                  Some((size, size_n)) => {
                    let size_pos = pos + size_n
                    let size_end = size_pos + size
                    if size < 0 || size_end > end {
                      return Err("Expected sized length")
                    }
                    match
                      schema_binary_decode_value(
                        field.layout,
                        bytes,
                        size_pos,
                        size_end,
                        true,
                      ) {
                      Err(e) => return Err(e)
                      Ok((v, _)) => {
                        pairs.push((id, v))
                        pos = size_end
                      }
                    }
                  }
                }
              } else {
                return Err("unsupported field wire kind \{kind}")
              }
          }
        }
      }
    }
    if consume_all && pos != end {
      return Err("Expected no leftover bytes")
    }
    Ok((Rec(pairs), pos))
  }
}

///|
fn schema_binary_decode_union(
  members : Array[SchemaBinaryLayout],
  bytes : Bytes,
  start : Int32,
  end : Int32,
  consume_all : Bool,
  positional : Bool,
) -> Result[(SchemaBinaryValue, Int32), String] {
  if positional {
    match transport_read_uvarint(bytes, start) {
      None => Err("Expected union index")
      Some((index, n)) => {
        if index < 0 || index >= members.length() {
          return Err("union index out of range")
        }
        let pos = start + n
        match
          schema_binary_decode_value_mode(
            members[index],
            bytes,
            pos,
            end,
            consume_all,
            true,
          ) {
          Err(e) => Err(e)
          Ok((v, next)) => Ok((Variant(index, v), next))
        }
      }
    }
  } else {
    if end - start < 1 {
      return Err("Expected union kind")
    }
    let kind = bytes[start].to_int()
    let pos = start + 1
    let mut i = 0
    while i < members.length() {
      match schema_binary_union_kind(members[i]) {
        Ok(k) =>
          if k == kind {
            match
              schema_binary_decode_value_mode(
                members[i],
                bytes,
                pos,
                end,
                consume_all,
                false,
              ) {
              Err(e) => return Err(e)
              Ok((v, next)) => return Ok((Variant(i, v), next))
            }
          }
        Err(_) => ()
      }
      i = i + 1
    }
    Err("unknown union kind \{kind}")
  }
}

///|
fn schema_binary_decode_tagged_union(
  variants : Array[SchemaBinaryTaggedVariant],
  bytes : Bytes,
  start : Int32,
  end : Int32,
  consume_all : Bool,
  positional : Bool,
) -> Result[(SchemaBinaryValue, Int32), String] {
  if positional {
    match transport_read_uvarint(bytes, start) {
      None => Err("Expected tagged union index")
      Some((index, n)) => {
        let order = schema_binary_tagged_sorted_indices(variants)
        if index < 0 || index >= order.length() {
          return Err("tagged union index out of range")
        }
        let variant = variants[order[index]]
        let pos = start + n
        match
          schema_binary_decode_struct(
            variant.fields,
            bytes,
            pos,
            end,
            consume_all,
            true,
          ) {
          Err(e) => Err(e)
          Ok((Rec(pairs), next)) => {
            let injected = schema_binary_inject_sentinels(variant, pairs)
            Ok((Tagged(variant.tag, injected), next))
          }
          Ok(_) => Err("tagged union payload")
        }
      }
    }
  } else {
    if end - start < 1 {
      return Err("Expected tagged union kind")
    }
    let kind = bytes[start].to_int()
    if kind != union_kind_variant {
      return Err("expected K.variant got \{kind}")
    }
    match transport_read_u32_le(bytes, start + 1) {
      None => Err("Expected variant tag")
      Some(tag) =>
        match schema_binary_find_tagged(variants, tag) {
          None => Err("unknown variant tag \{tag}")
          Some(variant) => {
            let pos = start + 1 + 4
            match
              schema_binary_decode_struct(
                variant.fields,
                bytes,
                pos,
                end,
                consume_all,
                false,
              ) {
              Err(e) => Err(e)
              Ok((Rec(pairs), next)) => {
                let injected = schema_binary_inject_sentinels(variant, pairs)
                Ok((Tagged(tag, injected), next))
              }
              Ok(_) => Err("tagged union payload")
            }
          }
        }
    }
  }
}

///|
/// Decode exactly one evolution frame under an explicit layout.
pub fn schema_binary_decode_layout(
  layout : SchemaBinaryLayout,
  bytes : Bytes,
) -> Result[SchemaBinaryValue, String] {
  match schema_binary_frame_body(bytes) {
    Err(e) => Err(e)
    Ok((body_start, body_end)) =>
      match
        schema_binary_decode_value(layout, bytes, body_start, body_end, true) {
        Err(e) => Err(e)
        Ok((value, _)) => Ok(value)
      }
  }
}

///|
/// Decode exactly one evolution frame without a layout table. Heuristic covers
/// Null / Bool / String only (Int(0) ≡ Bool(false) ≡ empty Array on the wire).
pub fn schema_binary_decode_evolution(
  bytes : Bytes,
) -> Result[SchemaBinaryValue, String] {
  match schema_binary_frame_body(bytes) {
    Err(e) => Err(e)
    Ok((body_start, body_end)) => {
      let body_len = body_end - body_start
      if body_len == 0 {
        return Ok(Null)
      }
      if body_len == 1 {
        let b = bytes[body_start]
        if b == b'\x00' {
          return Ok(Bool(false))
        }
        if b == b'\x01' {
          return Ok(Bool(true))
        }
        // Single non-bool byte → treat as 1-char string (UTF-8).
        return Ok(
          Str(
            @utf8.decode_lossy(
              transport_bytes_slice(bytes, body_start, body_start + 1),
            ),
          ),
        )
      }
      Ok(
        Str(
          @utf8.decode_lossy(transport_bytes_slice(bytes, body_start, body_end)),
        ),
      )
    }
  }
}
