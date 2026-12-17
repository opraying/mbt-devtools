///|
/// Round-trip panel values back into source: plain JSON value maps and
/// MoonBit builder code that reproduces a panel with its current values as
/// defaults.

///|
fn plain_json(v : DialValue) -> Json {
  match v {
    Num(n) => Json::number(n)
    BoolVal(b) => Json::boolean(b)
    StrVal(s) => Json::string(s)
  }
}

///|
/// `{ path: value }` of a panel view (only modified values when requested).
pub fn DialPanel::values_json(
  self : DialPanel,
  only_modified~ : Bool = false,
) -> Json {
  let m : Map[String, Json] = Map([])
  for c in flatten_controls(self.controls) {
    match (c.default_value, self.value(c.path)) {
      (Some(d), Some(v)) if !only_modified || v != d =>
        m.set(c.path, plain_json(v))
      _ => ()
    }
  }
  Json::object(m)
}

///|
/// `{ path: value }` for a registered panel (only modified values when requested).
pub fn DialStore::export_json(
  self : DialStore,
  panel_id : String,
  only_modified~ : Bool = false,
) -> Json {
  match self.panel(panel_id) {
    Some(p) => p.values_json(only_modified~)
    None => Json::object(Map([]))
  }
}

///|
/// Apply a `{ path: value }` map as a single undo step. Returns the number of
/// values accepted (unknown paths and invalid values are skipped).
pub fn DialStore::import_json(
  self : DialStore,
  panel_id : String,
  json : Json,
  source~ : DialSource = Local,
) -> Int32 {
  guard json is Object(m) else { return 0 }
  guard self.states.get(panel_id) is Some(st) else { return 0 }
  let next = st.values.copy()
  let mut accepted = 0
  for path, j in m {
    match (st.index.get(path), DialValue::from_json(j)) {
      (Some(c), Ok(v)) =>
        match normalize_dial_value(c, v) {
          Ok(n) => {
            next.set(path, n)
            accepted += 1
          }
          Err(_) => ()
        }
      _ => ()
    }
  }
  ignore(self.replace_values(panel_id, st, next, source))
  accepted
}

///|
fn mbt_string(s : String) -> String {
  let buf = StringBuilder()
  buf.write_char('"')
  for ch in s {
    match ch {
      '"' => buf.write_string("\\\"")
      '\\' => buf.write_string("\\\\")
      '\n' => buf.write_string("\\n")
      _ => buf.write_char(ch)
    }
  }
  buf.write_char('"')
  buf.to_string()
}

///|
fn mbt_num(n : Double) -> String {
  let s = n.to_string()
  if s.contains(".") || s.contains("e") || s.contains("N") || s.contains("I") {
    s
  } else {
    s + ".0"
  }
}

