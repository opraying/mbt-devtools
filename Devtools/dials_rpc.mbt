///|
/// Remote live tuning: serves an `opraying/devtools/Dials` store over the
/// devtools RPC surface.
///
/// Unary tags (JSON in / JSON out, same framing as other extended unaries):
/// - `GetDials` → `DialSnapshot` JSON; marks a remote console as attached.
/// - `DialCommand` ← `DialCommand` JSON (+ optional `client`) →
///   `{ok, changed, error?, revision}`.
/// - `DetachDials` → releases the attached-console marker.
///
/// Push: `DialsChanged` notifications on topic `dials` carry the full
/// snapshot JSON, coalesced to at most one per host poll.

///|
pub let dials_topic : String = "dials"

///|
pub let dials_changed_tag : String = "DialsChanged"

///|
pub struct DevtoolsDials {
  store : @dials.DialStore
  priv dirty : Ref[Bool]
  /// Only high-rate changes (samples, drags, playback) are pending.
  priv hot_only : Ref[Bool]
  priv mut last_push_ms : Double
  priv mut release_watcher : (() -> Unit)?
  priv mut unsub : (() -> Unit)?
}

///|
/// Minimum spacing of pushes caused only by high-rate changes.
let dials_hot_push_interval_ms : Double = 50.0

///|
pub fn DevtoolsDials::new(store : @dials.DialStore) -> DevtoolsDials {
  let dirty = Ref(false)
  let hot_only = Ref(false)
  let unsub = store.subscribe(fn(ev) {
    let hot = match (ev.kind, ev.phase) {
      (Sampled, _) => true
      (ValueChanged, Begin | Update) => true
      _ => false
    }
    if !dirty.val {
      hot_only.val = hot
    } else if !hot {
      hot_only.val = false
    }
    dirty.val = true
  })
  {
    store,
    dirty,
    hot_only,
    last_push_ms: -1.0e9,
    release_watcher: None,
    unsub: Some(unsub),
  }
}

///|
fn DevtoolsDials::attach(self : DevtoolsDials) -> Unit {
  if self.release_watcher is None {
    self.release_watcher = Some(self.store.add_remote_watcher())
  }
}

///|
/// Drop the attached-console marker (no remote peers left).
pub fn DevtoolsDials::detach(self : DevtoolsDials) -> Unit {
  match self.release_watcher {
    Some(f) => {
      self.release_watcher = None
      f()
    }
    None => ()
  }
}

///|
/// Whether a remote console has fetched the dials and not detached.
pub fn DevtoolsDials::attached(self : DevtoolsDials) -> Bool {
  self.release_watcher is Some(_)
}

///|
pub fn DevtoolsDials::snapshot_json(self : DevtoolsDials) -> String {
  self.store.snapshot().to_json().stringify()
}

///|
/// Handle a dials unary; `None` for tags this service does not own.
pub fn DevtoolsDials::handle_unary(
  self : DevtoolsDials,
  tag : String,
  payload : Bytes,
) -> Result[Bytes, String]? {
  match tag {
    "GetDials" => {
      self.attach()
      Some(encode_extended_json_exit(self.snapshot_json()))
    }
    "DetachDials" => {
      self.detach()
      Some(encode_extended_json_exit("{\"ok\":true}"))
    }
    "DialCommand" => {
      let req = decode_extended_json_payload(payload)
      let client = match req {
        Object(m) =>
          match m.get("client") {
            Some(String(s)) if s != "" => s
            _ => "devtools"
          }
        _ => "devtools"
      }
      let out : Map[String, Json] = Map([])
      match @dials.DialCommand::from_json(req) {
        Ok(cmd) =>
          match self.store.apply_command(cmd, source=Remote(client)) {
            Ok(changed) => {
              out["ok"] = Json::boolean(true)
              out["changed"] = Json::boolean(changed)
            }
            Err(e) => {
              out["ok"] = Json::boolean(false)
              out["changed"] = Json::boolean(false)
              out["error"] = Json::string(e)
            }
          }
        Err(e) => {
          out["ok"] = Json::boolean(false)
          out["changed"] = Json::boolean(false)
          out["error"] = Json::string(e)
        }
      }
      out["revision"] = Json::number(self.store.revision().to_double())
      Some(encode_extended_json_exit(Json::object(out).stringify()))
    }
    _ => None
  }
}

///|
/// Snapshot JSON when the store changed since the last call (frame-coalesced push).
pub fn DevtoolsDials::take_changed(self : DevtoolsDials) -> String? {
  if !self.dirty.val {
    return None
  }
  self.dirty.val = false
  self.hot_only.val = false
  Some(self.snapshot_json())
}

///|
/// Like `take_changed`, but coalesces high-rate changes (monitor samples,
/// drag updates, playback) to one push per 50 ms; structural changes and
/// commits push immediately.
pub fn DevtoolsDials::take_changed_at(
  self : DevtoolsDials,
  now_ms : Double,
) -> String? {
  if !self.dirty.val {
    return None
  }
  if self.hot_only.val &&
    now_ms - self.last_push_ms < dials_hot_push_interval_ms {
    return None
  }
  self.last_push_ms = now_ms
  self.take_changed()
}

///|
pub fn DevtoolsDials::close(self : DevtoolsDials) -> Unit {
  self.detach()
  match self.unsub {
    Some(f) => {
      self.unsub = None
      f()
    }
    None => ()
  }
}

///|
/// Route dials unaries through `hub`, falling back to `fallback` for other tags.
pub fn DevtoolsDials::install(
  self : DevtoolsDials,
  hub : DevtoolsHub,
  fallback : (String, Bytes) -> Result[Bytes, String]?,
) -> Unit {
  hub.set_extended_handler(
    Some(fn(tag, payload) {
      match self.handle_unary(tag, payload) {
        Some(r) => Some(r)
        None => fallback(tag, payload)
      }
    }),
  )
}
