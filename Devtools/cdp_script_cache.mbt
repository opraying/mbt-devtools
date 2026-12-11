///|
/// Bounded LRU cache of parsed script sources per debug target.
/// Keeps up to 64 scripts / 32 MiB of UTF-8 source bytes so the host can
/// answer `Debugger.getScriptSource` immediately while the guest/engine is
/// paused (ready for `@HermesRuntime.CdpSession` wiring in Slice D).

///|
pub const CDP_SCRIPT_CACHE_MAX_SCRIPTS : Int32 = 64

///|
pub const CDP_SCRIPT_CACHE_MAX_BYTES : Int32 = 32 * 1024 * 1024

///|
pub(all) struct CdpScriptEntry {
  script_id : String
  url : String
  source : String
  byte_length : Int32
}

///|
pub struct CdpScriptCache {
  max_scripts : Int32
  max_bytes : Int32
  mut total_bytes : Int32
  /// Ordered from least-recently-used (index 0) to most-recently-used (tail).
  mut entries : Array[CdpScriptEntry]
}

///|
pub fn CdpScriptCache::new(
  max_scripts~ : Int32 = CDP_SCRIPT_CACHE_MAX_SCRIPTS,
  max_bytes~ : Int32 = CDP_SCRIPT_CACHE_MAX_BYTES,
) -> CdpScriptCache {
  {
    max_scripts: if max_scripts < 0 {
      0
    } else {
      max_scripts
    },
    max_bytes: if max_bytes < 0 {
      0
    } else {
      max_bytes
    },
    total_bytes: 0,
    entries: [],
  }
}

///|
pub fn CdpScriptCache::len(self : CdpScriptCache) -> Int32 {
  self.entries.length()
}

///|
pub fn CdpScriptCache::total_bytes(self : CdpScriptCache) -> Int32 {
  self.total_bytes
}

///|
pub fn CdpScriptCache::max_scripts(self : CdpScriptCache) -> Int32 {
  self.max_scripts
}

///|
pub fn CdpScriptCache::max_bytes(self : CdpScriptCache) -> Int32 {
  self.max_bytes
}

///|
pub fn CdpScriptCache::clear(self : CdpScriptCache) -> Unit {
  self.entries = []
  self.total_bytes = 0
}

///|
pub fn CdpScriptCache::contains(
  self : CdpScriptCache,
  script_id : String,
) -> Bool {
  let mut i = 0
  while i < self.entries.length() {
    if self.entries[i].script_id == script_id {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn CdpScriptCache::remove_at(
  self : CdpScriptCache,
  index : Int32,
) -> CdpScriptEntry {
  let removed = self.entries[index]
  let next : Array[CdpScriptEntry] = []
  let mut i = 0
  while i < self.entries.length() {
    if i != index {
      next.push(self.entries[i])
    }
    i = i + 1
  }
  self.entries = next
  self.total_bytes = self.total_bytes - removed.byte_length
  removed
}

///|
fn CdpScriptCache::touch_at(
  self : CdpScriptCache,
  index : Int32,
) -> CdpScriptEntry {
  if index + 1 == self.entries.length() {
    return self.entries[index]
  }
  let entry = self.entries[index]
  let next : Array[CdpScriptEntry] = []
  let mut i = 0
  while i < self.entries.length() {
    if i != index {
      next.push(self.entries[i])
    }
    i = i + 1
  }
  next.push(entry)
  self.entries = next
  entry
}

///|
/// Insert or update a script entry, evicting least-recently-used entries to
/// respect both `max_scripts` (64) and `max_bytes` (32 MiB).
/// Returns `false` if `script_id` is empty or the single script exceeds `max_bytes`.
pub fn CdpScriptCache::put(
  self : CdpScriptCache,
  script_id : String,
  url : String,
  source : String,
) -> Bool {
  if script_id == "" || self.max_scripts <= 0 {
    return false
  }
  let byte_length = @utf8.encode(source).length()
  if byte_length > self.max_bytes {
    return false
  }
  let mut i = 0
  while i < self.entries.length() {
    if self.entries[i].script_id == script_id {
      let _ = self.remove_at(i)
      break
    }
    i = i + 1
  }
  while self.entries.length() > 0 &&
        (
          self.entries.length() >= self.max_scripts ||
          self.total_bytes + byte_length > self.max_bytes
        ) {
    let _ = self.remove_at(0)
  }
  if self.entries.length() >= self.max_scripts ||
    self.total_bytes + byte_length > self.max_bytes {
    return false
  }
  self.entries.push({ script_id, url, source, byte_length, })
  self.total_bytes = self.total_bytes + byte_length
  true
}

///|
/// Look up a script entry by `script_id` and mark it most-recently-used.
pub fn CdpScriptCache::get(
  self : CdpScriptCache,
  script_id : String,
) -> CdpScriptEntry? {
  let mut i = 0
  while i < self.entries.length() {
    if self.entries[i].script_id == script_id {
      return Some(self.touch_at(i))
    }
    i = i + 1
  }
  None
}

///|
pub fn CdpScriptCache::get_source(
  self : CdpScriptCache,
  script_id : String,
) -> String? {
  match self.get(script_id) {
    Some(entry) => Some(entry.source)
    None => None
  }
}

///|
/// Look up the newest cached entry matching `url` and mark it most-recently-used.
pub fn CdpScriptCache::get_by_url(
  self : CdpScriptCache,
  url : String,
) -> CdpScriptEntry? {
  let mut i = self.entries.length() - 1
  while i >= 0 {
    if self.entries[i].url == url {
      return Some(self.touch_at(i))
    }
    i = i - 1
  }
  None
}

///|
/// Snapshot metadata `(script_id, url, byte_length)` in LRU->MRU order without
/// mutating recency.
pub fn CdpScriptCache::scripts(
  self : CdpScriptCache,
) -> Array[(String, String, Int32)] {
  let out : Array[(String, String, Int32)] = []
  let mut i = 0
  while i < self.entries.length() {
    let e = self.entries[i]
    out.push((e.script_id, e.url, e.byte_length))
    i = i + 1
  }
  out
}

///|
/// Format a CDP JSON-RPC reply for `Debugger.getScriptSource` from cached source.
pub fn CdpScriptCache::answer_get_script_source_json(
  self : CdpScriptCache,
  id_json : String,
  script_id : String,
) -> String? {
  match self.get_source(script_id) {
    None => None
    Some(src) => {
      let encoded = Json::string(src).stringify()
      Some("{\"id\":\{id_json},\"result\":{\"scriptSource\":\{encoded}}}")
    }
  }
}
