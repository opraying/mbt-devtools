///|
/// Remote Dials console client (`native + js`): connects to a devtools host,
/// mirrors its Dials snapshot from `GetDials` + `DialsChanged` pushes, and
/// sends `DialCommand`s with an optimistic local update for value edits.
/// Drive it with `poll()` from the console's frame loop or timer.

///|
pub struct DevtoolsDialsClient {
  priv client : WsDevtoolsClient
  client_name : String
  priv mut connected : Bool
  priv mut failed : String
  priv mut snapshot : @dials.DialSnapshot?
  priv mut seq : Int32
  priv pending : Map[String, String]
  priv listeners : Map[Int32, () -> Unit]
  priv mut next_listener : Int32
  priv mut last_error : String
}

///|
/// WebSocket path subscribing to dials pushes only (no frame credits).
pub let dials_ws_path : String = "/devtools?push=1&topics=dials"

///|
pub fn DevtoolsDialsClient::connect(
  host~ : String = "127.0.0.1",
  port~ : Int32 = default_devtools_port,
  client_name~ : String = "dials-console",
) -> Result[DevtoolsDialsClient, String] {
  match WsDevtoolsClient::connect(host~, port~, path=dials_ws_path) {
    Ok(client) =>
      Ok({
        client,
        client_name,
        connected: false,
        failed: "",
        snapshot: None,
        seq: 0,
        pending: Map([]),
        listeners: Map([]),
        next_listener: 0,
        last_error: "",
      })
    Err(e) => Err(e)
  }
}

///|
pub fn DevtoolsDialsClient::is_connected(self : DevtoolsDialsClient) -> Bool {
  self.connected
}

///|
/// Last transport / command error (empty when none).
pub fn DevtoolsDialsClient::last_error(self : DevtoolsDialsClient) -> String {
  self.last_error
}

///|
/// Latest mirrored snapshot (`None` until the first `GetDials` reply).
pub fn DevtoolsDialsClient::snapshot(
  self : DevtoolsDialsClient,
) -> @dials.DialSnapshot? {
  self.snapshot
}

///|
pub fn DevtoolsDialsClient::panels(
  self : DevtoolsDialsClient,
) -> Array[@dials.DialPanel] {
  match self.snapshot {
    Some(s) => s.to_panels()
    None => []
  }
}

///|
/// Register a change listener; returns the disposer.
pub fn DevtoolsDialsClient::on_change(
  self : DevtoolsDialsClient,
  f : () -> Unit,
) -> () -> Unit {
  let id = self.next_listener
  self.next_listener = id + 1
  self.listeners[id] = f
  fn() { self.listeners.remove(id) }
}

///|
fn DevtoolsDialsClient::emit(self : DevtoolsDialsClient) -> Unit {
  for _, f in self.listeners {
    f()
  }
}

///|
fn DevtoolsDialsClient::request(
  self : DevtoolsDialsClient,
  tag : String,
  json : Json,
) -> Result[Unit, String] {
  self.seq = self.seq + 1
  let id = "dials-\{self.seq}"
  let payload = match
    @rpc.schema_binary_encode_layout(
      diagnostics_query_request(),
      @rpc.SchemaBinaryValue::Str(json.stringify()),
    ) {
    Ok(p) => p
    Err(e) => return Err(e)
  }
  let wire : @rpc.RpcWireMessage = @rpc.RpcWireMessage::Request({
    id: String(id),
    tag,
    payload,
    headers: [],
    is_notification: false,
    trace_id: None,
    span_id: None,
    sampled: None,
  })
  let frame = match wire.encode() {
    Ok(f) => f
    Err(e) => return Err(e)
  }
  match self.client.send_wire_frame(frame) {
    Ok(_) => {
      self.pending[id] = tag
      Ok(())
    }
    Err(e) => Err(e)
  }
}

///|
/// Ask the host for a fresh snapshot.
pub fn DevtoolsDialsClient::refresh(self : DevtoolsDialsClient) -> Unit {
  if self.connected {
    match self.request("GetDials", Json::object(Map([]))) {
      Ok(_) => ()
      Err(e) => self.last_error = e
    }
  }
}

///|
fn apply_optimistic(
  snap : @dials.DialSnapshot,
  cmd : @dials.DialCommand,
) -> @dials.DialSnapshot? {
  guard cmd is SetValue(panel_id~, path~, value~, ..) else { return None }
  let mut hit = false
  let values = snap.values.map(fn(row) {
    if row.panel_id == panel_id && row.path == path {
      hit = true
      { ..row, value, }
    } else {
      row
    }
  })
  if hit {
    Some({ ..snap, values, })
  } else {
    None
  }
}

