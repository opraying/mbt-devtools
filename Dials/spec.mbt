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
  attrs~ : Array[(String, String)] = [],
) -> DialControlMeta {
  {
    path: key,
    label: label.unwrap_or(format_label(key)),
    kind,
    default_value,
    widget: widget.unwrap_or(""),
    unit: unit.unwrap_or(""),
    description: description.unwrap_or(""),
    attrs,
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
  gradient~ : Bool = false,
  label? : String,
  description? : String,
) -> DialControlMeta {
  let v = if is_hex_color(value) {
    value.to_lower()
  } else if is_css_color(value) || (gradient && is_css_gradient(value)) {
    value.trim().to_owned()
  } else {
    "#000000"
  }
  make(
    key,
    label,
    Color(alpha~),
    Some(StrVal(v)),
    if gradient {
      Some("gradient")
    } else {
      None
    },
    None,
    description,
    attrs=if gradient { [("gradient", "true")] } else { [] },
  )
}

///|
/// Background fill: any CSS color or a linear/radial/conic gradient.
pub fn fill(
  key : String,
  value : String,
  label? : String,
  description? : String,
) -> DialControlMeta {
  color(key, value, alpha=true, gradient=true, label?, description?)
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
/// Extra widget attributes (e.g. `y_up`, `duration`) on any control.
pub fn DialControlMeta::with_attrs(
  self : DialControlMeta,
  attrs : Array[(String, String)],
) -> DialControlMeta {
  with_attrs(self, attrs)
}

///|
fn with_attrs(
  meta : DialControlMeta,
  attrs : Array[(String, String)],
) -> DialControlMeta {
  { ..meta, attrs: [..meta.attrs, ..attrs], }
}

///|
fn transition_children(
  modes : Array[(String, String)],
  mode : String,
  duration : Double,
  bounce : Double,
  mass : Double,
  tension : Double,
  friction : Double,
  ease : (Double, Double, Double, Double),
) -> Array[DialControlMeta] {
  let has = fn(m : String) { modes.iter().any(fn(o) { o.0 == m }) }
  let out : Array[DialControlMeta] = []
  if modes.length() > 1 {
    out.push(select("mode", mode, modes, label="Mode", widget="segmented"))
  }
  out.push(slider("duration", duration, min=0.05, max=3.0, step=0.01, unit="s"))
  if has("time") {
    out.push(slider("bounce", bounce, min=0.0, max=1.0, step=0.01))
  }
  if has("physics") {
    out.push(slider("mass", mass, min=0.1, max=10.0, step=0.1))
    out.push(
      slider(
        "tension",
        tension,
        min=1.0,
        max=1000.0,
        step=1.0,
        label="Stiffness",
      ),
    )
    out.push(
      slider(
        "friction",
        friction,
        min=0.0,
        max=100.0,
        step=0.5,
        label="Damping",
      ),
    )
  }
  if has("easing") {
    let (x1, y1, x2, y2) = ease
    out.push(slider("x1", x1, min=0.0, max=1.0, step=0.01))
    out.push(slider("y1", y1, min=-1.0, max=2.0, step=0.01))
    out.push(slider("x2", x2, min=0.0, max=1.0, step=0.01))
    out.push(slider("y2", y2, min=-1.0, max=2.0, step=0.01))
  }
  out
}

///|
/// Spring with a curve editor. Time mode tunes \`duration\` (visual duration,
/// seconds) and \`bounce\`; physics mode tunes \`mass\`, \`tension\` (stiffness)
/// and \`friction\` (damping). Passing \`duration\` starts in time mode. Read
/// with \`DialHandle::transition\` or \`DialHandle::spring\`.
pub fn spring(
  key : String,
  mass~ : Double = 1.0,
  tension~ : Double = 170.0,
  friction~ : Double = 26.0,
  duration? : Double,
  bounce~ : Double = 0.2,
  open~ : Bool = true,
  label? : String,
) -> DialControlMeta {
  let (d0, _) = spring_duration_from_physics(mass, tension, friction)
  let mode = if duration is Some(_) { "time" } else { "physics" }
  folder(
    key,
    transition_children(
      [("time", "Time"), ("physics", "Physics")],
      mode,
      duration.unwrap_or(d0),
      bounce,
      mass,
      tension,
      friction,
      (0.25, 0.1, 0.25, 1.0),
    ),
    open~,
    label?,
    widget="spring",
  )
}

///|
/// Cubic-bezier easing (\`duration\`, \`x1\`, \`y1\`, \`x2\`, \`y2\`) with a draggable
/// curve editor.
pub fn easing(
  key : String,
  duration~ : Double = 0.3,
  ease~ : (Double, Double, Double, Double) = (0.25, 0.1, 0.25, 1.0),
  open~ : Bool = true,
  label? : String,
) -> DialControlMeta {
  folder(
    key,
    transition_children(
      [("easing", "Easing")],
      "easing",
      duration,
      0.0,
      1.0,
      170.0,
      26.0,
      ease,
    ),
    open~,
    label?,
    widget="easing",
  )
}

///|
/// Transition editor switching between easing, time spring and physics spring.
pub fn transition(
  key : String,
  mode~ : String = "time",
  duration~ : Double = 0.5,
  bounce~ : Double = 0.2,
  mass~ : Double = 1.0,
  tension~ : Double = 170.0,
  friction~ : Double = 26.0,
  ease~ : (Double, Double, Double, Double) = (0.25, 0.1, 0.25, 1.0),
  open~ : Bool = true,
  label? : String,
) -> DialControlMeta {
  folder(
    key,
    transition_children(
      [("easing", "Easing"), ("time", "Time"), ("physics", "Physics")],
      mode,
      duration,
      bounce,
      mass,
      tension,
      friction,
      ease,
    ),
    open~,
    label?,
    widget="transition",
  )
}

///|
/// Angle in degrees on a knob (wraps at 360).
pub fn angle(
  key : String,
  value : Double,
  step~ : Double = 1.0,
  label? : String,
  description? : String,
) -> DialControlMeta {
  let v = (value % 360.0 + 360.0) % 360.0
  slider(
    key,
    v,
    min=0.0,
    max=360.0,
    step~,
    label?,
    unit="°",
    widget="angle",
    description?,
  )
}

///|
/// Integer seed with a dice button that rolls a new value in \`min..=max\`.
pub fn seed(
  key : String,
  value~ : Int32 = 42,
  min~ : Int32 = 0,
  max~ : Int32 = 999999,
  label? : String,
  description? : String,
) -> DialControlMeta {
  slider(
    key,
    value.to_double(),
    min=min.to_double(),
    max=max.to_double(),
    step=1.0,
    label?,
    widget="seed",
    description?,
  )
}

///|
/// 0..1 progress with play/pause. Playback runs for \`duration\` seconds and
/// optionally loops; hosts advance it with \`DialStore::tick\`.
pub fn progress(
  key : String,
  value~ : Double = 0.0,
  duration~ : Double = 1.0,
  looping~ : Bool = false,
  label? : String,
  description? : String,
) -> DialControlMeta {
  with_attrs(
    slider(
      key,
      value,
      min=0.0,
      max=1.0,
      step=0.001,
      label?,
      widget="progress",
      description?,
    ),
    [("duration", duration.to_string()), ("loop", looping.to_string())],
  )
}

///|
/// Ordered pair (\`key.lo\`, \`key.hi\`) on a two-thumb track.
pub fn range(
  key : String,
  lo : Double,
  hi : Double,
  min~ : Double = 0.0,
  max~ : Double = 100.0,
  step? : Double,
  unit? : String,
  label? : String,
  description? : String,
) -> DialControlMeta {
  let a = lo.min(hi)
  let b = lo.max(hi)
  folder(
    key,
    [
      slider("lo", a, min~, max~, step?, label="From", unit?),
      slider("hi", b, min~, max~, step?, label="To", unit?),
    ],
    label?,
    widget="range",
    description?,
  )
}

///|
/// 2-4 component vector (\`key.x\` ... \`key.w\`, or custom \`labels\` as keys).
/// \`linked\` starts with proportional scaling on.
pub fn vector(
  key : String,
  values : Array[Double],
  labels? : Array[String],
  min~ : Double = -1.0,
  max~ : Double = 1.0,
  step~ : Double = 0.01,
  unit? : String,
  linked~ : Bool = false,
  open~ : Bool = true,
  label? : String,
  description? : String,
) -> DialControlMeta {
  let axes = ["x", "y", "z", "w"]
  let n = values.length().max(2).min(4)
  let children : Array[DialControlMeta] = []
  for i in 0..<n {
    let k = match labels {
      Some(ls) if i < ls.length() => ls[i]
      _ => axes[i]
    }
    children.push(
      slider(k, values.get(i).unwrap_or(0.0), min~, max~, step~, unit?),
    )
  }
  with_attrs(
    folder(key, children, open~, label?, widget="vec\{n}", description?),
    [("linked", linked.to_string())],
  )
}

///|
/// XY pad (\`key.x\`, \`key.y\`). Y grows upward unless \`y_up\` is false.
pub fn pad(
  key : String,
  x : Double,
  y : Double,
  x_min~ : Double = -1.0,
  x_max~ : Double = 1.0,
  y_min~ : Double = -1.0,
  y_max~ : Double = 1.0,
  step~ : Double = 0.01,
  x_label? : String,
  y_label? : String,
  y_up~ : Bool = true,
  label? : String,
  description? : String,
) -> DialControlMeta {
  with_attrs(
    folder(
      key,
      [
        slider("x", x, min=x_min, max=x_max, step~, label?=x_label),
        slider("y", y, min=y_min, max=y_max, step~, label?=y_label),
      ],
      label?,
      widget="point2d",
      description?,
    ),
    [("y_up", y_up.to_string())],
  )
}

///|
/// Read-only live readout with a sparkline. Feed it with
/// \`DialStore::push_sample\`; bounds fit the recent samples when omitted.
pub fn monitor(
  key : String,
  min? : Double,
  max? : Double,
  unit? : String,
  decimals~ : Int32 = 2,
  history~ : Int32 = 60,
  label? : String,
  description? : String,
) -> DialControlMeta {
  make(key, label, Monitor(min~, max~), None, None, unit, description, attrs=[
    ("decimals", decimals.to_string()),
    ("history", history.to_string()),
  ])
}

///|
/// Image URL picked from \`options\` (\`(url, label)\`), or any pasted URL /
/// data URL. Defaults to the first option.
pub fn image(
  key : String,
  options~ : Array[(String, String)] = [],
  value? : String,
  label? : String,
  description? : String,
) -> DialControlMeta {
  let opts = options.map(fn(o) { DialOption::{ value: o.0, label: o.1, } })
  let v = match value {
    Some(s) => s
    None =>
      match opts.get(0) {
        Some(o) => o.value
        None => ""
      }
  }
  make(
    key,
    label,
    Select(opts),
    Some(StrVal(v)),
    Some("image"),
    None,
    description,
  )
}

///|
/// Bezier path stored as SVG path data in a \`width\` x \`height\` box.
pub fn path(
  key : String,
  value : String,
  width~ : Double = 100.0,
  height~ : Double = 100.0,
  label? : String,
  description? : String,
) -> DialControlMeta {
  with_attrs(text(key, value, label?, widget="path", description?), [
    ("width", width.to_string()),
    ("height", height.to_string()),
  ])
}

///|
/// Nine-position anchor picker (alias of \`origin\`).
pub fn anchor(
  key : String,
  value~ : String = "center",
  label? : String,
) -> DialControlMeta {
  origin(key, value~, label?)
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
/// Gradient fill from color stops (CSS text; edited with the gradient picker).
pub fn gradient(
  key : String,
  stops : Array[DialColorStop],
  kind~ : DialGradientKind = Linear,
  angle~ : Double = 90.0,
  label? : String,
) -> DialControlMeta {
  let g : DialGradient = {
    kind,
    angle,
    cx: 0.5,
    cy: 0.5,
    stops: stops.map(fn(s) { { color: s.color, position: s.position, } }),
  }
  fill(key, g.to_css(), label?)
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
