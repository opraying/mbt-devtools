///|
/// Value-level secret redaction helpers for DevTools `Diagnostics`,
/// `ProtocolStats`, `EffectUI` model snapshots, and `WatchTrees` attributes.
/// Consumes `@reactive.Redacted[String]` so secrets never leak over RPC or WS.

///|
fn ascii_lower_norm(s : String) -> String {
  let sb = StringBuilder()
  for ch in s {
    let code = ch.to_int()
    if code >= 65 && code <= 90 {
      sb.write_char((code + 32).unsafe_to_char())
    } else if code == 45 {
      sb.write_char('_')
    } else {
      sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
/// Return whether `key` names a sensitive secret/credential field
/// (case-insensitive, matching hyphenated/underscored variants).
pub fn is_sensitive_key(key : String) -> Bool {
  let norm = ascii_lower_norm(key)
  norm.contains("token") ||
  norm.contains("secret") ||
  norm.contains("password") ||
  norm.contains("passwd") ||
  norm.contains("api_key") ||
  norm.contains("apikey") ||
  norm.contains("authorization") ||
  norm.contains("cookie") ||
  norm.contains("bearer") ||
  norm.contains("credential") ||
  norm.contains("private_key")
}

///|
/// Return `"[redacted]"` via `@reactive.Redacted::to_string` when `key` is
/// sensitive; otherwise expose the plain value.
pub fn redact_sensitive_value(
  key : String,
  raw : @reactive.Redacted[String],
) -> String {
  if is_sensitive_key(key) {
    raw.to_string()
  } else {
    raw.expose()
  }
}

///|
/// Scrub sensitive key-value pairs in place order, replacing sensitive values
/// with `"[redacted]"` while preserving non-sensitive entries intact.
pub fn redact_sensitive_pairs(
  pairs : Array[(String, String)],
) -> Array[(String, String)] {
  let out : Array[(String, String)] = Array(capacity=pairs.length())
  for pair in pairs {
    let (k, v) = pair
    let scrubbed = redact_sensitive_value(k, @reactive.Redacted::new(v))
    out.push((k, scrubbed))
  }
  out
}

///|
/// Recursively redact any JSON object fields whose keys satisfy `is_sensitive_key`.
pub fn redact_json_value(key : String, val : Json) -> Json {
  match val {
    Object(obj) => {
      let out : Map[String, Json] = Map([])
      for k, v in obj {
        out[k] = redact_json_value(k, v)
      }
      Json::object(out)
    }
    Array(items) => {
      let out : Array[Json] = Array(capacity=items.length())
      for item in items {
        out.push(redact_json_value(key, item))
      }
      Json::array(out)
    }
    String(s) =>
      if key != "" && is_sensitive_key(key) {
        Json::string(@reactive.Redacted::new(s).to_string())
      } else {
        val
      }
    Null => Json::null()
    _ =>
      if key != "" && is_sensitive_key(key) {
        Json::string(@reactive.redacted_placeholder)
      } else {
        val
      }
  }
}

///|
/// Scrub sensitive fields from a JSON text payload if valid JSON; otherwise
/// return the original string untouched.
pub fn redact_json_text(raw : String) -> String {
  let parsed = @json.parse(raw) catch { _ => return raw }
  redact_json_value("", parsed).stringify()
}

///|
fn redact_pairs_json(pairs : Array[(String, String)]) -> Json {
  let obj : Map[String, Json] = Map([])
  for pair in redact_sensitive_pairs(pairs) {
    obj[pair.0] = Json::string(pair.1)
  }
  Json::object(obj)
}
