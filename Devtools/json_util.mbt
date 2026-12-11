///|
/// Minimal JSON field helpers for DevTools native smoke (moved with rpc).

///|
fn parse_uint_prefix(s : String) -> UInt32? {
  if s.length() == 0 {
    return None
  }
  let mut val = 0U
  let mut i = 0
  let mut any = false
  while i < s.length() {
    let c = s[i]
    let d = c.to_int() - '0'.to_int()
    if d < 0 || d > 9 {
      break
    }
    any = true
    val = val * 10U + d.reinterpret_as_uint()
    i = i + 1
  }
  if any {
    Some(val)
  } else {
    None
  }
}

///|
fn json_string_field(json : String, name : String) -> String? {
  let needle = "\"" + name + "\""
  match json.find(needle) {
    None => None
    Some(at) => {
      let mut i = at + needle.length()
      while i < json.length() && (json[i] == ' ' || json[i] == '\t') {
        i = i + 1
      }
      if i >= json.length() || json[i] != ':' {
        return None
      }
      i = i + 1
      while i < json.length() && (json[i] == ' ' || json[i] == '\t') {
        i = i + 1
      }
      if i >= json.length() || json[i] != '"' {
        return None
      }
      i = i + 1
      let start = i
      while i < json.length() {
        let c = json[i]
        if c == '\\' {
          i = i + 2
          continue
        }
        if c == '"' {
          return Some(json[start:i].to_owned())
        }
        i = i + 1
      }
      None
    }
  }
}

///|
fn json_int_field(json : String, name : String) -> Int32? {
  let needle = "\"" + name + "\""
  match json.find(needle) {
    None => None
    Some(at) => {
      let mut i = at + needle.length()
      while i < json.length() && (json[i] == ' ' || json[i] == '\t') {
        i = i + 1
      }
      if i >= json.length() || json[i] != ':' {
        return None
      }
      i = i + 1
      while i < json.length() && (json[i] == ' ' || json[i] == '\t') {
        i = i + 1
      }
      match parse_uint_prefix(json[i:].to_owned()) {
        None => None
        Some(v) => Some(v.reinterpret_as_int())
      }
    }
  }
}
