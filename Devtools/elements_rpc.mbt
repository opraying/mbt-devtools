///|
/// Elements unary handlers (Highlight / SetPickMode / HitTest) for SchemaServe.

///|
fn elements_decode_node_id(payload : Bytes) -> Result[Int32, String] {
  match @rpc.schema_binary_decode_layout(highlight_request(), payload) {
    Err(e) => Err("Highlight decode: \{e}")
    Ok(@rpc.SchemaBinaryValue::Rec(pairs)) =>
      match @rpc.schema_binary_rec_get(pairs, 404624056U) {
        Some(@rpc.SchemaBinaryValue::Int(id)) => Ok(id)
        _ => Err("Highlight: missing nodeId")
      }
    Ok(_) => Err("Highlight: expected struct")
  }
}

///|
fn elements_decode_pick_mode(payload : Bytes) -> Result[Bool, String] {
  match @rpc.schema_binary_decode_layout(pick_mode_request(), payload) {
    Err(e) => Err("SetPickMode decode: \{e}")
    Ok(@rpc.SchemaBinaryValue::Rec(pairs)) =>
      match @rpc.schema_binary_rec_get(pairs, 49525662U) {
        Some(@rpc.SchemaBinaryValue::Bool(on)) => Ok(on)
        _ => Err("SetPickMode: missing enabled")
      }
    Ok(_) => Err("SetPickMode: expected struct")
  }
}

///|
fn elements_encode_rect(r : InspectRect) -> @rpc.SchemaBinaryValue {
  let xid = @rpc.schema_binary_field_id_from_name("x")
  let yid = @rpc.schema_binary_field_id_from_name("y")
  let wid = @rpc.schema_binary_field_id_from_name("width")
  let hid = @rpc.schema_binary_field_id_from_name("height")
  @rpc.SchemaBinaryValue::Rec([
    (xid, @rpc.SchemaBinaryValue::Num(r.x)),
    (yid, @rpc.SchemaBinaryValue::Num(r.y)),
    (wid, @rpc.SchemaBinaryValue::Num(r.w)),
    (hid, @rpc.SchemaBinaryValue::Num(r.h)),
  ])
}

///|
fn elements_highlight_exit_hole(payload : Bytes) -> Result[Bytes, String] {
  let id = match elements_decode_node_id(payload) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let rect = elements_highlight(id)
  let fields : Array[(UInt32, @rpc.SchemaBinaryValue)] = [
    (404624056U, @rpc.SchemaBinaryValue::Int(id)),
  ]
  match rect {
    None => ()
    Some(r) => fields.push((3940830471U, elements_encode_rect(r)))
  }
  let success = @rpc.SchemaBinaryValue::Rec(fields)
  @rpc.schema_binary_encode_layout(
    elements_highlight_exit(),
    @rpc.SchemaBinaryValue::ExitOk(success),
  )
}

///|
fn elements_pick_mode_exit_hole(payload : Bytes) -> Result[Bytes, String] {
  let on = match elements_decode_pick_mode(payload) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  elements_set_pick_mode(on)
  // Void success → Undefined in ExitOk
  @rpc.schema_binary_encode_layout(
    @rpc.SchemaBinaryLayout::Exit(
      @rpc.SchemaBinaryLayout::Undefined,
      @rpc.SchemaBinaryLayout::Never,
      @rpc.SchemaBinaryLayout::Json,
    ),
    @rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Undefined),
  )
}

///|
fn elements_hit_test_exit_hole(payload : Bytes) -> Result[Bytes, String] {
  let (x, y) = match
    @rpc.schema_binary_decode_layout(hit_test_request(), payload) {
    Err(e) => return Err("HitTest decode: \{e}")
    Ok(@rpc.SchemaBinaryValue::Rec(pairs)) => {
      let x = match @rpc.schema_binary_rec_get(pairs, 4228665076U) {
        Some(@rpc.SchemaBinaryValue::Num(n)) => n
        Some(@rpc.SchemaBinaryValue::Int(i)) => i.to_double()
        _ => return Err("HitTest: missing x")
      }
      let y = match @rpc.schema_binary_rec_get(pairs, 4245442695U) {
        Some(@rpc.SchemaBinaryValue::Num(n)) => n
        Some(@rpc.SchemaBinaryValue::Int(i)) => i.to_double()
        _ => return Err("HitTest: missing y")
      }
      (x, y)
    }
    Ok(_) => return Err("HitTest: expected struct")
  }
  let id = match elements_bind.frames {
    None => 0
    Some(f) => f.hit_test(x, y)
  }
  let success = @rpc.SchemaBinaryValue::Rec([
    (404624056U, @rpc.SchemaBinaryValue::Int(id)),
  ])
  @rpc.schema_binary_encode_layout(
    elements_hit_test_exit(),
    @rpc.SchemaBinaryValue::ExitOk(success),
  )
}
