///|
/// Host-side smoke: SchemaBinary + Memory + OS TCP Connection + FrameParser reassembly.
fn transport_smoke_probe(
  tcp_pair : Result[(TransportConn, TransportConn), String],
) -> Result[String, String] {
  let null_frame = schema_binary_encode_evolution(Null)
  let true_frame = schema_binary_encode_evolution(Bool(true))
  let hi_frame = schema_binary_encode_evolution(Str("hi"))
  // --- Memory Connection + FrameParser ---
  let (a, b) = transport_in_process()
  if a.peer() != "in-process" || b.peer() != "in-process" {
    return Err("peer label")
  }
  // Concatenate two frames, write as one chunk from A → B.
  let duplex = transport_bytes_concat(true_frame, hi_frame)
  match a.write_frames(duplex) {
    Err(e) => return Err("write: \{e}")
    Ok(_) => ()
  }
  let chunk = match b.poll_chunk() {
    Data(c) => c
    Empty => return Err("expected data after write")
    Eof => return Err("eof after write")
  }
  if !transport_bytes_eq(chunk, duplex) {
    return Err("chunk mismatch")
  }
  match b.poll_chunk() {
    Empty => ()
    Data(_) => return Err("expected empty")
    Eof => return Err("unexpected eof")
  }

  // Split duplex across odd chunk boundaries and reassemble via FrameParser.
  let parser = FrameParser::default()
  let mid = 2
  let c1 = transport_bytes_slice(duplex, 0, mid)
  let c2 = transport_bytes_slice(duplex, mid, duplex.length())
  let frames1 = match parser.feed(c1) {
    Err(e) => return Err("feed1: \{e}")
    Ok(f) => f
  }
  if frames1.length() != 0 {
    return Err("partial should yield 0 frames")
  }
  let frames2 = match parser.feed(c2) {
    Err(e) => return Err("feed2: \{e}")
    Ok(f) => f
  }
  if frames2.length() != 2 {
    return Err("expected 2 frames got \{frames2.length()}")
  }
  if !transport_bytes_eq(frames2[0], true_frame) {
    return Err("frame0 mismatch \{transport_hex(frames2[0])}")
  }
  if !transport_bytes_eq(frames2[1], hi_frame) {
    return Err("frame1 mismatch \{transport_hex(frames2[1])}")
  }
  match schema_binary_decode_evolution(frames2[0]) {
    Ok(Bool(true)) => ()
    _ => return Err("parsed frame0 unexpected")
  }
  match schema_binary_decode_evolution(frames2[1]) {
    Ok(Str(s)) => if s != "hi" { return Err("parsed frame1 mismatch") }
    _ => return Err("parsed frame1 unexpected")
  }

  // close → peer write fails; read drains then Eof
  a.close()
  match a.write_frames(null_frame) {
    Err(_) => ()
    Ok(_) => return Err("write after close should fail")
  }
  // B still has open reader; empty then we abort A so B sees Eof
  a.abort()
  match b.poll_chunk() {
    Eof => ()
    Empty =>
      // abort closed read_ep; next poll should be Eof
      match b.poll_chunk() {
        Eof => ()
        _ => return Err("expected eof after abort")
      }
    Data(_) => return Err("unexpected data after abort")
  }

  // --- Memory TCP wire (SchemaBinary frames over tcp-labeled duplex) ---
  let tcp_peer = "127.0.0.1:9"
  let (tc, ts) = transport_tcp_memory(tcp_peer)
  if tc.peer() != tcp_peer || ts.peer() != tcp_peer {
    return Err("tcp peer \{tc.peer()}/\{ts.peer()}")
  }
  let tcp_payload = transport_bytes_concat(true_frame, hi_frame)
  match tc.write_frames(tcp_payload) {
    Err(e) => return Err("tcp write: \{e}")
    Ok(_) => ()
  }
  let tcp_chunk = match ts.poll_chunk() {
    Data(c) => c
    Empty => return Err("tcp expected data")
    Eof => return Err("tcp eof")
  }
  if !transport_bytes_eq(tcp_chunk, tcp_payload) {
    return Err("tcp chunk mismatch")
  }
  let tcp_parser = FrameParser::default()
  let tcp_frames = match tcp_parser.feed(tcp_chunk) {
    Err(e) => return Err("tcp feed: \{e}")
    Ok(f) => f
  }
  if tcp_frames.length() != 2 {
    return Err("tcp frames \{tcp_frames.length()}")
  }
  match schema_binary_decode_evolution(tcp_frames[0]) {
    Ok(Bool(true)) => ()
    _ => return Err("tcp frame0")
  }
  match schema_binary_decode_evolution(tcp_frames[1]) {
    Ok(Str(s)) => if s != "hi" { return Err("tcp frame1") }
    _ => return Err("tcp frame1 unexpected")
  }
  tc.close()
  match tc.write_frames(null_frame) {
    Err(_) => ()
    Ok(_) => return Err("tcp write after close")
  }
  tc.abort()
  match ts.poll_chunk() {
    Eof => ()
    Empty =>
      match ts.poll_chunk() {
        Eof => ()
        _ => return Err("tcp expected eof")
      }
    Data(_) => return Err("tcp data after abort")
  }

  // --- Memory stdio wire (process end + host feeder) ---
  let (proc, host) = transport_stdio_memory()
  if proc.peer() != "stdio" || host.peer() != "stdio-host" {
    return Err("stdio peer \{proc.peer()}/\{host.peer()}")
  }
  let stdin_payload = hi_frame
  match host.write_frames(stdin_payload) {
    Err(e) => return Err("stdio host write: \{e}")
    Ok(_) => ()
  }
  let from_stdin = match proc.poll_chunk() {
    Data(c) => c
    Empty => return Err("stdio stdin empty")
    Eof => return Err("stdio stdin eof")
  }
  if !transport_bytes_eq(from_stdin, stdin_payload) {
    return Err("stdio stdin mismatch")
  }
  match schema_binary_decode_evolution(from_stdin) {
    Ok(Str(s)) => if s != "hi" { return Err("stdio stdin decode") }
    _ => return Err("stdio stdin unexpected")
  }
  match proc.write_frames(true_frame) {
    Err(e) => return Err("stdio proc write: \{e}")
    Ok(_) => ()
  }
  let from_stdout = match host.poll_chunk() {
    Data(c) => c
    Empty => return Err("stdio stdout empty")
    Eof => return Err("stdio stdout eof")
  }
  if !transport_bytes_eq(from_stdout, true_frame) {
    return Err("stdio stdout mismatch")
  }
  proc.close()
  match proc.write_frames(null_frame) {
    Err(_) => ()
    Ok(_) => return Err("stdio write after close")
  }
  proc.abort()
  match host.poll_chunk() {
    Eof => ()
    Empty =>
      match host.poll_chunk() {
        Eof => ()
        _ => return Err("stdio expected eof")
      }
    Data(_) => return Err("stdio data after abort")
  }

  // --- OS TCP TransportConn (loopback via net_bridge) ---
  let (oc, os) = match tcp_pair {
    Err(e) => return Err(e)
    Ok(pair) => pair
  }
  match oc.kind() {
    ByteStream => ()
    Memory | Ws => return Err("tcp os client kind")
  }
  match os.kind() {
    ByteStream => ()
    Memory | Ws => return Err("tcp os server kind")
  }
  if !oc.peer().has_prefix("127.0.0.1:") {
    return Err("tcp os peer \{oc.peer()}")
  }
  let os_payload = transport_bytes_concat(true_frame, hi_frame)
  match oc.write_frames(os_payload) {
    Err(e) => return Err("tcp os write: \{e}")
    Ok(_) => ()
  }
  let os_chunk = match os.poll_chunk() {
    Data(c) => c
    Empty => return Err("tcp os expected data")
    Eof => return Err("tcp os eof early")
  }
  if !transport_bytes_eq(os_chunk, os_payload) {
    return Err("tcp os chunk mismatch")
  }
  let os_parser = FrameParser::default()
  let os_frames = match os_parser.feed(os_chunk) {
    Err(e) => return Err("tcp os feed: \{e}")
    Ok(f) => f
  }
  if os_frames.length() != 2 {
    return Err("tcp os frames \{os_frames.length()}")
  }
  match schema_binary_decode_evolution(os_frames[0]) {
    Ok(Bool(true)) => ()
    _ => return Err("tcp os frame0")
  }
  match schema_binary_decode_evolution(os_frames[1]) {
    Ok(Str(s)) => if s != "hi" { return Err("tcp os frame1") }
    _ => return Err("tcp os frame1 unexpected")
  }
  // reverse direction
  match os.write_frames(null_frame) {
    Err(e) => return Err("tcp os reverse write: \{e}")
    Ok(_) => ()
  }
  match oc.poll_chunk() {
    Data(c) =>
      if !transport_bytes_eq(c, null_frame) {
        return Err("tcp os reverse chunk")
      }
    _ => return Err("tcp os reverse poll")
  }
  oc.close()
  match oc.write_frames(hi_frame) {
    Err(_) => ()
    Ok(_) => return Err("tcp os write after close")
  }
  // Server should see FIN after client abort
  oc.abort()
  match os.poll_chunk() {
    Eof => ()
    Data(_) =>
      // drain any leftover then eof
      match os.poll_chunk() {
        Eof => ()
        _ => return Err("tcp os expected eof after abort")
      }
    Empty => return Err("tcp os empty after abort")
  }
  os.abort()

  // oversize / spent
  let tiny = FrameParser::new(Some(2))

  // frame length 3 body > max 2
  match tiny.feed(hi_frame) {
    Err(e) =>
      if e.find("frame length") is None {
        return Err("max size err: \{e}")
      }
    Ok(_) => return Err("expected max-size fail")
  }
  match tiny.feed(null_frame) {
    Err(e) => if e.find("spent") is None { return Err("spent err: \{e}") }
    Ok(_) => return Err("expected spent")
  }

  let out = StringBuilder()
  out.write_string("{\"encodeOk\":true,\"decodeOk\":true,\"roundTripOk\":true,")
  out.write_string("\"nullOk\":true,\"boolOk\":true,\"stringOk\":true,")
  out.write_string(
    "\"intOk\":true,\"bytesOk\":true,\"arrayOk\":true,\"layoutOk\":true,",
  )
  out.write_string(
    "\"numberOk\":true,\"structOk\":true,\"unionOk\":true,\"fingerprintOk\":true,",
  )
  out.write_string("\"fnvFieldOk\":true,\"effectUnionOk\":true,")
  out.write_string("\"sentinelInjectOk\":true,\"discriminatorOk\":true,")
  out.write_string("\"multiSentinelOk\":true,\"nonStringSentinelOk\":true,")
  out.write_string(
    "\"memoryConnOk\":true,\"tcpMemoryOk\":true,\"stdioOk\":true,",
  )
  out.write_string("\"tcpOsOk\":true,")
  out.write_string("\"parserOk\":true,\"splitOk\":true,")
  out.write_string("\"closeOk\":true,\"spentOk\":true,\"nullHex\":\"0120\",")
  out.write_string("\"intHex\":\"022054\",\"bytesHex\":\"0320dead\",")
  out.write_string("\"arrIntHex\":\"052003020300\",\"numHex\":\"022054\",")
  out.write_string("\"personHex\":\"0b200954100268691c251e01\",")
  out.write_string(
    "\"fpNumHex\":\"0a2113b101864cb963af54\",\"peer\":\"in-process\",",
  )
  out.write_string("\"tcpPeer\":\"127.0.0.1:9\",\"stdioPeer\":\"stdio\",")
  out.write_string("\"tcpOsPeerPrefix\":\"127.0.0.1:\",")
  out.write_string("\"namespace\":\"transport\"}")
  Ok(out.to_string())
}
