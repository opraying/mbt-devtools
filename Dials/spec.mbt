///|
/// Declarative builders for dial panels. Builders take a local key; `folder`
/// (and the composite builders built on it) qualify child paths as
/// `folder.child`.

///|
/// Registration unit: a panel id, display name, and its control tree.
pub(all) struct DialPanelSpec {
  id : String
  name : String
  controls : Array[DialControlMeta]
}

///|
pub fn panel(
  id : String,
  name : String,
  controls : Array[DialControlMeta],
) -> DialPanelSpec {
  { id, name, controls, }
}

///|
fn make(
  key : String,
  label : String?,
  kind : DialControlKind,
  default_value : DialValue?,
  widget : String?,
  unit : String?,
  description : String?,
) -> DialControlMeta {
  {
    path: key,
    label: label.unwrap_or(format_label(key)),
    kind,
    default_value,
    widget: widget.unwrap_or(""),
    unit: unit.unwrap_or(""),
    description: description.unwrap_or(""),
  }
}

///|
/// Numeric slider. Missing bounds are inferred from the default value
/// (`infer_range`); a missing step is inferred from the bounds.
pub fn slider(
  key : String,
  value : Double,
  min? : Double,
  max? : Double,
  step? : Double,
  label? : String,
  unit? : String,
  widget? : String,
  description? : String,
) -> DialControlMeta {
  let (imin, imax, istep) = infer_range(value)
  let lo = min.unwrap_or(imin)
  let hi = max.unwrap_or(imax)
  let st = match step {
    Some(s) => s
    None => if min is None && max is None { istep } else { infer_step(lo, hi) }
  }
  let v = clamp_dial_number(value, Some(lo), Some(hi), Some(st)).unwrap_or(lo)
  make(
    key,
    label,
    Slider(min=lo, max=hi, step=st),
    Some(Num(round_to_decimals(v, step_decimals(st)))),
    widget,
    unit,
    description,
  )
}

///|
/// Integer slider rendered as a stepper.
pub fn stepper(
  key : String,
  value : Int32,
  min~ : Int32,
  max~ : Int32,
  label? : String,
  unit? : String,
  description? : String,
) -> DialControlMeta {
  slider(
    key,
    value.to_double(),
    min=min.to_double(),
    max=max.to_double(),
    step=1.0,
    label?,
    unit?,
    widget="stepper",
    description?,
  )
}

///|
pub fn toggle(
  key : String,
  value : Bool,
  label? : String,
  description? : String,
) -> DialControlMeta {
  make(key, label, Toggle, Some(BoolVal(value)), None, None, description)
}

///|
pub fn text(
  key : String,
  value : String,
  placeholder? : String,
  label? : String,
  widget? : String,
  description? : String,
) -> DialControlMeta {
  make(
    key,
    label,
    Text(placeholder=placeholder.unwrap_or("")),
    Some(StrVal(value)),
    widget,
    None,
    description,
  )
}

///|
pub fn color(
  key : String,
  value : String,
  alpha~ : Bool = false,
  label? : String,
  description? : String,
) -> DialControlMeta {
  let v = if is_hex_color(value) { value.to_lower() } else { "#000000" }
  make(key, label, Color(alpha~), Some(StrVal(v)), None, None, description)
}

///|
/// Select from labelled options `(value, label)`. `widget` may force
/// `"segmented"` or `"menu"`; otherwise the view picks by option count.
pub fn select(
  key : String,
  value : String,
  options : Array[(String, String)],
  label? : String,
  widget? : String,
  description? : String,
) -> DialControlMeta {
  let opts = options.map(fn(o) { DialOption::{ value: o.0, label: o.1, } })
  let v = if opts.iter().any(fn(o) { o.value == value }) || opts.length() == 0 {
    value
  } else {
    opts[0].value
  }
  make(key, label, Select(opts), Some(StrVal(v)), widget, None, description)
}

