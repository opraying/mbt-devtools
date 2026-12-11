///|
/// Effect layout fingerprint (FNV-64 of structure bytes) for the Memory subset.
pub fn schema_binary_layout_fingerprint(layout : SchemaBinaryLayout) -> Bytes {
  schema_binary_layout_fnv64(layout).to_le_bytes()
}

///|
fn schema_binary_layout_fnv64(layout : SchemaBinaryLayout) -> UInt64 {
  let out : Array[Byte] = []
  schema_binary_push_structure(out, layout)
  transport_fnv64(out)
}

///|
fn schema_binary_push_structure(
  out : Array[Byte],
  layout : SchemaBinaryLayout,
) -> Unit {
  match layout {
    Bool => out.push(fp_tag_bool.to_byte())
    Null => out.push(fp_tag_null.to_byte())
    Undefined => out.push(fp_tag_undefined.to_byte())
    Number => out.push(fp_tag_number.to_byte())
    Int => out.push(fp_tag_int.to_byte())
    Str => out.push(fp_tag_string.to_byte())
    Bytes => out.push(fp_tag_bytes.to_byte())
    LiteralTrue => {
      // Effect Literal(Bool, [true]): tag 25 + Bool structure + sorted lits.
      out.push(fp_tag_literal.to_byte())
      out.push(fp_tag_bool.to_byte())
      transport_push_uvarint(out, 1)
      out.push(b'\x03') // bool literal kind
      let text = @utf8.encode("true")
      transport_push_uvarint(out, text.length())
      schema_binary_append_bytes(out, text)
    }
    Array(elem) => {
      out.push(fp_tag_array.to_byte())
      // elements.length = 0; rest = [elem]
      transport_push_uvarint(out, 0)
      transport_push_uvarint(out, 1)
      transport_push_u64_le(out, schema_binary_layout_fnv64(elem))
    }
    Tuple(elems) => {
      out.push(fp_tag_array.to_byte())
      transport_push_uvarint(out, elems.length())
      let mut i = 0
      while i < elems.length() {
        out.push(b'\x00') // required element
        transport_push_u64_le(out, schema_binary_layout_fnv64(elems[i]))
        i = i + 1
      }
      transport_push_uvarint(out, 0) // no rest
    }
    Struct(fields) => {
      out.push(fp_tag_struct.to_byte())
      transport_push_uvarint(out, fields.length())
      let order = schema_binary_sorted_field_indices(fields)
      let mut i = 0
      while i < order.length() {
        let field = fields[order[i]]
        transport_push_u32_le_u(out, field.id)
        out.push(if field.optional { b'\x01' } else { b'\x00' })
        transport_push_u64_le(out, schema_binary_layout_fnv64(field.layout))
        i = i + 1
      }
      transport_push_uvarint(out, 0) // no index signatures
    }
    Union(members) => {
      out.push(fp_tag_union.to_byte())
      transport_push_uvarint(out, members.length())
      let mut i = 0
      while i < members.length() {
        out.push(b'\x00') // non-variant member
        transport_push_u64_le(out, schema_binary_layout_fnv64(members[i]))
        i = i + 1
      }
    }
    TaggedUnion(variants) => {
      out.push(fp_tag_union.to_byte())
      transport_push_uvarint(out, variants.length())
      let order = schema_binary_tagged_sorted_indices(variants)
      let mut i = 0
      while i < order.length() {
        let v = variants[order[i]]
        // Effect: variant flag 1 + reserved 0 + u32le tag.
        out.push(b'\x01')
        out.push(b'\x00')
        transport_push_u32_le_u(out, v.tag)
        transport_push_u64_le(out, schema_binary_layout_fnv64(Struct(v.fields)))
        i = i + 1
      }
    }
    Never => out.push(fp_tag_never.to_byte())
    Json => out.push(fp_tag_json.to_byte())
    Exit(success, error, defect) => {
      out.push(fp_tag_exit.to_byte())
      transport_push_u64_le(out, schema_binary_layout_fnv64(success))
      transport_push_u64_le(out, schema_binary_layout_fnv64(error))
      transport_push_u64_le(out, schema_binary_layout_fnv64(defect))
    }
    Literal(leaf, values) => {
      // LiteralTrue is fingerprint-equivalent to Literal(Bool, [true]).
      out.push(fp_tag_literal.to_byte())
      schema_binary_push_structure(out, leaf)
      transport_push_uvarint(out, values.length())
      let order = schema_binary_sorted_lit_indices(values)
      let mut i = 0
      while i < order.length() {
        schema_binary_push_lit(out, values[order[i]])
        i = i + 1
      }
    }
  }
}

