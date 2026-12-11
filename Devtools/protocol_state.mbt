///|
/// Process-wide Memory state for Console / Stats / Session / Tape / Log /
/// Reveal protocol groups (macOS SchemaServe).

///|
pub(all) struct ConsoleMsgMem {
  seq : Int32
  level : String
  text : String
  timestamp_ms : Double
  source : String
}

///|
struct ProtocolConsole {
  mut next_seq : Int32
  mut messages : Array[ConsoleMsgMem]
}

///|
struct ProtocolStats {
  app : String
  mut frame : Int32
  mut nodes : Int32
  mut tape_len : Int32
  mut paused : Bool
  entries : Array[(String, String)]
}

///|
struct ProtocolSession {
  id : String
  app_name : String
  platform : String
  alive : Bool
}

///|
struct ProtocolTape {
  mut paused : Bool
  mut len : Int32
  mut at : Int32
}

///|
struct ProtocolLog {
  mut lines : Array[String]
}

///|
struct ProtocolReveal {
  mut path : String
}

///|
struct ProtocolState {
  console : ProtocolConsole
  mut stats : ProtocolStats
  sessions : Array[ProtocolSession]
  tape : ProtocolTape
  log : ProtocolLog
  reveal : ProtocolReveal
}

///|
let protocol_state : ProtocolState = {
  console: { next_seq: 1, messages: [], },
  stats: {
    app: "moon:primary",
    frame: 0,
    nodes: 0,
    tape_len: 0,
    paused: false,
    entries: [],
  },
  sessions: [
    { id: "mem-1", app_name: "moon:primary", platform: "macos", alive: true, },
  ],
  tape: { paused: false, len: 0, at: 0, },
  log: { lines: [], },
  reveal: { path: "", },
}

///|
pub fn protocol_console_push(
  level : String,
  text : String,
  source~ : String = "console",
) -> ConsoleMsgMem {
  let seq = protocol_state.console.next_seq
  protocol_state.console.next_seq = seq + 1
  let msg = { seq, level, text, timestamp_ms: 0.0, source, }
  protocol_state.console.messages.push(msg)
  // Cap history ~200 like Rust.
  if protocol_state.console.messages.length() > 200 {
    let rest : Array[ConsoleMsgMem] = []
    let start = protocol_state.console.messages.length() - 200
    let mut i = start
    while i < protocol_state.console.messages.length() {
      rest.push(protocol_state.console.messages[i])
      i = i + 1
    }
    protocol_state.console.messages = rest
  }
  native_notify_console(msg)
  msg
}

///|
pub fn protocol_console_clear() -> Unit {
  protocol_state.console.messages = []
}

///|
pub fn protocol_console_history() -> Array[ConsoleMsgMem] {
  protocol_state.console.messages
}

///|
/// Ingest CDP / bus lines into Console Memory.
pub fn protocol_ingest_bus_line(line : String) -> Unit {
  if line.contains("\"method\":\"Runtime.consoleAPICalled\"") {
    let level = match json_string_field(line, "type") {
      None => "log"
      Some(t) => t
    }
    let text = match json_string_field(line, "text") {
      None =>
        match json_string_field(line, "value") {
          None => ""
          Some(v) => v
        }
      Some(t) => t
    }
    let _ = protocol_console_push(level, text, source="console")
    return
  }
  if line.contains("\"method\":\"Runtime.exceptionThrown\"") ||
    (
      line.contains("\"method\":\"Debugger.paused\"") &&
      line.contains("exception")
    ) {
    let text = match json_string_field(line, "text") {
      None => "exception"
      Some(t) => t
    }
    let _ = protocol_console_push("error", text, source="exception")
  }
}

///|
pub fn protocol_stats_note_frame(frame : Int32, nodes : Int32) -> Unit {
  protocol_state.stats.frame = frame
  protocol_state.stats.nodes = nodes
  protocol_state.stats.tape_len = protocol_state.tape.len
  protocol_state.stats.paused = protocol_state.tape.paused || debug_paused()
  native_notify_stats()
}

///|
pub fn protocol_stats_sync_tape(tape_len : Int32, paused : Bool) -> Unit {
  protocol_state.tape.len = tape_len
  protocol_state.tape.paused = paused
  protocol_state.stats.tape_len = tape_len
  protocol_state.stats.paused = paused || debug_paused()
  native_notify_stats()
}

///|
pub fn protocol_stats_sample() -> ProtocolStats {
  protocol_state.stats
}

///|
pub fn protocol_stats_set_entry(key : String, value : String) -> Unit {
  let safe_value = redact_sensitive_value(key, @reactive.Redacted::new(value))
  // Rebuild entries array (field is non-mut for check).
  let next : Array[(String, String)] = []
  let mut replaced = false
  let mut i = 0
  while i < protocol_state.stats.entries.length() {
    let (k, v) = protocol_state.stats.entries[i]
    if k == key {
      next.push((key, safe_value))
      replaced = true
    } else {
      next.push((k, v))
    }
    i = i + 1
  }
  if !replaced {
    next.push((key, safe_value))
  }
  // stats.entries is immutable field — replace whole stats via note.
  let s = protocol_state.stats
  protocol_state.stats = {
    app: s.app,
    frame: s.frame,
    nodes: s.nodes,
    tape_len: s.tape_len,
    paused: s.paused,
    entries: next,
  }
}

///|
pub fn protocol_sessions() -> Array[ProtocolSession] {
  protocol_state.sessions
}

///|
pub fn protocol_tape() -> ProtocolTape {
  protocol_state.tape
}

///|
pub fn protocol_tape_pause(on : Bool) -> Unit {
  protocol_state.tape.paused = on
  protocol_state.stats.paused = on || debug_paused()
  native_notify_tape(if on { "paused" } else { "resumed" })
}

///|
pub fn protocol_tape_step() -> Unit {
  protocol_state.tape.at = protocol_state.tape.at + 1
  if protocol_state.tape.at > protocol_state.tape.len {
    protocol_state.tape.len = protocol_state.tape.at
  }
  native_notify_tape("step")
}

///|
pub fn protocol_log_append(line : String) -> Unit {
  protocol_state.log.lines.push(line)
  if protocol_state.log.lines.length() > 500 {
    let rest : Array[String] = []
    let start = protocol_state.log.lines.length() - 500
    let mut i = start
    while i < protocol_state.log.lines.length() {
      rest.push(protocol_state.log.lines[i])
      i = i + 1
    }
    protocol_state.log.lines = rest
  }
  native_notify_log(line)
}

///|
pub fn protocol_log_lines() -> Array[String] {
  protocol_state.log.lines
}

///|
pub fn protocol_reveal_set(path : String) -> Unit {
  protocol_state.reveal.path = path
  native_notify_reveal(path)
}

///|
pub fn protocol_reveal_path() -> String {
  protocol_state.reveal.path
}
