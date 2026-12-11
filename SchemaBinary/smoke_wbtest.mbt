///|
/// Structural Eq for smoke (Bytes has no derived Eq on the value enum).
fn schema_binary_value_eq(a : SchemaBinaryValue, b : SchemaBinaryValue) -> Bool {
  match (a, b) {
    (Null, Null) => true
    (Undefined, Undefined) => true
    (Bool(x), Bool(y)) => x == y
    (Str(x), Str(y)) => x == y
    (Int(x), Int(y)) => x == y
    (Bytes(x), Bytes(y)) => transport_bytes_eq(x, y)
    (Arr(xs), Arr(ys)) => {
      if xs.length() != ys.length() {
        return false
      }
      let mut i = 0
      while i < xs.length() {
        if !schema_binary_value_eq(xs[i], ys[i]) {
          return false
        }
        i = i + 1
      }
      true
    }
    (Num(x), Num(y)) => x == y
    (Rec(xs), Rec(ys)) => {
      if xs.length() != ys.length() {
        return false
      }
      let mut i = 0
      while i < xs.length() {
        let (xid, xv) = xs[i]
        let (yid, yv) = ys[i]
        if xid != yid || !schema_binary_value_eq(xv, yv) {
          return false
        }
        i = i + 1
      }
      true
    }
    (Variant(xi, xv), Variant(yi, yv)) =>
      xi == yi && schema_binary_value_eq(xv, yv)
    (Tagged(xt, xs), Tagged(yt, ys)) =>
      if xt != yt || xs.length() != ys.length() {
        false
      } else {
        let mut i = 0
        while i < xs.length() {
          let (xid, xv) = xs[i]
          let (yid, yv) = ys[i]
          if xid != yid || !schema_binary_value_eq(xv, yv) {
            return false
          }
          i = i + 1
        }
        true
      }
    _ => false
  }
}