///|
fn emit_controls(
  buf : StringBuilder,
  p : DialPanel,
  controls : Array[DialControlMeta],
  prefix : String,
  indent : String,
  pkg : String,
) -> Unit {
  for c in controls {
    let key = if prefix == "" {
      c.path
    } else {
      c.path.clamped_view(start=prefix.length() + 1).to_owned()
    }
    let cur = p.value(c.path)
    let label_arg = if c.label == format_label(key) {
      ""
    } else {
      ", label=" + mbt_string(c.label)
    }
    let widget_arg = if c.widget == "" {
      ""
    } else {
      ", widget=" + mbt_string(c.widget)
    }
    // attrs a constructor argument already carries are not repeated
    let consumed = match c.kind {
      Monitor(..) => ["decimals", "history"]
      Color(..) => ["gradient"]
      _ => []
    }
    let extra = c.attrs.filter(fn(kv) { !consumed.contains(kv.0) })
    let attrs_suffix = if extra.length() == 0 {
      ""
    } else {
      ".with_attrs([" +
      extra
      .map(fn(kv) { "(\{mbt_string(kv.0)}, \{mbt_string(kv.1)})" })
      .join(", ") +
      "])"
    }
    let unit_arg = if c.unit == "" {
      ""
    } else {
      ", unit=" + mbt_string(c.unit)
    }
    buf.write_string(indent)
    match (c.kind, cur) {
      (Slider(min~, max~, step~), Some(Num(v))) =>
        buf.write_string(
          "@\{pkg}.slider(\{mbt_string(key)}, \{mbt_num(v)}, min=\{mbt_num(min)}, max=\{mbt_num(max)}, step=\{mbt_num(step)}\{unit_arg}\{label_arg}\{widget_arg}),\n",
        )
      (Toggle, Some(BoolVal(b))) =>
        buf.write_string(
          "@\{pkg}.toggle(\{mbt_string(key)}, \{b}\{label_arg}),\n",
        )
      (Color(alpha~), Some(StrVal(s))) => {
        let alpha_arg = if alpha { ", alpha=true" } else { "" }
        let gradient_arg = if c.attr_bool("gradient") {
          ", gradient=true"
        } else {
          ""
        }
        buf.write_string(
          "@\{pkg}.color(\{mbt_string(key)}, \{mbt_string(s)}\{alpha_arg}\{gradient_arg}\{label_arg}),\n",
        )
      }
      (Select(options), Some(StrVal(s))) => {
        let opts = options
          .map(fn(o) { "(\{mbt_string(o.value)}, \{mbt_string(o.label)})" })
          .join(", ")
        buf.write_string(
          "@\{pkg}.select(\{mbt_string(key)}, \{mbt_string(s)}, [\{opts}]\{label_arg}\{widget_arg}),\n",
        )
      }
      (Text(..), Some(StrVal(s))) =>
        buf.write_string(
          "@\{pkg}.text(\{mbt_string(key)}, \{mbt_string(s)}\{label_arg}\{widget_arg}),\n",
        )
      (Action, _) =>
        buf.write_string("@\{pkg}.action(\{mbt_string(key)}\{label_arg}),\n")
      (Monitor(min~, max~), _) => {
        let bound = fn(name : String, v : Double?) {
          match v {
            Some(x) => ", \{name}=\{mbt_num(x)}"
            None => ""
          }
        }
        let decimals = c.attr_num("decimals", 2.0).to_int()
        let history = c.attr_num("history", 60.0).to_int()
        let decimals_arg = if decimals == 2 {
          ""
        } else {
          ", decimals=\{decimals}"
        }
        let history_arg = if history == 60 {
          ""
        } else {
          ", history=\{history}"
        }
        buf.write_string(
          "@\{pkg}.monitor(\{mbt_string(key)}\{bound("min", min)}\{bound("max", max)}\{unit_arg}\{decimals_arg}\{history_arg}\{label_arg}),\n",
        )
      }
      (Folder(children, default_open~), _) => {
        buf.write_string("@\{pkg}.folder(\{mbt_string(key)}, [\n")
        emit_controls(buf, p, children, c.path, indent + "  ", pkg)
        let open_arg = if default_open { "" } else { ", open=false" }
        buf.write_string(indent + "]\{open_arg}\{label_arg}\{widget_arg}),\n")
      }
      _ => buf.write_string("// \{c.path}: no value\n")
    }
    if attrs_suffix != "" {
      // splice the suffix before the entry's trailing ",\n"
      let text = buf.to_string()
      if text.has_suffix("),\n") {
        let body = text.clamped_view(end=text.length() - 2).to_owned()
        buf.reset()
        buf.write_string(body)
        buf.write_string(attrs_suffix + ",\n")
      }
    }
  }
}

///|
/// MoonBit builder source that re-creates the panel with its *current* values
/// as defaults (paste back into code after tuning).
pub fn DialPanel::to_mbt(self : DialPanel, pkg~ : String = "dials") -> String {
  let buf = StringBuilder()
  buf.write_string(
    "@\{pkg}.panel(\{mbt_string(self.id)}, \{mbt_string(self.name)}, [\n",
  )
  emit_controls(buf, self, self.controls, "", "  ", pkg)
  buf.write_string("])\n")
  buf.to_string()
}

///|
pub fn DialStore::export_mbt(
  self : DialStore,
  panel_id : String,
  pkg~ : String = "dials",
) -> String {
  match self.panel(panel_id) {
    Some(p) => p.to_mbt(pkg~)
    None => ""
  }
}