///|
/// Select whose labels equal the values.
pub fn choice(
  key : String,
  value : String,
  options : Array[String],
  label? : String,
  widget? : String,
  description? : String,
) -> DialControlMeta {
  select(
    key,
    value,
    options.map(fn(o) { (o, o) }),
    label?,
    widget?,
    description?,
  )
}

///|
pub fn action(
  key : String,
  label? : String,
  description? : String,
) -> DialControlMeta {
  make(key, label, Action, None, None, None, description)
}

///|
fn prefix_paths(
  prefix : String,
  controls : Array[DialControlMeta],
) -> Array[DialControlMeta] {
  controls.map(fn(c) {
    let kind = match c.kind {
      Folder(children, default_open~) =>
        Folder(prefix_paths(prefix, children), default_open~)
      k => k
    }
    { ..c, path: prefix + "." + c.path, kind, }
  })
}

///|
/// Collapsible group. Child keys become `key.child` paths.
pub fn folder(
  key : String,
  children : Array[DialControlMeta],
  open~ : Bool = true,
  label? : String,
  widget? : String,
  description? : String,
) -> DialControlMeta {
  make(
    key,
    label,
    Folder(prefix_paths(key, children), default_open=open),
    None,
    widget,
    None,
    description,
  )
}

///|
/// Spring parameters (`key.mass`, `key.tension`, `key.friction`) with a response-curve editor.
pub fn spring(
  key : String,
  mass~ : Double = 1.0,
  tension~ : Double = 170.0,
  friction~ : Double = 26.0,
  open~ : Bool = true,
  label? : String,
) -> DialControlMeta {
  folder(
    key,
    [
      slider("mass", mass, min=0.1, max=10.0, step=0.1),
      slider("tension", tension, min=1.0, max=1000.0, step=1.0),
      slider("friction", friction, min=0.0, max=100.0, step=0.5),
    ],
    open~,
    label?,
    widget="spring",
  )
}

///|
/// 2D point (`key.x`, `key.y`) with a draggable pad editor.
pub fn point2d(
  key : String,
  x : Double,
  y : Double,
  min~ : Double = 0.0,
  max~ : Double = 1.0,
  step~ : Double = 0.01,
  open~ : Bool = true,
  label? : String,
) -> DialControlMeta {
  folder(
    key,
    [slider("x", x, min~, max~, step~), slider("y", y, min~, max~, step~)],
    open~,
    label?,
    widget="point2d",
  )
}

///|
/// 3-component vector (`key.x`, `key.y`, `key.z`).
pub fn vec3(
  key : String,
  x : Double,
  y : Double,
  z : Double,
  min~ : Double = -1.0,
  max~ : Double = 1.0,
  step~ : Double = 0.01,
  open~ : Bool = true,
  label? : String,
) -> DialControlMeta {
  folder(
    key,
    [
      slider("x", x, min~, max~, step~),
      slider("y", y, min~, max~, step~),
      slider("z", z, min~, max~, step~),
    ],
    open~,
    label?,
    widget="vec3",
  )
}

///|
/// Nine anchor positions used by `origin` dials (3×3 grid editor).
pub fn origin_options() -> Array[String] {
  [
    "top-left", "top", "top-right", "left", "center", "right", "bottom-left", "bottom",
    "bottom-right",
  ]
}

///|
pub fn origin(
  key : String,
  value~ : String = "center",
  label? : String,
) -> DialControlMeta {
  select(
    key,
    value,
    origin_options().map(fn(o) { (o, format_label(o)) }),
    label?,
    widget="origin",
  )
}

///|
/// Gradient stops stored as JSON text with a draggable stop-bar editor.
pub fn gradient(
  key : String,
  stops : Array[DialColorStop],
  label? : String,
) -> DialControlMeta {
  text(key, encode_gradient_stops(Some(stops)), label?, widget="gradient")
}

///|
/// 3D shape preset picker; values are preset JSON documents.
pub fn shape3d(
  key : String,
  value? : String,
  label? : String,
) -> DialControlMeta {
  select(
    key,
    shape3d_default_json(value, None),
    shape3d_presets().map(fn(p) { (p.json, p.label) }),
    label?,
    widget="shape3d",
  )
}