///|
fn schema_binary_smoke_codec() -> Result[Unit, String] {
  // --- encode / decode (Null / Bool / Str; heuristic decode) ---
  let null_frame = schema_binary_encode_evolution(Null)
  if transport_hex(null_frame) != "0120" {
    return Err("null frame hex \{transport_hex(null_frame)}")
  }
  match schema_binary_decode_evolution(null_frame) {
    Err(e) => return Err("null decode: \{e}")
    Ok(Null) => ()
    Ok(_) => return Err("null decode unexpected")
  }
  let true_frame = schema_binary_encode_evolution(Bool(true))
  if transport_hex(true_frame) != "022001" {
    return Err("bool true hex \{transport_hex(true_frame)}")
  }
  match schema_binary_decode_evolution(true_frame) {
    Err(e) => return Err("bool decode: \{e}")
    Ok(Bool(true)) => ()
    Ok(_) => return Err("bool decode unexpected")
  }
  let false_frame = schema_binary_encode_evolution(Bool(false))
  if transport_hex(false_frame) != "022000" {
    return Err("bool false hex \{transport_hex(false_frame)}")
  }
  let hi_frame = schema_binary_encode_evolution(Str("hi"))
  // uvarint(3) 0x20 'h' 'i' → 03 20 68 69
  if transport_hex(hi_frame) != "03206869" {
    return Err("string frame hex \{transport_hex(hi_frame)}")
  }
  match schema_binary_decode_evolution(hi_frame) {
    Err(e) => return Err("string decode: \{e}")
    Ok(Str(s)) => if s != "hi" { return Err("string mismatch \{s}") }
    Ok(_) => return Err("string decode unexpected")
  }
  // re-encode round-trip
  let again = schema_binary_encode_evolution(Str("hi"))
  if !transport_bytes_eq(again, hi_frame) {
    return Err("re-encode mismatch")
  }

  // --- layout-driven Int / Bytes / Array (Effect numberVarint + sized slots) ---
  let int42_frame = match schema_binary_encode_layout(Int, Int(42)) {
    Err(e) => return Err("int encode: \{e}")
    Ok(b) => b
  }
  // numberVarint(42) = 84 = 0x54 → 02 20 54
  if transport_hex(int42_frame) != "022054" {
    return Err("int42 hex \{transport_hex(int42_frame)}")
  }
  match schema_binary_decode_layout(Int, int42_frame) {
    Err(e) => return Err("int42 decode: \{e}")
    Ok(Int(42)) => ()
    Ok(_) => return Err("int42 decode unexpected")
  }
  let int_neg_frame = match schema_binary_encode_layout(Int, Int(-3)) {
    Err(e) => return Err("int-3 encode: \{e}")
    Ok(b) => b
  }
  // |−3| * 2 + 1 = 7 → 02 20 07
  if transport_hex(int_neg_frame) != "022007" {
    return Err("int-3 hex \{transport_hex(int_neg_frame)}")
  }
  match schema_binary_decode_layout(Int, int_neg_frame) {
    Err(e) => return Err("int-3 decode: \{e}")
    Ok(Int(-3)) => ()
    Ok(_) => return Err("int-3 decode unexpected")
  }
  // Int(0) shares wire with Bool(false); layout selects Int.
  let int0_frame = match schema_binary_encode_layout(Int, Int(0)) {
    Err(e) => return Err("int0 encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(int0_frame) != "022000" {
    return Err("int0 hex \{transport_hex(int0_frame)}")
  }
  match schema_binary_decode_layout(Int, int0_frame) {
    Err(e) => return Err("int0 decode: \{e}")
    Ok(Int(0)) => ()
    Ok(_) => return Err("int0 decode unexpected")
  }
  match schema_binary_decode_layout(Bool, int0_frame) {
    Err(e) => return Err("bool-via-int0 decode: \{e}")
    Ok(Bool(false)) => ()
    Ok(_) => return Err("bool-via-int0 unexpected")
  }

  let dead = Bytes::from_array([b'\xde', b'\xad'][:])
  let bytes_frame = match schema_binary_encode_layout(Bytes, Bytes(dead)) {
    Err(e) => return Err("bytes encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(bytes_frame) != "0320dead" {
    return Err("bytes hex \{transport_hex(bytes_frame)}")
  }
  match schema_binary_decode_layout(Bytes, bytes_frame) {
    Err(e) => return Err("bytes decode: \{e}")
    Ok(Bytes(got)) =>
      if !transport_bytes_eq(got, dead) {
        return Err("bytes mismatch \{transport_hex(got)}")
      }
    Ok(_) => return Err("bytes decode unexpected")
  }

  // Schema.Array(Bool) → count + inline bools
  let arr_bool_layout = Array(Bool)
  let arr_bool_val = Arr([Bool(true), Bool(false)])
  let arr_bool_frame = match
    schema_binary_encode_layout(arr_bool_layout, arr_bool_val) {
    Err(e) => return Err("arrBool encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(arr_bool_frame) != "0420020100" {
    return Err("arrBool hex \{transport_hex(arr_bool_frame)}")
  }
  match schema_binary_decode_layout(arr_bool_layout, arr_bool_frame) {
    Err(e) => return Err("arrBool decode: \{e}")
    Ok(got) =>
      if !schema_binary_value_eq(got, arr_bool_val) {
        return Err("arrBool value mismatch")
      }
  }

  // Schema.Array(Int) → count + self-delimiting numberVarints
  let arr_int_layout = Array(Int)
  let arr_int_val = Arr([Int(1), Int(-1), Int(0)])
  let arr_int_frame = match
    schema_binary_encode_layout(arr_int_layout, arr_int_val) {
    Err(e) => return Err("arrInt encode: \{e}")
    Ok(b) => b
  }
  // count=3, nv(1)=02, nv(-1)=03, nv(0)=00 → 05 20 03 02 03 00
  if transport_hex(arr_int_frame) != "052003020300" {
    return Err("arrInt hex \{transport_hex(arr_int_frame)}")
  }
  match schema_binary_decode_layout(arr_int_layout, arr_int_frame) {
    Err(e) => return Err("arrInt decode: \{e}")
    Ok(got) =>
      if !schema_binary_value_eq(got, arr_int_val) {
        return Err("arrInt value mismatch")
      }
  }

  // Schema.Array(String) → count + sized UTF-8 slots
  let arr_str_layout = Array(Str)
  let arr_str_val = Arr([Str("hi"), Str("x")])
  let arr_str_frame = match
    schema_binary_encode_layout(arr_str_layout, arr_str_val) {
    Err(e) => return Err("arrStr encode: \{e}")
    Ok(b) => b
  }
  // 07 20 02 | 02 6869 | 01 78
  if transport_hex(arr_str_frame) != "0720020268690178" {
    return Err("arrStr hex \{transport_hex(arr_str_frame)}")
  }
  match schema_binary_decode_layout(arr_str_layout, arr_str_frame) {
    Err(e) => return Err("arrStr decode: \{e}")
    Ok(got) =>
      if !schema_binary_value_eq(got, arr_str_val) {
        return Err("arrStr value mismatch")
      }
  }

  // Schema.Array(Bytes) + empty Array round-trip via infer encode
  let arr_bytes_layout = Array(Bytes)
  let ab = Bytes::from_array([b'\xab'][:])
  let arr_bytes_val = Arr([Bytes(ab), Bytes(Bytes::make(0, b'\x00'))])
  let arr_bytes_frame = match
    schema_binary_encode_layout(arr_bytes_layout, arr_bytes_val) {
    Err(e) => return Err("arrBytes encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(arr_bytes_frame) != "05200201ab00" {
    return Err("arrBytes hex \{transport_hex(arr_bytes_frame)}")
  }
  match schema_binary_decode_layout(arr_bytes_layout, arr_bytes_frame) {
    Err(e) => return Err("arrBytes decode: \{e}")
    Ok(got) =>
      if !schema_binary_value_eq(got, arr_bytes_val) {
        return Err("arrBytes value mismatch")
      }
  }
  let empty_arr_frame = schema_binary_encode_evolution(Arr([]))
  if transport_hex(empty_arr_frame) != "022000" {
    return Err("emptyArr hex \{transport_hex(empty_arr_frame)}")
  }
  match schema_binary_decode_layout(Array(Null), empty_arr_frame) {
    Err(e) => return Err("emptyArr decode: \{e}")
    Ok(Arr(items)) =>
      if items.length() != 0 {
        return Err("emptyArr not empty")
      }
    Ok(_) => return Err("emptyArr unexpected")
  }

  // --- Number (varint / short-decimal / f64) ---
  let num42_frame = match schema_binary_encode_layout(Number, Num(42.0)) {
    Err(e) => return Err("num42 encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(num42_frame) != "022054" {
    return Err("num42 hex \{transport_hex(num42_frame)}")
  }
  match schema_binary_decode_layout(Number, num42_frame) {
    Err(e) => return Err("num42 decode: \{e}")
    Ok(Num(n)) => if n != 42.0 { return Err("num42 value \{n}") }
    Ok(_) => return Err("num42 unexpected")
  }
  let num15_frame = match schema_binary_encode_layout(Number, Num(1.5)) {
    Err(e) => return Err("num1.5 encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(num15_frame) != "03201e01" {
    return Err("num1.5 hex \{transport_hex(num15_frame)}")
  }
  match schema_binary_decode_layout(Number, num15_frame) {
    Err(e) => return Err("num1.5 decode: \{e}")
    Ok(Num(n)) => if n != 1.5 { return Err("num1.5 value \{n}") }
    Ok(_) => return Err("num1.5 unexpected")
  }
  let pi = 3.141592653589793
  let num_pi_frame = match schema_binary_encode_layout(Number, Num(pi)) {
    Err(e) => return Err("numPi encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(num_pi_frame) != "0920182d4454fb210940" {
    return Err("numPi hex \{transport_hex(num_pi_frame)}")
  }
  match schema_binary_decode_layout(Number, num_pi_frame) {
    Err(e) => return Err("numPi decode: \{e}")
    Ok(Num(n)) => if n != pi { return Err("numPi value \{n}") }
    Ok(_) => return Err("numPi unexpected")
  }

  // --- Struct (explicit fieldId) evolution ---
  let person_fields : Array[SchemaBinaryField] = [
    { id: 1U, optional: false, layout: Int, },
    { id: 2U, optional: false, layout: Str, },
    { id: 3U, optional: false, layout: Bool, },
    { id: 4U, optional: false, layout: Number, },
  ]
  let person_layout = Struct(person_fields)
  let person_val = Rec([
    (1U, Int(42)),
    (2U, Str("hi")),
    (3U, Bool(true)),
    (4U, Num(1.5)),
  ])
  let person_frame = match
    schema_binary_encode_layout(person_layout, person_val) {
    Err(e) => return Err("person encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(person_frame) != "0b200954100268691c251e01" {
    return Err("person hex \{transport_hex(person_frame)}")
  }
  match schema_binary_decode_layout(person_layout, person_frame) {
    Err(e) => return Err("person decode: \{e}")
    Ok(got) =>
      if !schema_binary_value_eq(got, person_val) {
        return Err("person value mismatch")
      }
  }

  let opt_fields : Array[SchemaBinaryField] = [
    { id: 1U, optional: false, layout: Int, },
    { id: 2U, optional: true, layout: Str, },
  ]
  let opt_layout = Struct(opt_fields)
  let opt_a_val = Rec([(1U, Int(1))])
  let opt_a_frame = match schema_binary_encode_layout(opt_layout, opt_a_val) {
    Err(e) => return Err("optA encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(opt_a_frame) != "03200902" {
    return Err("optA hex \{transport_hex(opt_a_frame)}")
  }
  match schema_binary_decode_layout(opt_layout, opt_a_frame) {
    Err(e) => return Err("optA decode: \{e}")
    Ok(got) =>
      if !schema_binary_value_eq(got, opt_a_val) {
        return Err("optA value mismatch")
      }
  }
  let opt_both_val = Rec([(1U, Int(1)), (2U, Str("x"))])
  let opt_both_frame = match
    schema_binary_encode_layout(opt_layout, opt_both_val) {
    Err(e) => return Err("optBoth encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(opt_both_frame) != "06200902100178" {
    return Err("optBoth hex \{transport_hex(opt_both_frame)}")
  }
  match schema_binary_decode_layout(opt_layout, opt_both_frame) {
    Err(e) => return Err("optBoth decode: \{e}")
    Ok(got) =>
      if !schema_binary_value_eq(got, opt_both_val) {
        return Err("optBoth value mismatch")
      }
  }

  // --- Union evolution (kind byte + payload) ---
  let union_layout = Union([Null, Bool, Str, Int])
  let u_null = match
    schema_binary_encode_layout(union_layout, Variant(0, Null)) {
    Err(e) => return Err("unionNull encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(u_null) != "022002" {
    return Err("unionNull hex \{transport_hex(u_null)}")
  }
  match schema_binary_decode_layout(union_layout, u_null) {
    Err(e) => return Err("unionNull decode: \{e}")
    Ok(Variant(0, Null)) => ()
    Ok(_) => return Err("unionNull unexpected")
  }
  let u_bool = match
    schema_binary_encode_layout(union_layout, Variant(1, Bool(true))) {
    Err(e) => return Err("unionBool encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(u_bool) != "03200101" {
    return Err("unionBool hex \{transport_hex(u_bool)}")
  }
  match schema_binary_decode_layout(union_layout, u_bool) {
    Err(e) => return Err("unionBool decode: \{e}")
    Ok(Variant(1, Bool(true))) => ()
    Ok(_) => return Err("unionBool unexpected")
  }
  let u_str = match
    schema_binary_encode_layout(union_layout, Variant(2, Str("hi"))) {
    Err(e) => return Err("unionStr encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(u_str) != "0420056869" {
    return Err("unionStr hex \{transport_hex(u_str)}")
  }
  match schema_binary_decode_layout(union_layout, u_str) {
    Err(e) => return Err("unionStr decode: \{e}")
    Ok(Variant(2, Str(s))) => if s != "hi" { return Err("unionStr value \{s}") }
    Ok(_) => return Err("unionStr unexpected")
  }
  let u_int = match
    schema_binary_encode_layout(union_layout, Variant(3, Int(3))) {
    Err(e) => return Err("unionInt encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(u_int) != "03200406" {
    return Err("unionInt hex \{transport_hex(u_int)}")
  }
  match schema_binary_decode_layout(union_layout, u_int) {
    Err(e) => return Err("unionInt decode: \{e}")
    Ok(Variant(3, Int(3))) => ()
    Ok(_) => return Err("unionInt unexpected")
  }

  // --- Fingerprint mode (0x21 + 8-byte layout hash) ---
  let fp_num = schema_binary_layout_fingerprint(Number)
  if transport_hex(fp_num) != "13b101864cb963af" {
    return Err("fp Number hash \{transport_hex(fp_num)}")
  }
  let fp_num42 = match schema_binary_encode_layout_fp(Number, Num(42.0)) {
    Err(e) => return Err("fp num42 encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(fp_num42) != "0a2113b101864cb963af54" {
    return Err("fp num42 hex \{transport_hex(fp_num42)}")
  }
  match schema_binary_decode_layout_fp(Number, fp_num42) {
    Err(e) => return Err("fp num42 decode: \{e}")
    Ok(Num(n)) => if n != 42.0 { return Err("fp num42 value \{n}") }
    Ok(_) => return Err("fp num42 unexpected")
  }
  let fp_person = match
    schema_binary_encode_layout_fp(person_layout, person_val) {
    Err(e) => return Err("fp person encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(fp_person) != "1121d216d6c9f66b475a5402686901021e01" {
    return Err("fp person hex \{transport_hex(fp_person)}")
  }
  match schema_binary_decode_layout_fp(person_layout, fp_person) {
    Err(e) => return Err("fp person decode: \{e}")
    Ok(got) =>
      if !schema_binary_value_eq(got, person_val) {
        return Err("fp person value mismatch")
      }
  }
  let fp_opt_a = match schema_binary_encode_layout_fp(opt_layout, opt_a_val) {
    Err(e) => return Err("fp optA encode: \{e}")
    Ok(b) => b
  }
  match schema_binary_decode_layout_fp(opt_layout, fp_opt_a) {
    Err(e) => return Err("fp optA decode: \{e}")
    Ok(got) =>
      if !schema_binary_value_eq(got, opt_a_val) {
        return Err("fp optA value mismatch")
      }
  }
  let fp_union = match
    schema_binary_encode_layout_fp(union_layout, Variant(2, Str("hi"))) {
    Err(e) => return Err("fp union encode: \{e}")
    Ok(b) => b
  }
  match schema_binary_decode_layout_fp(union_layout, fp_union) {
    Err(e) => return Err("fp union decode: \{e}")
    Ok(Variant(2, Str(s))) => if s != "hi" { return Err("fp union value \{s}") }
    Ok(_) => return Err("fp union unexpected")
  }

  // --- Effect FNV-32 field-id-from-name ---
  let id_name = schema_binary_field_id_from_name("name")
  let id_age = schema_binary_field_id_from_name("age")
  let id_x = schema_binary_field_id_from_name("x")
  let id_n = schema_binary_field_id_from_name("n")
  if id_name != 2369371622U {
    return Err("fnv name \{id_name}")
  }
  if id_age != 742476188U {
    return Err("fnv age \{id_age}")
  }
  if id_x != 4245442695U {
    return Err("fnv x \{id_x}")
  }
  if id_n != 3943445553U {
    return Err("fnv n \{id_n}")
  }
  let named_fields : Array[SchemaBinaryField] = [
    { id: id_name, optional: false, layout: Str, },
    { id: id_age, optional: false, layout: Number, },
  ]
  let named_layout = Struct(named_fields)
  let named_val = Rec([(id_age, Num(42.0)), (id_name, Str("hi"))])
  let named_frame = match schema_binary_encode_layout(named_layout, named_val) {
    Err(e) => return Err("named encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(named_frame) != "0f20e199a9901654b0deb7ce46026869" {
    return Err("named hex \{transport_hex(named_frame)}")
  }
  match schema_binary_decode_layout(named_layout, named_frame) {
    Err(e) => return Err("named decode: \{e}")
    Ok(got) =>
      if !schema_binary_value_eq(got, named_val) {
        return Err("named value mismatch")
      }
  }

  // --- Effect tagged union (K.variant + sentinelSetHash) ---
  let tag_a = schema_binary_sentinel_tag_str("_tag", "A")
  let tag_b = schema_binary_sentinel_tag_str("_tag", "B")
  if tag_a != 345687586U {
    return Err("tagA \{tag_a}")
  }
  if tag_b != 328909967U {
    return Err("tagB \{tag_b}")
  }
  let id_tag = schema_binary_field_id_from_name("_tag")
  if id_tag != 1921625614U {
    return Err("fnv _tag \{id_tag}")
  }
  let tagged_layout = TaggedUnion([
    schema_binary_tagged_variant_str("_tag", "A", [
      { id: id_x, optional: false, layout: Str, },
    ]),
    schema_binary_tagged_variant_str("_tag", "B", [
      { id: id_n, optional: false, layout: Number, },
    ]),
  ])
  // Wire payload omits sentinels; decode injects `_tag` (Effect assignProperty).
  let tagged_a_wire = Tagged(tag_a, [(id_x, Str("hi"))])
  let tagged_a_injected = Tagged(tag_a, [(id_tag, Str("A")), (id_x, Str("hi"))])
  let tagged_a_frame = match
    schema_binary_encode_layout(tagged_layout, tagged_a_wire) {
    Err(e) => return Err("taggedA encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(tagged_a_frame) != "0e200a22c69a14b8888ac37e026869" {
    return Err("taggedA hex \{transport_hex(tagged_a_frame)}")
  }
  match schema_binary_decode_layout(tagged_layout, tagged_a_frame) {
    Err(e) => return Err("taggedA decode: \{e}")
    Ok(got) =>
      if !schema_binary_value_eq(got, tagged_a_injected) {
        return Err("taggedA sentinel inject mismatch")
      }
  }
  // Encode with injected form still strips sentinels on the wire.
  let tagged_a_frame2 = match
    schema_binary_encode_layout(tagged_layout, tagged_a_injected) {
    Err(e) => return Err("taggedA reinject encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(tagged_a_frame2) != transport_hex(tagged_a_frame) {
    return Err("taggedA reinject hex")
  }
  let tagged_b_wire = Tagged(tag_b, [(id_n, Num(1.0))])
  let tagged_b_injected = Tagged(tag_b, [(id_tag, Str("B")), (id_n, Num(1.0))])
  let tagged_b_frame = match
    schema_binary_encode_layout(tagged_layout, tagged_b_wire) {
    Err(e) => return Err("taggedB encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(tagged_b_frame) != "0c200a8fc49a1389c386c37502" {
    return Err("taggedB hex \{transport_hex(tagged_b_frame)}")
  }
  match schema_binary_decode_layout(tagged_layout, tagged_b_frame) {
    Err(e) => return Err("taggedB decode: \{e}")
    Ok(got) =>
      if !schema_binary_value_eq(got, tagged_b_injected) {
        return Err("taggedB sentinel inject mismatch")
      }
  }
  // Discriminator sugar: encode from Rec including `_tag` (Effect encodeUnion).
  let disc_a = Rec([(id_tag, Str("A")), (id_x, Str("hi"))])
  let disc_a_frame = match schema_binary_encode_layout(tagged_layout, disc_a) {
    Err(e) => return Err("discA encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(disc_a_frame) != transport_hex(tagged_a_frame) {
    return Err("discA hex \{transport_hex(disc_a_frame)}")
  }
  match schema_binary_decode_layout(tagged_layout, disc_a_frame) {
    Err(e) => return Err("discA decode: \{e}")
    Ok(got) =>
      if !schema_binary_value_eq(got, tagged_a_injected) {
        return Err("discA round-trip")
      }
  }
  let disc_b = Rec([(id_tag, Str("B")), (id_n, Num(1.0))])
  let disc_b_frame = match schema_binary_encode_layout(tagged_layout, disc_b) {
    Err(e) => return Err("discB encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(disc_b_frame) != transport_hex(tagged_b_frame) {
    return Err("discB hex \{transport_hex(disc_b_frame)}")
  }
  match
    schema_binary_tagged_discriminator_key(
      match tagged_layout {
        TaggedUnion(vs) => vs
        _ => return Err("disc key layout")
      },
    ) {
    Some("_tag") => ()
    Some(k) => return Err("disc key \{k}")
    None => return Err("disc key missing")
  }

  // --- Multi-key sentinels (_tag + kind) ---
  let id_kind = schema_binary_field_id_from_name("kind")
  if id_kind != 3641958979U {
    return Err("fnv kind \{id_kind}")
  }
  let multi_a_sents : Array[SchemaBinarySentinel] = [
    { key: "_tag", literal: Str("A"), },
    { key: "kind", literal: Str("x"), },
  ]
  let multi_b_sents : Array[SchemaBinarySentinel] = [
    { key: "_tag", literal: Str("B"), },
    { key: "kind", literal: Str("y"), },
  ]
  // Unsorted input must hash identical to Effect sorted sentinelSetHash.
  let multi_a_unsorted : Array[SchemaBinarySentinel] = [
    { key: "kind", literal: Str("x"), },
    { key: "_tag", literal: Str("A"), },
  ]
  let tag_multi_a = schema_binary_sentinel_set_hash(multi_a_sents)
  let tag_multi_b = schema_binary_sentinel_set_hash(multi_b_sents)
  if tag_multi_a != 1794781541U {
    return Err("multiA tag \{tag_multi_a}")
  }
  if tag_multi_b != 1872208369U {
    return Err("multiB tag \{tag_multi_b}")
  }
  if schema_binary_sentinel_set_hash(multi_a_unsorted) != tag_multi_a {
    return Err("multiA sort hash")
  }
  let multi_layout = TaggedUnion([
    schema_binary_tagged_variant(multi_a_sents, [
      { id: id_x, optional: false, layout: Str, },
    ]),
    schema_binary_tagged_variant(multi_b_sents, [
      { id: id_n, optional: false, layout: Number, },
    ]),
  ])
  let multi_a_wire = Tagged(tag_multi_a, [(id_x, Str("hi"))])
  let multi_a_injected = Tagged(tag_multi_a, [
    (id_tag, Str("A")),
    (id_kind, Str("x")),
    (id_x, Str("hi")),
  ])
  let multi_a_frame = match
    schema_binary_encode_layout(multi_layout, multi_a_wire) {
    Err(e) => return Err("multiA encode: \{e}")
    Ok(b) => b
  }
  match schema_binary_decode_layout(multi_layout, multi_a_frame) {
    Err(e) => return Err("multiA decode: \{e}")
    Ok(got) =>
      if !schema_binary_value_eq(got, multi_a_injected) {
        return Err("multiA inject mismatch")
      }
  }
  // Encode with both sentinels present still strips them on the wire.
  let multi_a_frame2 = match
    schema_binary_encode_layout(multi_layout, multi_a_injected) {
    Err(e) => return Err("multiA reinject encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(multi_a_frame2) != transport_hex(multi_a_frame) {
    return Err("multiA reinject hex")
  }
  // Discriminator on shared `_tag` still works with multi-key variants.
  let multi_disc = Rec([
    (id_tag, Str("A")),
    (id_kind, Str("x")),
    (id_x, Str("hi")),
  ])
  let multi_disc_frame = match
    schema_binary_encode_layout(multi_layout, multi_disc) {
    Err(e) => return Err("multi disc encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(multi_disc_frame) != transport_hex(multi_a_frame) {
    return Err("multi disc hex")
  }

  // --- Non-string sentinel literals (Int / Bool) ---
  let tag_num1 = schema_binary_sentinel_set_hash([
    { key: "_tag", literal: Int(1), },
  ])
  let tag_num2 = schema_binary_sentinel_set_hash([
    { key: "_tag", literal: Int(2), },
  ])
  if tag_num1 != 2633390841U {
    return Err("num1 tag \{tag_num1}")
  }
  if tag_num2 != 2583057984U {
    return Err("num2 tag \{tag_num2}")
  }
  let num_layout = TaggedUnion([
    schema_binary_tagged_variant([{ key: "_tag", literal: Int(1), }], [
      { id: id_x, optional: false, layout: Str, },
    ]),
    schema_binary_tagged_variant([{ key: "_tag", literal: Int(2), }], [
      { id: id_n, optional: false, layout: Number, },
    ]),
  ])
  let num_wire = Tagged(tag_num1, [(id_x, Str("hi"))])
  let num_injected = Tagged(tag_num1, [(id_tag, Int(1)), (id_x, Str("hi"))])
  let num_frame = match schema_binary_encode_layout(num_layout, num_wire) {
    Err(e) => return Err("numSent encode: \{e}")
    Ok(b) => b
  }
  match schema_binary_decode_layout(num_layout, num_frame) {
    Err(e) => return Err("numSent decode: \{e}")
    Ok(got) =>
      if !schema_binary_value_eq(got, num_injected) {
        return Err("numSent inject mismatch")
      }
  }
  let num_disc = Rec([(id_tag, Int(1)), (id_x, Str("hi"))])
  let num_disc_frame = match schema_binary_encode_layout(num_layout, num_disc) {
    Err(e) => return Err("numSent disc encode: \{e}")
    Ok(b) => b
  }
  if transport_hex(num_disc_frame) != transport_hex(num_frame) {
    return Err("numSent disc hex")
  }

  let tag_bool_t = schema_binary_sentinel_set_hash([
    { key: "_tag", literal: Bool(true), },
  ])
  let tag_bool_f = schema_binary_sentinel_set_hash([
    { key: "_tag", literal: Bool(false), },
  ])
  if tag_bool_t != 3363933956U {
    return Err("boolT tag \{tag_bool_t}")
  }
  if tag_bool_f != 665878056U {
    return Err("boolF tag \{tag_bool_f}")
  }
  let bool_layout = TaggedUnion([
    schema_binary_tagged_variant([{ key: "_tag", literal: Bool(true), }], [
      { id: id_x, optional: false, layout: Str, },
    ]),
    schema_binary_tagged_variant([{ key: "_tag", literal: Bool(false), }], [
      { id: id_n, optional: false, layout: Number, },
    ]),
  ])
  let bool_wire = Tagged(tag_bool_t, [(id_x, Str("hi"))])
  let bool_injected = Tagged(tag_bool_t, [
    (id_tag, Bool(true)),
    (id_x, Str("hi")),
  ])
  let bool_frame = match schema_binary_encode_layout(bool_layout, bool_wire) {
    Err(e) => return Err("boolSent encode: \{e}")
    Ok(b) => b
  }
  match schema_binary_decode_layout(bool_layout, bool_frame) {
    Err(e) => return Err("boolSent decode: \{e}")
    Ok(got) =>
      if !schema_binary_value_eq(got, bool_injected) {
        return Err("boolSent inject mismatch")
      }
  }
  // Mixed multi-key non-string: type:1 + active:true
  let id_type = schema_binary_field_id_from_name("type")
  let id_active = schema_binary_field_id_from_name("active")
  if id_type != 1361572173U {
    return Err("fnv type \{id_type}")
  }
  if id_active != 3648362799U {
    return Err("fnv active \{id_active}")
  }
  let mixed_sents : Array[SchemaBinarySentinel] = [
    { key: "type", literal: Int(1), },
    { key: "active", literal: Bool(true), },
  ]
  let tag_mixed = schema_binary_sentinel_set_hash(mixed_sents)
  if tag_mixed != 325806558U {
    return Err("mixed tag \{tag_mixed}")
  }
  let mixed_layout = TaggedUnion([
    schema_binary_tagged_variant(mixed_sents, [
      { id: id_x, optional: false, layout: Str, },
    ]),
  ])
  let mixed_wire = Tagged(tag_mixed, [(id_x, Str("hi"))])
  let mixed_injected = Tagged(tag_mixed, [
    (id_type, Int(1)),
    (id_active, Bool(true)),
    (id_x, Str("hi")),
  ])
  let mixed_frame = match
    schema_binary_encode_layout(mixed_layout, mixed_wire) {
    Err(e) => return Err("mixed encode: \{e}")
    Ok(b) => b
  }
  match schema_binary_decode_layout(mixed_layout, mixed_frame) {
    Err(e) => return Err("mixed decode: \{e}")
    Ok(got) =>
      if !schema_binary_value_eq(got, mixed_injected) {
        return Err("mixed inject mismatch")
      }
  }

  Ok(())
}

///|
test "schema_binary_smoke_codec" {
  assert_eq(schema_binary_smoke_codec(), Ok(()))
}