///|
/// Send a command to the host. Value edits update the local mirror at once;
/// the host's `DialsChanged` push then reconciles (clamping, undo state).
pub fn DevtoolsDialsClient::send(
  self : DevtoolsDialsClient,
  cmd : @dials.DialCommand,
) -> Result[Bool, String] {
  if !self.connected {
    return Err("not connected")
  }
  let body = match cmd.to_json() {
    Object(m) => {
      let copy = m.copy()
      copy["client"] = Json::string(self.client_name)
      Json::object(copy)
    }
    other => other
  }
  match self.request("DialCommand", body) {
    Ok(_) => ()
    Err(e) => {
      self.last_error = e
      return Err(e)
    }
  }
  match self.snapshot {
    Some(s) =>
      match apply_optimistic(s, cmd) {
        Some(next) => {
          self.snapshot = Some(next)
          self.emit()
        }
        None => ()
      }
    None => ()
  }
  Ok(true)
}

///|
fn decode_dials_exit(hole : Bytes) -> Result[Json, String] {
  match @rpc.schema_binary_decode_layout(diagnostics_snapshot_exit(), hole) {
    Ok(@rpc.SchemaBinaryValue::ExitOk(@rpc.SchemaBinaryValue::Str(s))) =>
      Ok(@json.parse(s)) catch {
        e => Err("bad dials reply: \{e}")
      }
    Ok(_) => Err("unexpected dials reply")
    Err(e) => Err(e)
  }
}

///|
fn DevtoolsDialsClient::accept_snapshot(
  self : DevtoolsDialsClient,
  json : Json,
) -> Bool {
  match @dials.DialSnapshot::from_json(json) {
    Ok(s) => {
      let changed = match self.snapshot {
        Some(prev) => prev != s
        None => true
      }
      self.snapshot = Some(s)
      changed
    }
    Err(e) => {
      self.last_error = e
      false
    }
  }
}

///|
/// Pump the socket: completes the handshake (then fetches the snapshot),
/// applies replies and pushes. Returns true when the mirror changed.
pub fn DevtoolsDialsClient::poll(self : DevtoolsDialsClient) -> Bool {
  if self.failed != "" {
    return false
  }
  let mut changed = false
  if !self.connected {
    match self.client.poll_connect() {
      Ok(true) => {
        self.connected = true
        self.refresh()
        changed = true
      }
      Ok(false) => return false
      Err(e) => {
        self.failed = e
        self.last_error = e
        self.emit()
        return true
      }
    }
  }
  let frames = match self.client.poll_wire_frames() {
    Ok(fs) => fs
    Err(e) => {
      self.failed = e
      self.last_error = e
      self.connected = false
      self.emit()
      return true
    }
  }
  for f in frames {
    match @rpc.RpcWireMessage::decode(f) {
      Ok(Exit(id, hole)) => {
        let key = match id {
          String(s) => s
          Number(n) => n.to_string()
        }
        match self.pending.get(key) {
          Some(tag) => {
            self.pending.remove(key)
            match decode_dials_exit(hole) {
              Ok(json) =>
                if tag == "GetDials" {
                  if self.accept_snapshot(json) {
                    changed = true
                  }
                } else if json is Object(m) &&
                  m.get("ok") is Some(False) &&
                  m.get("error") is Some(String(e)) {
                  self.last_error = e
                  changed = true
                }
              Err(e) => {
                self.last_error = e
                changed = true
              }
            }
          }
          None => ()
        }
      }
      Ok(Request(req)) =>
        if req.is_notification && req.tag == dials_changed_tag {
          let text = @utf8.decode_lossy(req.payload[:])
          let parsed : Json? = Some(@json.parse(text)) catch { _ => None }
          match parsed {
            Some(json) => if self.accept_snapshot(json) { changed = true }
            None => ()
          }
        }
      _ => ()
    }
  }
  if changed {
    self.emit()
  }
  changed
}

///|
/// Detach from the host (clears its remote-attached marker) and close.
pub fn DevtoolsDialsClient::close(self : DevtoolsDialsClient) -> Unit {
  if self.connected {
    ignore(self.request("DetachDials", Json::object(Map([]))))
    ignore(self.client.flush())
  }
  self.connected = false
  self.client.close()
}
