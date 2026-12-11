///|
/// SchemaServe Ack-gated stream latch (Memory Effect RawSink subset).
/// Watch* can stay open (`live`) and enqueue Chunks; Ack releases the next.

///|
struct SchemaStreamState {
  id : @rpc.RpcRequestId
  tag : String
  mut interrupted : Bool
  mut live : Bool
  mut acks : Int32
  mut sent : Int32
  /// Encoded `RpcWireMessage::Chunk` frames waiting for Ack release.
  mut pending : Array[Bytes]
  mut done : Bool
}

///|
struct SchemaStreamRegistry {
  mut streams : Map[String, SchemaStreamState]
  /// When false, release drains all pending then Exit (disableClientAcks).
  mut supports_ack : Bool
}

///|
let schema_streams : SchemaStreamRegistry = {
  streams: Map([]),
  supports_ack: true,
}

///|
fn schema_stream_key(id : @rpc.RpcRequestId) -> String {
  match id {
    @rpc.RpcRequestId::Number(n) => "n:\{n}"
    @rpc.RpcRequestId::String(s) => "s:\{s}"
  }
}

///|
pub fn schema_stream_set_supports_ack(on : Bool) -> Unit {
  schema_streams.supports_ack = on
}

///|
pub fn schema_stream_clear() -> Unit {
  schema_streams.streams = Map([])
}

///|
fn schema_stream_encode_chunk_frame(
  req_id : @rpc.RpcRequestId,
  chunk_layout : @rpc.SchemaBinaryLayout,
  items : Array[@rpc.SchemaBinaryValue],
) -> Result[Bytes, String] {
  if items.length() == 0 {
    return Err("chunk: empty items")
  }
  let values = match
    @rpc.schema_binary_encode_layout(
      chunk_layout,
      @rpc.SchemaBinaryValue::Arr(items),
    ) {
    Err(e) => return Err(e)
    Ok(b) => b
  }
  let chunk_msg : @rpc.RpcWireMessage = @rpc.RpcWireMessage::Chunk(
    req_id, values,
  )
  chunk_msg.encode()
}

///|
fn schema_stream_encode_exit(
  req_id : @rpc.RpcRequestId,
) -> Result[Bytes, String] {
  let hole = match
    @rpc.schema_binary_encode_layout(
      elements_watch_tree_exit(),
      @rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Undefined),
    ) {
    Err(e) => return Err(e)
    Ok(b) => b
  }
  let exit_msg : @rpc.RpcWireMessage = @rpc.RpcWireMessage::Exit(req_id, hole)
  exit_msg.encode()
}

///|
fn schema_stream_release_next(
  state : SchemaStreamState,
) -> Result[Array[Bytes], String] {
  let out : Array[Bytes] = []
  if state.interrupted || state.done {
    return Ok(out)
  }
  if schema_streams.supports_ack && state.acks < state.sent {
    return Ok(out)
  }
  if state.pending.length() > 0 {
    let frame = state.pending[0]
    let rest : Array[Bytes] = []
    let mut i = 1
    while i < state.pending.length() {
      rest.push(state.pending[i])
      i = i + 1
    }
    state.pending = rest
    state.sent = state.sent + 1
    out.push(frame)
    if !schema_streams.supports_ack {
      // Drain remaining + Exit.
      while state.pending.length() > 0 {
        out.push(state.pending[0])
        let r2 : Array[Bytes] = []
        let mut j = 1
        while j < state.pending.length() {
          r2.push(state.pending[j])
          j = j + 1
        }
        state.pending = r2
        state.sent = state.sent + 1
      }
      if !state.live {
        match schema_stream_encode_exit(state.id) {
          Err(e) => return Err(e)
          Ok(b) => {
            out.push(b)
            state.done = true
          }
        }
      }
    }
    return Ok(out)
  }
  if !state.live {
    match schema_stream_encode_exit(state.id) {
      Err(e) => return Err(e)
      Ok(b) => {
        out.push(b)
        state.done = true
      }
    }
  }
  Ok(out)
}

