///|
/// Browser WebSocket backend for `WsDevtoolsClient` (`--target js`, zero extra deps).
#external
priv type JsWsHandle

///|
#external
priv type JsU8View

///|
extern "js" fn js_ws_has_api() -> Bool =
  #|() => typeof WebSocket === "function"

///|
extern "js" fn js_ws_connect(
  url : String,
  on_open : () -> Unit,
  on_msg : (JsU8View) -> Unit,
  on_close : (String) -> Unit,
  on_error : (String) -> Unit,
) -> JsWsHandle =
  #|(url, onOpen, onMsg, onClose, onError) => {
  #|  if (typeof WebSocket !== "function") {
  #|    onError("WebSocket API unavailable in this JS environment");
  #|    return null;
  #|  }
  #|  try {
  #|    const ws = new WebSocket(url);
  #|    ws.binaryType = "arraybuffer";
  #|    ws.onopen = () => { onOpen(); };
  #|    ws.onmessage = (ev) => {
  #|      const d = ev && ev.data;
  #|      if (d instanceof ArrayBuffer) {
  #|        onMsg(new Uint8Array(d));
  #|      } else if (d instanceof Uint8Array) {
  #|        onMsg(d);
  #|      } else if (typeof Blob === "function" && d instanceof Blob && typeof d.arrayBuffer === "function") {
  #|        d.arrayBuffer().then((buf) => onMsg(new Uint8Array(buf))).catch(() => {});
  #|      }
  #|    };
  #|    ws.onclose = (ev) => {
  #|      const reason = ev && ev.reason ? String(ev.reason) : `code=${ev ? ev.code : 0}`;
  #|      onClose(reason);
  #|    };
  #|    ws.onerror = () => { onError(`WebSocket error (${url})`); };
  #|    return ws;
  #|  } catch (e) {
  #|    onError(String(e));
  #|    return null;
  #|  }
  #|}

///|
extern "js" fn js_ws_is_valid(ws : JsWsHandle) -> Bool =
  #|(ws) => Boolean(ws)

///|
extern "js" fn js_ws_send_bytes(ws : JsWsHandle, bytes : Bytes) -> Bool =
  #|(ws, bytes) => {
  #|  if (!ws || ws.readyState !== 1) return false;
  #|  try {
  #|    const u8 = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  #|    ws.send(u8);
  #|    return true;
  #|  } catch (_) {
  #|    return false;
  #|  }
  #|}

///|
extern "js" fn js_ws_close(ws : JsWsHandle) -> Unit =
  #|(ws) => {
  #|  if (!ws || typeof ws.close !== "function") return;
  #|  try { ws.close(); } catch (_) {}
  #|}

///|
extern "js" fn js_u8_len(arr : JsU8View) -> Int32 =
  #|(arr) => (arr && typeof arr.length === "number" ? arr.length | 0 : 0)

///|
extern "js" fn js_u8_at(arr : JsU8View, idx : Int32) -> Int32 =
  #|(arr, idx) => (arr ? (arr[idx] | 0) : 0)

///|
fn js_u8_view_to_bytes(arr : JsU8View) -> Bytes {
  let len = js_u8_len(arr)
  if len <= 0 {
    return Bytes::make(0, b'\x00')
  }
  Bytes::makei(len, fn(i) { (js_u8_at(arr, i) & 0xFF).to_byte() })
}

///|
priv struct WsClientBackend {
  mut handle : JsWsHandle?
  mut connected : Bool
  mut closed : Bool
  mut error : String?
  mut inbox : Array[Bytes]
  mut on_wake : (() -> Unit)?
}

///|
fn WsClientBackend::fire_wake(self : WsClientBackend) -> Unit {
  match self.on_wake {
    Some(cb) => cb()
    None => ()
  }
}

///|
fn WsClientBackend::connect(
  host : String,
  port : Int32,
  path : String,
) -> Result[WsClientBackend, String] {
  if !js_ws_has_api() {
    return Err("WebSocket API unavailable in this JS environment")
  }
  let norm_path = if path.has_prefix("/") { path } else { "/\{path}" }
  let url = "ws://\{host}:\{port}\{norm_path}"
  let st : WsClientBackend = {
    handle: None,
    connected: false,
    closed: false,
    error: None,
    inbox: [],
    on_wake: None,
  }
  let h = js_ws_connect(
    url,
    fn() {
      st.connected = true
      st.fire_wake()
    },
    fn(u8) {
      st.inbox.push(js_u8_view_to_bytes(u8))
      st.fire_wake()
    },
    fn(reason) {
      if st.error is None {
        st.error = Some("ws client connection closed: \{reason}")
      }
      st.closed = true
      st.fire_wake()
    },
    fn(msg) {
      st.error = Some(msg)
      st.fire_wake()
    },
  )
  if !js_ws_is_valid(h) {
    return Err(st.error.unwrap_or("WebSocket connect failed (\{url})"))
  }
  st.handle = Some(h)
  Ok(st)
}

///|
fn WsClientBackend::poll_connect(
  self : WsClientBackend,
) -> Result[Bool, String] {
  if self.connected {
    return Ok(true)
  }
  match self.error {
    Some(e) => Err(e)
    None => if self.closed { Err("ws client closed") } else { Ok(false) }
  }
}

///|
fn WsClientBackend::pending_outbound_bytes(_self : WsClientBackend) -> Int32 {
  0
}

///|
fn WsClientBackend::flush(self : WsClientBackend) -> Result[Unit, String] {
  if !self.connected {
    return Err(self.error.unwrap_or("ws client not connected"))
  }
  if self.closed {
    return Err(self.error.unwrap_or("ws client connection closed"))
  }
  Ok(())
}

///|
fn WsClientBackend::send_wire_frame(
  self : WsClientBackend,
  frame : Bytes,
) -> Result[Unit, String] {
  if !self.connected {
    return Err(self.error.unwrap_or("ws client not connected"))
  }
  match self.handle {
    None => Err("ws client not connected")
    Some(h) =>
      if js_ws_send_bytes(h, frame) {
        Ok(())
      } else {
        Err(self.error.unwrap_or("ws client send failed"))
      }
  }
}

///|
fn WsClientBackend::poll_wire_frames(
  self : WsClientBackend,
) -> Result[Array[Bytes], String] {
  if self.inbox.length() > 0 {
    let out = self.inbox
    self.inbox = []
    return Ok(out)
  }
  if self.closed {
    return Err(self.error.unwrap_or("ws client connection closed"))
  }
  if !self.connected {
    return Err(self.error.unwrap_or("ws client not connected"))
  }
  Ok([])
}

///|
fn WsClientBackend::set_on_wake(
  self : WsClientBackend,
  cb : (() -> Unit)?,
) -> Unit {
  self.on_wake = cb
}

///|
fn WsClientBackend::close(self : WsClientBackend) -> Unit {
  self.closed = true
  self.connected = false
  match self.handle {
    Some(h) => {
      js_ws_close(h)
      self.handle = None
    }
    None => ()
  }
}