///|

///|
/// Literal kind code: string=1, number=2, bool=3 (Effect `literalKindCode`).
fn schema_binary_lit_kind(lit : SchemaBinarySentinelLit) -> Byte {
  match lit {
    Str(_) => b'\x01'
    Int(_) => b'\x02'
    Bool(_) => b'\x03'
  }
}

///|
fn schema_binary_lit_text(lit : SchemaBinarySentinelLit) -> String {
  match lit {
    Str(s) => s
    Int(n) => "\{n}"
    Bool(b) => if b { "true" } else { "false" }
  }
}

///|
fn schema_binary_lit_cmp(
  a : SchemaBinarySentinelLit,
  b : SchemaBinarySentinelLit,
) -> Int32 {
  let ta = schema_binary_lit_text(a)
  let tb = schema_binary_lit_text(b)
  if ta < tb {
    -1
  } else if ta > tb {
    1
  } else {
    schema_binary_lit_kind(a).to_int() - schema_binary_lit_kind(b).to_int()
  }
}

///|
fn schema_binary_sorted_lit_indices(
  values : Array[SchemaBinarySentinelLit],
) -> Array[Int32] {
  let idxs : Array[Int32] = []
  let mut i = 0
  while i < values.length() {
    idxs.push(i)
    i = i + 1
  }
  let mut a = 1
  while a < idxs.length() {
    let mut b = a
    while b > 0 {
      if schema_binary_lit_cmp(values[idxs[b - 1]], values[idxs[b]]) <= 0 {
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
fn schema_binary_push_lit(
  out : Array[Byte],
  lit : SchemaBinarySentinelLit,
) -> Unit {
  out.push(schema_binary_lit_kind(lit))
  let text = @utf8.encode(schema_binary_lit_text(lit))
  transport_push_uvarint(out, text.length())
  schema_binary_append_bytes(out, text)
}

///|
fn schema_binary_lit_allows(
  lits : Array[SchemaBinarySentinelLit],
  value : SchemaBinaryValue,
) -> Bool {
  let mut i = 0
  while i < lits.length() {
    let ok = match (lits[i], value) {
      (Str(a), Str(b)) => a == b
      (Int(a), Int(b)) => a == b
      (Bool(a), Bool(b)) => a == b
      _ => false
    }
    if ok {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn schema_binary_encode_cause(
  arr : Array[Byte],
  error : SchemaBinaryLayout,
  defect : SchemaBinaryLayout,
  reasons : Array[SchemaBinaryCauseReason],
  positional : Bool,
) -> Result[Unit, String] {
  transport_push_uvarint(arr, reasons.length())
  let mut i = 0
  while i < reasons.length() {
    let inner : Array[Byte] = []
    match reasons[i] {
      Fail(v) => {
        inner.push(b'\x00')
        match schema_binary_encode_value_mode(inner, error, v, positional) {
          Err(e) => return Err(e)
          Ok(_) => ()
        }
      }
      Die(v) => {
        inner.push(b'\x01')
        match schema_binary_encode_value_mode(inner, defect, v, positional) {
          Err(e) => return Err(e)
          Ok(_) => ()
        }
      }
      Interrupt => inner.push(b'\x02')
      InterruptFiber(fiber) => {
        inner.push(b'\x03')
        transport_push_f64(inner, fiber)
      }
    }
    transport_push_uvarint(arr, inner.length())
    schema_binary_append_bytes(arr, Bytes::from_array(inner[:]))
    i = i + 1
  }
  Ok(())
}

///|
fn schema_binary_decode_exit(
  success : SchemaBinaryLayout,
  error : SchemaBinaryLayout,
  defect : SchemaBinaryLayout,
  bytes : Bytes,
  start : Int32,
  end : Int32,
  consume_all : Bool,
  positional : Bool,
) -> Result[(SchemaBinaryValue, Int32), String] {
  if end - start < 1 {
    return Err("Expected bool")
  }
  let tag = bytes[start]
  if tag == b'\x00' {
    match
      schema_binary_decode_value_mode(
        success,
        bytes,
        start + 1,
        end,
        consume_all,
        positional,
      ) {
      Err(e) => Err(e)
      Ok((v, pos)) => Ok((ExitOk(v), pos))
    }
  } else if tag == b'\x01' {
    match
      schema_binary_decode_cause(
        error,
        defect,
        bytes,
        start + 1,
        end,
        consume_all,
        positional,
      ) {
      Err(e) => Err(e)
      Ok((reasons, pos)) => Ok((ExitErr(reasons), pos))
    }
  } else {
    Err("Expected bool")
  }
}

///|
fn schema_binary_decode_cause(
  error : SchemaBinaryLayout,
  defect : SchemaBinaryLayout,
  bytes : Bytes,
  start : Int32,
  end : Int32,
  consume_all : Bool,
  positional : Bool,
) -> Result[(Array[SchemaBinaryCauseReason], Int32), String] {
  match transport_read_uvarint(bytes, start) {
    None => Err("Expected cause count")
    Some((count, consumed)) => {
      if count < 0 {
        return Err("Expected cause count")
      }
      let mut pos = start + consumed
      let reasons : Array[SchemaBinaryCauseReason] = []
      let mut i = 0
      while i < count {
        match transport_read_uvarint(bytes, pos) {
          None => return Err("Expected sized length")
          Some((size, size_n)) => {
            let size_pos = pos + size_n
            let size_end = size_pos + size
            if size < 0 || size_end > end || size_pos >= size_end {
              return Err("Expected sized length")
            }
            let tag = bytes[size_pos]
            if tag == b'\x00' {
              match
                schema_binary_decode_value_mode(
                  error,
                  bytes,
                  size_pos + 1,
                  size_end,
                  true,
                  positional,
                ) {
                Err(e) => return Err(e)
                Ok((v, _)) => reasons.push(Fail(v))
              }
            } else if tag == b'\x01' {
              match
                schema_binary_decode_value_mode(
                  defect,
                  bytes,
                  size_pos + 1,
                  size_end,
                  true,
                  positional,
                ) {
                Err(e) => return Err(e)
                Ok((v, _)) => reasons.push(Die(v))
              }
            } else if tag == b'\x02' {
              if size != 1 {
                return Err("Expected empty")
              }
              reasons.push(Interrupt)
            } else if tag == b'\x03' {
              if size != 9 {
                return Err("Expected f64")
              }
              match transport_read_f64(bytes, size_pos + 1) {
                None => return Err("Expected f64")
                Some(fiber) => reasons.push(InterruptFiber(fiber))
              }
            } else {
              // Unknown cause tags are skipped (Effect decoder drops them).
              ()
            }
            pos = size_end
          }
        }
        i = i + 1
      }
      if consume_all && pos != end {
        return Err("Expected no leftover bytes")
      }
      Ok((reasons, pos))
    }
  }
}

///|
fn schema_binary_decode_literal(
  leaf : SchemaBinaryLayout,
  lits : Array[SchemaBinarySentinelLit],
  bytes : Bytes,
  start : Int32,
  end : Int32,
  consume_all : Bool,
  positional : Bool,
) -> Result[(SchemaBinaryValue, Int32), String] {
  match
    schema_binary_decode_value_mode(
      leaf, bytes, start, end, consume_all, positional,
    ) {
    Err(e) => Err(e)
    Ok((v, pos)) =>
      if schema_binary_lit_allows(lits, v) {
        Ok((v, pos))
      } else {
        Err("Expected a literal")
      }
  }
}