///|
/// Begin a stream: optional first history chunk, then live or Exit.
pub fn schema_stream_begin(
  req_id : @rpc.RpcRequestId,
  tag : String,
  first_chunk~ : Bytes? = None,
  live~ : Bool = true,
) -> Result[Array[Bytes], String] {
  let key = schema_stream_key(req_id)
  let state : SchemaStreamState = {
    id: req_id,
    tag,
    interrupted: false,
    live,
    acks: 0,
    sent: 0,
    pending: [],
    done: false,
  }
  match first_chunk {
    None => ()
    Some(b) => state.pending.push(b)
  }
  schema_streams.streams.set(key, state)
  let replies = match schema_stream_release_next(state) {
    Err(e) => return Err(e)
    Ok(r) => r
  }
  if state.done {
    schema_streams.streams.remove(key)
  } else {
    schema_streams.streams.set(key, state)
  }
  // No-ack + not live + no first chunk → Exit only.
  if replies.length() == 0 && !live {
    match schema_stream_encode_exit(req_id) {
      Err(e) => Err(e)
      Ok(b) => {
        schema_streams.streams.remove(key)
        Ok([b])
      }
    }
  } else {
    Ok(replies)
  }
}

///|
/// Enqueue a pre-encoded Chunk frame for follow; returns frames released now
/// (empty when Ack-gated and a Chunk is already in flight).
pub fn schema_stream_push_chunk(
  req_id : @rpc.RpcRequestId,
  chunk_frame : Bytes,
) -> Result[Array[Bytes], String] {
  let key = schema_stream_key(req_id)
  match schema_streams.streams.get(key) {
    None => Ok([])
    Some(state) => {
      if state.done || state.interrupted {
        return Ok([])
      }
      state.pending.push(chunk_frame)
      let replies = match schema_stream_release_next(state) {
        Err(e) => return Err(e)
        Ok(r) => r
      }
      if state.done {
        schema_streams.streams.remove(key)
      } else {
        schema_streams.streams.set(key, state)
      }
      Ok(replies)
    }
  }
}

///|
pub fn schema_stream_handle_ack(
  req_id : @rpc.RpcRequestId,
) -> Result[Array[Bytes], String] {
  let key = schema_stream_key(req_id)
  match schema_streams.streams.get(key) {
    None => Ok([])
    Some(state) => {
      state.acks = state.acks + 1
      let replies = match schema_stream_release_next(state) {
        Err(e) => return Err(e)
        Ok(r) => r
      }
      if state.done {
        schema_streams.streams.remove(key)
      } else {
        schema_streams.streams.set(key, state)
      }
      Ok(replies)
    }
  }
}

///|
pub fn schema_stream_interrupt(
  req_id : @rpc.RpcRequestId,
) -> Result[Array[Bytes], String] {
  let key = schema_stream_key(req_id)
  match schema_streams.streams.get(key) {
    None =>
      // No stream — still Exit (Memory Interrupt semantics).
      match schema_stream_encode_exit(req_id) {
        Err(e) => Err(e)
        Ok(b) => Ok([b])
      }
    Some(state) => {
      state.interrupted = true
      state.live = false
      state.pending = []
      schema_streams.streams.remove(key)
      match schema_stream_encode_exit(req_id) {
        Err(e) => Err(e)
        Ok(b) => Ok([b])
      }
    }
  }
}

///|
/// End live follow for `tag` matching streams (e.g. ClearRequests).
pub fn schema_stream_end_live(tag : String) -> Unit {
  schema_streams.streams.each(fn(k, state) {
    if state.tag == tag {
      state.live = false
      schema_streams.streams.set(k, state)
    }
  })
}

///|
/// Active live stream request ids for `tag`.
pub fn schema_stream_live_ids(tag : String) -> Array[@rpc.RpcRequestId] {
  let out : Array[@rpc.RpcRequestId] = []
  schema_streams.streams.each(fn(_k, state) {
    if state.tag == tag && state.live && !state.done {
      out.push(state.id)
    }
  })
  out
}

///|
pub fn schema_stream_encode_items_chunk(
  req_id : @rpc.RpcRequestId,
  chunk_layout : @rpc.SchemaBinaryLayout,
  items : Array[@rpc.SchemaBinaryValue],
) -> Result[Bytes, String] {
  schema_stream_encode_chunk_frame(req_id, chunk_layout, items)
}
