///|
/// GENERATED — do not edit by hand.
///
/// `SchemaBinaryLayout` definitions (Never/Json/Exit/Literal
/// + TaggedUnion). Covers all 14 DevTools RpcGroups — the contract currently
/// needs no Option/Cause/Record extras. Optional struct fields use
/// `@rpc.SchemaBinaryField.optional`; stream chunks use `@rpc.Array(elem)`.
///
/// Note: fingerprints/constants use `pub const` (UpperCase). Layout tables are
/// zero-arg `pub fn`s — `@rpc.SchemaBinaryLayout` is not a valid MoonBit const type.
pub const DEVTOOLS_PROTOCOL_VERSION : Int32 = 1

///|
pub const DEVTOOLS_HUB_PORT : Int32 = 9466

///|
pub const SESSION_HEADER : String = "holt-session"

///|
pub const TARGET_HEADER : String = "holt-target"

///|
/// `RpcMessage.EncodedSchema` layout fingerprint (LE after the 0x21 envelope).
pub const RPC_MESSAGE_FINGERPRINT : UInt64 = 0x6bff128648bf1fa7UL

///|
/// One RPC method's SchemaBinary layouts + fingerprints.
#derive(Debug)
pub struct DevtoolsRpcDef {
  tag : String
  stream : Bool
  payload : @rpc.SchemaBinaryLayout
  success : @rpc.SchemaBinaryLayout
  error : @rpc.SchemaBinaryLayout
  chunk : @rpc.SchemaBinaryLayout?
  exit : @rpc.SchemaBinaryLayout
  payload_fingerprint : UInt64
  exit_fingerprint : UInt64
}

///|
/// One RpcGroup's fingerprint + method table.
#derive(Debug)
pub struct DevtoolsGroupDef {
  name : String
  fingerprint : UInt64
  rpcs : Array[DevtoolsRpcDef]
}

// --- group fingerprints -----------------------------------------------------

///|
pub const APP_DEVTOOLS_FINGERPRINT : UInt64 = 0xfdd369ba9f5cb117UL

///|
pub const REGISTRY_FINGERPRINT : UInt64 = 0x1bacd216bb76fdc2UL

///|
pub const ELEMENTS_FINGERPRINT : UInt64 = 0x3cda59057f73503dUL

///|
pub const CONSOLE_FINGERPRINT : UInt64 = 0x8a3f915a5f7966daUL

///|
pub const STATS_FINGERPRINT : UInt64 = 0x5799f0222890dadcUL

///|
pub const TAPES_FINGERPRINT : UInt64 = 0x0b5bb15c577d9fcaUL

///|
pub const NETWORK_FINGERPRINT : UInt64 = 0xe347f904046f791bUL

///|
pub const PERFORMANCE_FINGERPRINT : UInt64 = 0x2d8a3cdd790535b3UL

///|
pub const OBSERVE_FINGERPRINT : UInt64 = 0x42defe083934d5e3UL

///|
pub const SCREENSHOT_FINGERPRINT : UInt64 = 0x6dc554d6ca7c5221UL

///|
pub const DEBUGGER_FINGERPRINT : UInt64 = 0x7c11df708140c23eUL

///|
pub const TREES_FINGERPRINT : UInt64 = 0x14632c72ba21970aUL

///|
pub const SESSION_FINGERPRINT : UInt64 = 0x03c284520de65251UL

///|
pub const NATIVE_SESSION_FINGERPRINT : UInt64 = 0xc39dcd7bec31beecUL

// --- layouts ----------------------------------------------------------------

///|
pub fn app_devtools_hello_payload_capabilities() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(@rpc.SchemaBinaryLayout::Str)
}

///|
pub fn hello_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 691317607U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    {
      id: 1508557503U,
      optional: false,
      layout: app_devtools_hello_payload_capabilities(),
    },
    { id: 2139599045U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3088387913U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn app_identity() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 140641605U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 243888381U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 845187144U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 878860362U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 3079163619U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    { id: 3133968101U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3401832339U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3497031411U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3927182815U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3980710284U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 4122137563U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn hello_response() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 691317607U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    {
      id: 709505714U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Literal(@rpc.SchemaBinaryLayout::Str, [
        @rpc.SchemaBinarySentinelLit::Str("macos"),
        @rpc.SchemaBinarySentinelLit::Str("ios"),
        @rpc.SchemaBinarySentinelLit::Str("android"),
        @rpc.SchemaBinarySentinelLit::Str("linux"),
        @rpc.SchemaBinarySentinelLit::Str("windows"),
        @rpc.SchemaBinarySentinelLit::Str("web"),
        @rpc.SchemaBinarySentinelLit::Str("headless"),
      ]),
    },
    { id: 1175939329U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 1508557503U,
      optional: false,
      layout: app_devtools_hello_payload_capabilities(),
    },
    { id: 2037008455U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2139599045U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2839884955U, optional: true, layout: app_identity(), },
  ])
}

///|
pub fn app_devtools_hello_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    hello_response(),
    @rpc.SchemaBinaryLayout::Never,
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn logs_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 853203252U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 1533824880U, optional: false, layout: @rpc.SchemaBinaryLayout::Bool, },
  ])
}

///|
pub fn log_entry() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 619841764U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 967131163U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 2610554845U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Literal(@rpc.SchemaBinaryLayout::Str, [
        @rpc.SchemaBinarySentinelLit::Str("debug"),
        @rpc.SchemaBinarySentinelLit::Str("info"),
        @rpc.SchemaBinarySentinelLit::Str("warn"),
        @rpc.SchemaBinarySentinelLit::Str("error"),
      ]),
    },
    { id: 3374779324U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn app_devtools_logs_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(log_entry())
}

///|
pub fn app_devtools_logs_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    @rpc.SchemaBinaryLayout::Undefined,
    @rpc.SchemaBinaryLayout::Never,
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn eval_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 466561496U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 845187144U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn eval_result() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 407490857U, optional: false, layout: @rpc.SchemaBinaryLayout::Bool, },
    { id: 1113510858U, optional: false, layout: @rpc.SchemaBinaryLayout::Json, },
  ])
}

///|
pub fn app_devtools_eval_error() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::TaggedUnion([
    {
      tag: 1211062033U,
      sentinels: [
        {
          key: "_tag",
          literal: @rpc.SchemaBinarySentinelLit::Str("EvalError"),
        },
      ],
      fields: [
        {
          id: 400234023U,
          optional: true,
          layout: @rpc.SchemaBinaryLayout::Int,
        },
        {
          id: 619841764U,
          optional: false,
          layout: @rpc.SchemaBinaryLayout::Str,
        },
      ],
    },
  ])
}

///|
pub fn app_devtools_eval_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    eval_result(),
    app_devtools_eval_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn tape_replay_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 845187144U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 2071016015U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 2399296496U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 3930765125U, optional: false, layout: @rpc.SchemaBinaryLayout::Json, },
  ])
}

///|
pub fn app_devtools_tape_replay_error() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::TaggedUnion([
    {
      tag: 3554359953U,
      sentinels: [
        { key: "_tag", literal: @rpc.SchemaBinarySentinelLit::Str("AppError"), },
      ],
      fields: [
        {
          id: 619841764U,
          optional: false,
          layout: @rpc.SchemaBinaryLayout::Str,
        },
      ],
    },
  ])
}

///|
pub fn app_devtools_tape_replay_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    @rpc.SchemaBinaryLayout::Undefined,
    app_devtools_tape_replay_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn tape_take_result() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 3930765125U, optional: false, layout: @rpc.SchemaBinaryLayout::Json, },
  ])
}

///|
pub fn app_devtools_tape_take_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    tape_take_result(),
    app_devtools_tape_replay_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn target_info() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 926444256U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 1512988633U, optional: false, layout: @rpc.SchemaBinaryLayout::Bool, },
    { id: 2556802313U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn app_devtools_targets_success_targets() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(target_info())
}

///|
pub fn target_list() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 2297853153U,
      optional: false,
      layout: app_devtools_targets_success_targets(),
    },
  ])
}

///|
pub fn app_devtools_targets_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(target_list())
}

///|
pub fn app_info() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 691317607U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 709505714U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 1175939329U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 1508557503U,
      optional: true,
      layout: app_devtools_hello_payload_capabilities(),
    },
    { id: 1765866786U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 2037008455U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2139599045U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2839884955U, optional: true, layout: app_identity(), },
    { id: 3190137690U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn register_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 527074092U, optional: false, layout: app_info(), },
    { id: 1821138468U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn registration() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 2527980932U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 3190137690U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn registry_register_error() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::TaggedUnion([
    {
      tag: 479535242U,
      sentinels: [
        {
          key: "_tag",
          literal: @rpc.SchemaBinarySentinelLit::Str("RegistryError"),
        },
      ],
      fields: [
        {
          id: 619841764U,
          optional: false,
          layout: @rpc.SchemaBinaryLayout::Str,
        },
        {
          id: 4171456025U,
          optional: false,
          layout: @rpc.SchemaBinaryLayout::Literal(
            @rpc.SchemaBinaryLayout::Str,
            [
              @rpc.SchemaBinarySentinelLit::Str("incompatible-protocol"),
              @rpc.SchemaBinarySentinelLit::Str("bad-pairing-token"),
              @rpc.SchemaBinarySentinelLit::Str("hub-shutting-down"),
              @rpc.SchemaBinarySentinelLit::Str("unknown-session"),
              @rpc.SchemaBinarySentinelLit::Str("app-unavailable"),
            ],
          ),
        },
      ],
    },
  ])
}

///|
pub fn registry_register_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    registration(),
    registry_register_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn registry_list_apps_success_apps() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(app_info())
}

///|
pub fn list_apps_response() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 3551317645U,
      optional: false,
      layout: registry_list_apps_success_apps(),
    },
  ])
}

///|
pub fn registry_list_apps_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    list_apps_response(),
    @rpc.SchemaBinaryLayout::Never,
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn registry_watch_apps_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(list_apps_response())
}

///|
pub fn app_eval_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 466561496U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 845187144U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 3190137690U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn registry_app_eval_error() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::TaggedUnion([
    {
      tag: 479535242U,
      sentinels: [
        {
          key: "_tag",
          literal: @rpc.SchemaBinarySentinelLit::Str("RegistryError"),
        },
      ],
      fields: [
        {
          id: 619841764U,
          optional: false,
          layout: @rpc.SchemaBinaryLayout::Str,
        },
        {
          id: 4171456025U,
          optional: false,
          layout: @rpc.SchemaBinaryLayout::Literal(
            @rpc.SchemaBinaryLayout::Str,
            [
              @rpc.SchemaBinarySentinelLit::Str("incompatible-protocol"),
              @rpc.SchemaBinarySentinelLit::Str("bad-pairing-token"),
              @rpc.SchemaBinarySentinelLit::Str("hub-shutting-down"),
              @rpc.SchemaBinarySentinelLit::Str("unknown-session"),
              @rpc.SchemaBinarySentinelLit::Str("app-unavailable"),
            ],
          ),
        },
      ],
    },
    {
      tag: 1211062033U,
      sentinels: [
        {
          key: "_tag",
          literal: @rpc.SchemaBinarySentinelLit::Str("EvalError"),
        },
      ],
      fields: [
        {
          id: 400234023U,
          optional: true,
          layout: @rpc.SchemaBinaryLayout::Int,
        },
        {
          id: 619841764U,
          optional: false,
          layout: @rpc.SchemaBinaryLayout::Str,
        },
      ],
    },
  ])
}

///|
pub fn registry_app_eval_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    eval_result(),
    registry_app_eval_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn app_ref() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 3190137690U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn registry_app_targets_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    @rpc.SchemaBinaryLayout::Undefined,
    registry_register_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn reveal_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 845187144U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 3190137690U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn registry_watch_reveal_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(reveal_request())
}

///|
pub fn watch_tree_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 1592467499U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn rect() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 2508680735U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 3585981250U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 4228665076U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 4245442695U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
  ])
}

///|
pub fn tree_node_row() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 926444256U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 1361572173U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 1570143932U, optional: true, layout: @rpc.SchemaBinaryLayout::Bool, },
    { id: 1892056626U, optional: true, layout: rect(), },
    { id: 2369371622U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2843749381U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3185987134U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 4101593820U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 4269121258U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn elements_watch_tree_success_nodes() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(tree_node_row())
}

///|
pub fn tree_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 80777981U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 348705738U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    {
      id: 1364103258U,
      optional: false,
      layout: elements_watch_tree_success_nodes(),
    },
    { id: 3080064536U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 3523899814U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn elements_watch_tree_error() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::TaggedUnion([
    {
      tag: 454777665U,
      sentinels: [
        {
          key: "_tag",
          literal: @rpc.SchemaBinarySentinelLit::Str("DevtoolsError"),
        },
      ],
      fields: [
        {
          id: 619841764U,
          optional: false,
          layout: @rpc.SchemaBinaryLayout::Str,
        },
        {
          id: 4171456025U,
          optional: false,
          layout: @rpc.SchemaBinaryLayout::Literal(
            @rpc.SchemaBinaryLayout::Str,
            [
              @rpc.SchemaBinarySentinelLit::Str("unknown-session"),
              @rpc.SchemaBinarySentinelLit::Str("app-unavailable"),
              @rpc.SchemaBinarySentinelLit::Str("unknown-target"),
              @rpc.SchemaBinarySentinelLit::Str("unsupported"),
              @rpc.SchemaBinarySentinelLit::Str("failed"),
            ],
          ),
        },
      ],
    },
  ])
}

///|
pub fn elements_watch_tree_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(tree_chunk())
}

///|
pub fn elements_watch_tree_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    @rpc.SchemaBinaryLayout::Undefined,
    elements_watch_tree_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn highlight_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 404624056U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn highlight_result() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 404624056U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 3940830471U, optional: true, layout: rect(), },
  ])
}

///|
pub fn elements_highlight_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    highlight_result(),
    elements_watch_tree_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn pick_mode_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 49525662U, optional: false, layout: @rpc.SchemaBinaryLayout::Bool, },
  ])
}

///|
pub fn hit_test_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 4228665076U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 4245442695U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
  ])
}

///|
pub fn hit_test_result() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 404624056U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn elements_hit_test_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    hit_test_result(),
    elements_watch_tree_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn pick_event() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 404624056U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    {
      id: 466561496U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Literal(@rpc.SchemaBinaryLayout::Str, [
        @rpc.SchemaBinarySentinelLit::Str("touch"),
        @rpc.SchemaBinarySentinelLit::Str("app"),
      ]),
    },
    {
      id: 4228665076U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 4245442695U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
  ])
}

///|
pub fn elements_watch_picks_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(pick_event())
}

///|
pub fn watch_messages_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 1248952799U, optional: false, layout: @rpc.SchemaBinaryLayout::Bool, },
  ])
}

///|
pub fn console_message() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 466561496U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Literal(@rpc.SchemaBinaryLayout::Str, [
        @rpc.SchemaBinarySentinelLit::Str("console"),
        @rpc.SchemaBinarySentinelLit::Str("exception"),
      ]),
    },
    {
      id: 967131163U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    { id: 1649501183U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 2610554845U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Literal(@rpc.SchemaBinaryLayout::Str, [
        @rpc.SchemaBinarySentinelLit::Str("debug"),
        @rpc.SchemaBinarySentinelLit::Str("log"),
        @rpc.SchemaBinarySentinelLit::Str("info"),
        @rpc.SchemaBinarySentinelLit::Str("warn"),
        @rpc.SchemaBinarySentinelLit::Str("error"),
      ]),
    },
    { id: 3185987134U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3374779324U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn console_watch_messages_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(console_message())
}

///|
pub fn evaluate_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 466561496U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn evaluate_result() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 407490857U, optional: false, layout: @rpc.SchemaBinaryLayout::Bool, },
    { id: 1714698159U, optional: false, layout: @rpc.SchemaBinaryLayout::Bool, },
    { id: 3185987134U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn console_evaluate_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    evaluate_result(),
    elements_watch_tree_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn stats_sample() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 169449419U, optional: false, layout: @rpc.SchemaBinaryLayout::Bool, },
    { id: 527074092U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 863917479U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 1364103258U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 2279807449U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 2387307308U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 3523899814U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn stats_watch_stats_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(stats_sample())
}

///|
pub fn dev_stat_entry() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 1113510858U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 1746258028U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn stats_dev_stats_success_entries() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(dev_stat_entry())
}

///|
pub fn dev_stats_result() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 1868071667U,
      optional: false,
      layout: stats_dev_stats_success_entries(),
    },
    { id: 3523899814U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn stats_dev_stats_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    dev_stats_result(),
    elements_watch_tree_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn tape_step_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 3943445553U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn tapes_tape_dump_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    tape_take_result(),
    elements_watch_tree_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn tape_reload_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 2071016015U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 2399296496U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 3930765125U, optional: true, layout: @rpc.SchemaBinaryLayout::Json, },
  ])
}

///|
pub fn tape_event() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 619841764U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2071016015U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 3523899814U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    {
      id: 3641958979U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Literal(@rpc.SchemaBinaryLayout::Str, [
        @rpc.SchemaBinarySentinelLit::Str("replayStarted"),
        @rpc.SchemaBinarySentinelLit::Str("replayDone"),
        @rpc.SchemaBinarySentinelLit::Str("replayRejected"),
        @rpc.SchemaBinarySentinelLit::Str("reloadFailed"),
      ]),
    },
  ])
}

///|
pub fn tapes_watch_tape_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(tape_event())
}

///|
pub fn host_facts_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 453547940U, optional: false, layout: @rpc.SchemaBinaryLayout::Json, },
    { id: 1448317109U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn host_facts_result() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 3523899814U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn tapes_inject_host_facts_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    host_facts_result(),
    elements_watch_tree_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn tape_fixture_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 1592467499U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn tape_fixture_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 151693739U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 209159708U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 348705738U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 597743964U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    {
      id: 1706151940U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Bytes,
    },
    { id: 2223459638U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3462841922U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 3469047761U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn tapes_tape_fixture_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(tape_fixture_chunk())
}

///|
pub fn tape_fixture_put_result() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 1055342736U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 1439362434U, optional: false, layout: @rpc.SchemaBinaryLayout::Bool, },
  ])
}

///|
pub fn tapes_tape_fixture_put_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    tape_fixture_put_result(),
    elements_watch_tree_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn watch_history_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 1248952799U, optional: false, layout: @rpc.SchemaBinaryLayout::Bool, },
  ])
}

///|
pub fn http_header() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 1113510858U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2369371622U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn network_watch_requests_success_headers() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(http_header())
}

///|
pub fn network_entry() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 3364622U, optional: true, layout: @rpc.SchemaBinaryLayout::Number, },
    { id: 563185489U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 653492337U, optional: false, layout: @rpc.SchemaBinaryLayout::Bool, },
    { id: 812052249U, optional: true, layout: @rpc.SchemaBinaryLayout::Bool, },
    { id: 848251934U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 913698463U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 1706151940U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 2016255611U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    { id: 2873489200U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 2939701961U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    { id: 3125508079U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    {
      id: 3596999145U,
      optional: true,
      layout: network_watch_requests_success_headers(),
    },
    { id: 3605842837U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3685382517U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn network_watch_requests_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(network_entry())
}

///|
pub fn frame_metrics() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 570977889U, optional: true, layout: @rpc.SchemaBinaryLayout::Number, },
    {
      id: 794600531U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 1286473304U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 1332537798U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 1364103258U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 1586391600U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 1847772922U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 2131682803U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 3192768434U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 3229108261U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 3235373250U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 3501770686U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 3810107927U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 3928789154U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 4257009188U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
  ])
}

///|
pub fn hud_sample() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 635281085U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 709419811U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 794156199U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 1014088448U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 1254489538U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 1346146206U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 1364103258U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 1381685826U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 1481691552U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 1520712692U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 1853553576U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 2033887168U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 2280245054U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 2282028401U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 2395674898U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 2404067659U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 2951214855U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 3184741032U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    { id: 3271675795U, optional: false, layout: @rpc.SchemaBinaryLayout::Bool, },
    {
      id: 3392374993U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 3977992004U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 4108425190U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 4278685243U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 4286967316U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
  ])
}

///|
pub fn perf_sample() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 967131163U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    { id: 3523899814U, optional: true, layout: frame_metrics(), },
    { id: 3800916422U, optional: true, layout: hud_sample(), },
  ])
}

///|
pub fn performance_watch_performance_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(perf_sample())
}

///|
pub fn attribute() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 1113510858U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 1746258028U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn observe_watch_telemetry_success_spans_item_attributes() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(attribute())
}

///|
pub fn trace_span() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 106050856U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 585365300U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2369371622U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2654182867U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 2939701961U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 3125508079U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Literal(@rpc.SchemaBinaryLayout::Str, [
        @rpc.SchemaBinarySentinelLit::Str("ok"),
        @rpc.SchemaBinarySentinelLit::Str("error"),
        @rpc.SchemaBinarySentinelLit::Str("unset"),
      ]),
    },
    { id: 3641958979U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 3791641492U,
      optional: false,
      layout: observe_watch_telemetry_success_spans_item_attributes(),
    },
  ])
}

///|
pub fn observe_watch_telemetry_success_spans() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(trace_span())
}

///|
pub fn telemetry_log() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 585365300U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 1564253156U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2415677362U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2654182867U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3685382517U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 3791641492U,
      optional: false,
      layout: observe_watch_telemetry_success_spans_item_attributes(),
    },
  ])
}

///|
pub fn observe_watch_telemetry_success_logs() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(telemetry_log())
}

///|
pub fn observe_watch_telemetry_success_metrics_item_buckets() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(@rpc.SchemaBinaryLayout::Number)
}

///|
pub fn metric_point() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 967958004U, optional: true, layout: @rpc.SchemaBinaryLayout::Number, },
    {
      id: 1113510858U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 2328463372U,
      optional: true,
      layout: observe_watch_telemetry_success_metrics_item_buckets(),
    },
    { id: 2369371622U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3185987134U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 3381609815U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 3617776409U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 3641958979U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Literal(@rpc.SchemaBinaryLayout::Str, [
        @rpc.SchemaBinarySentinelLit::Str("gauge"),
        @rpc.SchemaBinarySentinelLit::Str("counter"),
        @rpc.SchemaBinarySentinelLit::Str("histogram"),
      ]),
    },
    {
      id: 3712891560U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 3791641492U,
      optional: false,
      layout: observe_watch_telemetry_success_spans_item_attributes(),
    },
    { id: 3904182791U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn observe_watch_telemetry_success_metrics() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(metric_point())
}

///|
pub fn telemetry_batch() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 1063304758U,
      optional: false,
      layout: observe_watch_telemetry_success_spans(),
    },
    {
      id: 3473062022U,
      optional: false,
      layout: observe_watch_telemetry_success_logs(),
    },
    {
      id: 4041682038U,
      optional: false,
      layout: observe_watch_telemetry_success_metrics(),
    },
  ])
}

///|
pub fn observe_watch_telemetry_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(telemetry_batch())
}

///|
pub fn screenshot_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 52100733U, optional: true, layout: rect(), },
    { id: 1533824880U, optional: true, layout: @rpc.SchemaBinaryLayout::Bool, },
    { id: 1592467499U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 2905130287U, optional: true, layout: @rpc.SchemaBinaryLayout::Bool, },
    {
      id: 3114108242U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Literal(@rpc.SchemaBinaryLayout::Str, [
        @rpc.SchemaBinarySentinelLit::Str("png"),
        @rpc.SchemaBinarySentinelLit::Str("rgba"),
      ]),
    },
    { id: 3295266235U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn screenshot_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 80777981U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 348705738U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    {
      id: 1706151940U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Bytes,
    },
    {
      id: 2190941297U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    { id: 2508680735U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    {
      id: 3114108242U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Literal(@rpc.SchemaBinaryLayout::Str, [
        @rpc.SchemaBinarySentinelLit::Str("png"),
        @rpc.SchemaBinarySentinelLit::Str("rgba"),
      ]),
    },
    { id: 3374779324U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 3585981250U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn screenshot_capture_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(screenshot_chunk())
}

///|
pub fn script_info() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 848251934U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 1890838023U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2211460629U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn source_location() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 400234023U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 848251934U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn debug_scope() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 1361572173U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2369371622U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3142433559U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn debugger_watch_debugger_success_call_frames_item_scopes() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(debug_scope())
}

///|
pub fn debug_call_frame() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 400234023U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 848251934U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 1890838023U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2369371622U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 4120737864U,
      optional: true,
      layout: debugger_watch_debugger_success_call_frames_item_scopes(),
    },
    { id: 4126724647U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn debugger_watch_debugger_success_call_frames() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(debug_call_frame())
}

///|
pub fn debugger_event() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 540962730U, optional: true, layout: script_info(), },
    { id: 2392053998U, optional: true, layout: source_location(), },
    {
      id: 3142431435U,
      optional: true,
      layout: debugger_watch_debugger_success_call_frames(),
    },
    {
      id: 3641958979U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Literal(@rpc.SchemaBinaryLayout::Str, [
        @rpc.SchemaBinarySentinelLit::Str("scriptParsed"),
        @rpc.SchemaBinarySentinelLit::Str("paused"),
        @rpc.SchemaBinarySentinelLit::Str("resumed"),
        @rpc.SchemaBinarySentinelLit::Str("breakpointResolved"),
      ]),
    },
    { id: 4171456025U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn debugger_watch_debugger_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(debugger_event())
}

///|
pub fn script_source_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 1592467499U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 1890838023U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn script_source_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 80777981U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 348705738U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 1890838023U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2442791997U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3185987134U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn debugger_get_script_source_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(script_source_chunk())
}

///|
pub fn breakpoint_result() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 120640787U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn debugger_set_breakpoint_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    breakpoint_result(),
    elements_watch_tree_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn remove_breakpoint_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 120640787U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn pause_on_exceptions_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 3966689298U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Literal(@rpc.SchemaBinaryLayout::Str, [
        @rpc.SchemaBinarySentinelLit::Str("none"),
        @rpc.SchemaBinarySentinelLit::Str("uncaught"),
        @rpc.SchemaBinarySentinelLit::Str("all"),
      ]),
    },
  ])
}

///|
pub fn debug_step_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 3641958979U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Literal(@rpc.SchemaBinaryLayout::Str, [
        @rpc.SchemaBinarySentinelLit::Str("into"),
        @rpc.SchemaBinarySentinelLit::Str("over"),
        @rpc.SchemaBinarySentinelLit::Str("out"),
      ]),
    },
  ])
}

///|
pub fn get_properties_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 3142433559U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn remote_property() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 1113510858U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 1361572173U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2023873341U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2369371622U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3142433559U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn debugger_get_properties_success_properties() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(remote_property())
}

///|
pub fn properties_result() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 299789532U,
      optional: false,
      layout: debugger_get_properties_success_properties(),
    },
  ])
}

///|
pub fn debugger_get_properties_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    properties_result(),
    elements_watch_tree_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn conditional_breakpoint_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 400234023U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 848251934U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3524459198U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn tree_field() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 2369371622U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3904182791U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn trees_list_tree_kinds_success_kinds_item_fields() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(tree_field())
}

///|
pub fn tree_kind_info() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 104883580U,
      optional: false,
      layout: trees_list_tree_kinds_success_kinds_item_fields(),
    },
    {
      id: 466561496U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Literal(@rpc.SchemaBinaryLayout::Str, [
        @rpc.SchemaBinarySentinelLit::Str("guest"),
        @rpc.SchemaBinarySentinelLit::Str("native"),
      ]),
    },
    { id: 1727918744U, optional: false, layout: @rpc.SchemaBinaryLayout::Bool, },
    { id: 3641958979U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 4137097213U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 4171456025U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn trees_list_tree_kinds_success_kinds() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(tree_kind_info())
}

///|
pub fn tree_kind_list() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 3930919312U,
      optional: false,
      layout: trees_list_tree_kinds_success_kinds(),
    },
  ])
}

///|
pub fn trees_list_tree_kinds_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    tree_kind_list(),
    elements_watch_tree_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn watch_trees_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 104883580U,
      optional: true,
      layout: app_devtools_hello_payload_capabilities(),
    },
    { id: 1592467499U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 3641958979U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn trees_watch_trees_success_nodes_item_attrs_item_value() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Union([
    @rpc.SchemaBinaryLayout::Bool,
    @rpc.SchemaBinaryLayout::Number,
    @rpc.SchemaBinaryLayout::Str,
  ])
}

///|
pub fn tree_attr() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 1113510858U,
      optional: false,
      layout: trees_watch_trees_success_nodes_item_attrs_item_value(),
    },
    { id: 2369371622U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn trees_watch_trees_success_nodes_item_attrs() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(tree_attr())
}

///|
pub fn tree_row() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 106050856U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 926444256U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 1892056626U, optional: true, layout: rect(), },
    { id: 2369371622U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3641958979U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 4191246291U,
      optional: false,
      layout: trees_watch_trees_success_nodes_item_attrs(),
    },
    { id: 4269121258U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn trees_watch_trees_success_nodes() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(tree_row())
}

///|
pub fn trees_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 80777981U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 348705738U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    {
      id: 1364103258U,
      optional: false,
      layout: trees_watch_trees_success_nodes(),
    },
    { id: 3080064536U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 3523899814U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 3641958979U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn trees_watch_trees_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(trees_chunk())
}

///|
pub fn tree_snapshot_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 104883580U,
      optional: true,
      layout: app_devtools_hello_payload_capabilities(),
    },
    { id: 1592467499U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 3641958979U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn session_service_info() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 145263117U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 691317607U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 1765866786U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 2078544550U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 2139599045U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 3079163619U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    { id: 3088387913U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 4031458941U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    {
      id: 4220083243U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
  ])
}

///|
pub fn session_hello_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    session_service_info(),
    @rpc.SchemaBinaryLayout::Never,
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn session_watch_sessions_success_sessions_item_pids() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(@rpc.SchemaBinaryLayout::Int)
}

///|
pub fn session_record() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 38717059U,
      optional: true,
      layout: session_watch_sessions_success_sessions_item_pids(),
    },
    { id: 133175215U, optional: false, layout: @rpc.SchemaBinaryLayout::Bool, },
    { id: 243888381U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 549622145U, optional: true, layout: @rpc.SchemaBinaryLayout::Number, },
    { id: 709505714U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 845187144U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 878860362U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 1746258028U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2078544550U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    {
      id: 3079163619U,
      optional: true,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
    { id: 3120492618U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3213249545U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 3497031411U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    {
      id: 3606749345U,
      optional: false,
      layout: app_devtools_hello_payload_capabilities(),
    },
    { id: 3927182815U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 4117187796U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 4122137563U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn session_watch_sessions_success_sessions() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(session_record())
}

///|
pub fn session_list() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 319124428U,
      optional: false,
      layout: session_watch_sessions_success_sessions(),
    },
  ])
}

///|
pub fn session_watch_sessions_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(session_list())
}

///|
pub fn session_launch_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 845187144U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 878860362U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2078544550U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn session_launch_error() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::TaggedUnion([
    {
      tag: 1836988536U,
      sentinels: [
        {
          key: "_tag",
          literal: @rpc.SchemaBinarySentinelLit::Str("SessionError"),
        },
      ],
      fields: [
        {
          id: 619841764U,
          optional: false,
          layout: @rpc.SchemaBinaryLayout::Str,
        },
        {
          id: 4171456025U,
          optional: false,
          layout: @rpc.SchemaBinaryLayout::Literal(
            @rpc.SchemaBinaryLayout::Str,
            [
              @rpc.SchemaBinarySentinelLit::Str("unsupported"),
              @rpc.SchemaBinarySentinelLit::Str("unknown-session"),
              @rpc.SchemaBinarySentinelLit::Str("failed"),
            ],
          ),
        },
      ],
    },
  ])
}

///|
pub fn session_launch_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    session_record(),
    session_launch_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn session_ref() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 878860362U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 1746258028U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn session_quit_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    @rpc.SchemaBinaryLayout::Undefined,
    session_launch_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn session_log_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 878860362U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 1746258028U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2341983840U, optional: true, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn session_log_line() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 466561496U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2610554845U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3185987134U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3374779324U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    {
      id: 4046509212U,
      optional: false,
      layout: @rpc.SchemaBinaryLayout::Number,
    },
  ])
}

///|
pub fn session_watch_log_chunk() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Array(session_log_line())
}

///|
pub fn native_session_replay() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 630821208U, optional: false, layout: @rpc.SchemaBinaryLayout::Bool, },
    { id: 1110998065U, optional: false, layout: @rpc.SchemaBinaryLayout::Bool, },
    { id: 1393659643U, optional: true, layout: @rpc.SchemaBinaryLayout::Bool, },
  ])
}

///|
pub fn native_session_boot_payload_viewport_logical() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Tuple([
    @rpc.SchemaBinaryLayout::Int,
    @rpc.SchemaBinaryLayout::Int,
  ])
}

///|
pub fn native_session_viewport() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    {
      id: 1299774836U,
      optional: false,
      layout: native_session_boot_payload_viewport_logical(),
    },
    { id: 1924728219U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
  ])
}

///|
pub fn native_session_boot_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 1134715253U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 1258915497U, optional: true, layout: @rpc.SchemaBinaryLayout::Bool, },
    { id: 2022607796U, optional: true, layout: @rpc.SchemaBinaryLayout::Json, },
    { id: 2065344616U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2436574203U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 2870621791U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 3494906834U, optional: true, layout: native_session_replay(), },
    { id: 3836459715U, optional: true, layout: native_session_viewport(), },
  ])
}

///|
pub fn native_session_boot_error() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::TaggedUnion([
    {
      tag: 3650330813U,
      sentinels: [
        {
          key: "_tag",
          literal: @rpc.SchemaBinarySentinelLit::Str("NativeSessionError"),
        },
      ],
      fields: [
        {
          id: 619841764U,
          optional: false,
          layout: @rpc.SchemaBinaryLayout::Str,
        },
        {
          id: 4171456025U,
          optional: false,
          layout: @rpc.SchemaBinaryLayout::Literal(
            @rpc.SchemaBinaryLayout::Str,
            [
              @rpc.SchemaBinarySentinelLit::Str("failed"),
              @rpc.SchemaBinarySentinelLit::Str("bad-state"),
              @rpc.SchemaBinarySentinelLit::Str("not-booted"),
            ],
          ),
        },
      ],
    },
  ])
}

///|
pub fn native_session_boot_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    @rpc.SchemaBinaryLayout::Json,
    native_session_boot_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn native_session_frame_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 151693739U, optional: false, layout: @rpc.SchemaBinaryLayout::Int, },
    { id: 1837839573U, optional: true, layout: @rpc.SchemaBinaryLayout::Bool, },
    { id: 3469047761U, optional: true, layout: @rpc.SchemaBinaryLayout::Bool, },
    { id: 4191711099U, optional: false, layout: @rpc.SchemaBinaryLayout::Json, },
    { id: 4237826497U, optional: true, layout: @rpc.SchemaBinaryLayout::Bool, },
  ])
}

///|
pub fn native_session_eval_request() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 466561496U, optional: false, layout: @rpc.SchemaBinaryLayout::Str, },
  ])
}

///|
pub fn native_session_eval_result() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Struct([
    { id: 563185489U, optional: true, layout: @rpc.SchemaBinaryLayout::Str, },
    { id: 1113510858U, optional: true, layout: @rpc.SchemaBinaryLayout::Json, },
    { id: 1714698159U, optional: false, layout: @rpc.SchemaBinaryLayout::Bool, },
  ])
}

///|
pub fn native_session_eval_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    native_session_eval_result(),
    native_session_boot_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

///|
pub fn native_session_close_exit() -> @rpc.SchemaBinaryLayout {
  @rpc.SchemaBinaryLayout::Exit(
    @rpc.SchemaBinaryLayout::Undefined,
    native_session_boot_error(),
    @rpc.SchemaBinaryLayout::Json,
  )
}

// --- groups -----------------------------------------------------------------

///|
/// The `AppDevtools` RpcGroup layout table.
pub fn app_devtools_rpc_defs() -> Array[DevtoolsRpcDef] {
  [
    {
      tag: "Hello",
      stream: false,
      payload: hello_request(),
      success: hello_response(),
      error: @rpc.SchemaBinaryLayout::Never,
      chunk: None,
      exit: app_devtools_hello_exit(),
      payload_fingerprint: 0xf07285d012eabcadUL,
      exit_fingerprint: 0x8ed9a0a1b1431bf7UL,
    },
    {
      tag: "Logs",
      stream: true,
      payload: logs_request(),
      success: log_entry(),
      error: @rpc.SchemaBinaryLayout::Never,
      chunk: Some(app_devtools_logs_chunk()),
      exit: app_devtools_logs_exit(),
      payload_fingerprint: 0xc6c6577a846b71d5UL,
      exit_fingerprint: 0xeee39b68aaa2406eUL,
    },
    {
      tag: "Eval",
      stream: false,
      payload: eval_request(),
      success: eval_result(),
      error: app_devtools_eval_error(),
      chunk: None,
      exit: app_devtools_eval_exit(),
      payload_fingerprint: 0x3d4abfff5d0c17a7UL,
      exit_fingerprint: 0xb530092214424f57UL,
    },
    {
      tag: "TapeReplay",
      stream: false,
      payload: tape_replay_request(),
      success: @rpc.SchemaBinaryLayout::Undefined,
      error: app_devtools_tape_replay_error(),
      chunk: None,
      exit: app_devtools_tape_replay_exit(),
      payload_fingerprint: 0x79e131c885581106UL,
      exit_fingerprint: 0xf025d9dc938a9347UL,
    },
    {
      tag: "TapeTake",
      stream: false,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: tape_take_result(),
      error: app_devtools_tape_replay_error(),
      chunk: None,
      exit: app_devtools_tape_take_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0x20888d7c91eaf1d9UL,
    },
    {
      tag: "Targets",
      stream: true,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: target_list(),
      error: @rpc.SchemaBinaryLayout::Never,
      chunk: Some(app_devtools_targets_chunk()),
      exit: app_devtools_logs_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0xeee39b68aaa2406eUL,
    },
  ]
}

///|
pub fn app_devtools_group() -> DevtoolsGroupDef {
  {
    name: "AppDevtools",
    fingerprint: APP_DEVTOOLS_FINGERPRINT,
    rpcs: app_devtools_rpc_defs(),
  }
}

///|
/// The `Registry` RpcGroup layout table.
pub fn registry_rpc_defs() -> Array[DevtoolsRpcDef] {
  [
    {
      tag: "Register",
      stream: false,
      payload: register_request(),
      success: registration(),
      error: registry_register_error(),
      chunk: None,
      exit: registry_register_exit(),
      payload_fingerprint: 0x042574dc58153bf9UL,
      exit_fingerprint: 0x69f14ab5505a65cdUL,
    },
    {
      tag: "ListApps",
      stream: false,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: list_apps_response(),
      error: @rpc.SchemaBinaryLayout::Never,
      chunk: None,
      exit: registry_list_apps_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0x02a8fcf052a21e6eUL,
    },
    {
      tag: "WatchApps",
      stream: true,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: list_apps_response(),
      error: @rpc.SchemaBinaryLayout::Never,
      chunk: Some(registry_watch_apps_chunk()),
      exit: app_devtools_logs_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0xeee39b68aaa2406eUL,
    },
    {
      tag: "AppEval",
      stream: false,
      payload: app_eval_request(),
      success: eval_result(),
      error: registry_app_eval_error(),
      chunk: None,
      exit: registry_app_eval_exit(),
      payload_fingerprint: 0x1a7d0502d87c882dUL,
      exit_fingerprint: 0x214c04daede9c2b2UL,
    },
    {
      tag: "AppTargets",
      stream: true,
      payload: app_ref(),
      success: target_list(),
      error: registry_register_error(),
      chunk: Some(app_devtools_targets_chunk()),
      exit: registry_app_targets_exit(),
      payload_fingerprint: 0x5591beef6f83d798UL,
      exit_fingerprint: 0x2d20f5859917b6c9UL,
    },
    {
      tag: "Reveal",
      stream: false,
      payload: reveal_request(),
      success: @rpc.SchemaBinaryLayout::Undefined,
      error: registry_register_error(),
      chunk: None,
      exit: registry_app_targets_exit(),
      payload_fingerprint: 0xf51031fa5cbe1c78UL,
      exit_fingerprint: 0x2d20f5859917b6c9UL,
    },
    {
      tag: "WatchReveal",
      stream: true,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: reveal_request(),
      error: @rpc.SchemaBinaryLayout::Never,
      chunk: Some(registry_watch_reveal_chunk()),
      exit: app_devtools_logs_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0xeee39b68aaa2406eUL,
    },
  ]
}

///|
pub fn registry_group() -> DevtoolsGroupDef {
  {
    name: "Registry",
    fingerprint: REGISTRY_FINGERPRINT,
    rpcs: registry_rpc_defs(),
  }
}

///|
/// The `Elements` RpcGroup layout table.
pub fn elements_rpc_defs() -> Array[DevtoolsRpcDef] {
  [
    {
      tag: "WatchTree",
      stream: true,
      payload: watch_tree_request(),
      success: tree_chunk(),
      error: elements_watch_tree_error(),
      chunk: Some(elements_watch_tree_chunk()),
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0x1bf0a658bc01a45cUL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "Highlight",
      stream: false,
      payload: highlight_request(),
      success: highlight_result(),
      error: elements_watch_tree_error(),
      chunk: None,
      exit: elements_highlight_exit(),
      payload_fingerprint: 0x4c55251c63bbbfe3UL,
      exit_fingerprint: 0xfa88131beacc400fUL,
    },
    {
      tag: "SetPickMode",
      stream: false,
      payload: pick_mode_request(),
      success: @rpc.SchemaBinaryLayout::Undefined,
      error: elements_watch_tree_error(),
      chunk: None,
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xd932f5dba252e3b4UL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "HitTest",
      stream: false,
      payload: hit_test_request(),
      success: hit_test_result(),
      error: elements_watch_tree_error(),
      chunk: None,
      exit: elements_hit_test_exit(),
      payload_fingerprint: 0xc13726250aadd914UL,
      exit_fingerprint: 0x9d2668d0a968d947UL,
    },
    {
      tag: "WatchPicks",
      stream: true,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: pick_event(),
      error: elements_watch_tree_error(),
      chunk: Some(elements_watch_picks_chunk()),
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
  ]
}

///|
pub fn elements_group() -> DevtoolsGroupDef {
  {
    name: "Elements",
    fingerprint: ELEMENTS_FINGERPRINT,
    rpcs: elements_rpc_defs(),
  }
}

///|
/// The `Console` RpcGroup layout table.
pub fn console_rpc_defs() -> Array[DevtoolsRpcDef] {
  [
    {
      tag: "WatchMessages",
      stream: true,
      payload: watch_messages_request(),
      success: console_message(),
      error: elements_watch_tree_error(),
      chunk: Some(console_watch_messages_chunk()),
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xe8afce5dfdbdcee5UL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "Evaluate",
      stream: false,
      payload: evaluate_request(),
      success: evaluate_result(),
      error: elements_watch_tree_error(),
      chunk: None,
      exit: console_evaluate_exit(),
      payload_fingerprint: 0xbc3b7aacecfd61d9UL,
      exit_fingerprint: 0x01cd2ae9fe43a43dUL,
    },
    {
      tag: "ClearMessages",
      stream: false,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: @rpc.SchemaBinaryLayout::Undefined,
      error: elements_watch_tree_error(),
      chunk: None,
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
  ]
}

///|
pub fn console_group() -> DevtoolsGroupDef {
  {
    name: "Console",
    fingerprint: CONSOLE_FINGERPRINT,
    rpcs: console_rpc_defs(),
  }
}

///|
/// The `Stats` RpcGroup layout table.
pub fn stats_rpc_defs() -> Array[DevtoolsRpcDef] {
  [
    {
      tag: "WatchStats",
      stream: true,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: stats_sample(),
      error: elements_watch_tree_error(),
      chunk: Some(stats_watch_stats_chunk()),
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "DevStats",
      stream: false,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: dev_stats_result(),
      error: elements_watch_tree_error(),
      chunk: None,
      exit: stats_dev_stats_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0x24fe69bc9cd61019UL,
    },
  ]
}

///|
pub fn stats_group() -> DevtoolsGroupDef {
  { name: "Stats", fingerprint: STATS_FINGERPRINT, rpcs: stats_rpc_defs(), }
}

///|
/// The `Tapes` RpcGroup layout table.
pub fn tapes_rpc_defs() -> Array[DevtoolsRpcDef] {
  [
    {
      tag: "TapePause",
      stream: false,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: @rpc.SchemaBinaryLayout::Undefined,
      error: elements_watch_tree_error(),
      chunk: None,
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "TapeResume",
      stream: false,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: @rpc.SchemaBinaryLayout::Undefined,
      error: elements_watch_tree_error(),
      chunk: None,
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "TapeStep",
      stream: false,
      payload: tape_step_request(),
      success: @rpc.SchemaBinaryLayout::Undefined,
      error: elements_watch_tree_error(),
      chunk: None,
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xfb46e5417aacde13UL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "TapeDump",
      stream: false,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: tape_take_result(),
      error: elements_watch_tree_error(),
      chunk: None,
      exit: tapes_tape_dump_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0x343d774b068c0e1dUL,
    },
    {
      tag: "TapeReload",
      stream: false,
      payload: tape_reload_request(),
      success: @rpc.SchemaBinaryLayout::Undefined,
      error: elements_watch_tree_error(),
      chunk: None,
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0x7ecb495d54e3f77aUL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "WatchTape",
      stream: true,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: tape_event(),
      error: elements_watch_tree_error(),
      chunk: Some(tapes_watch_tape_chunk()),
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "InjectHostFacts",
      stream: false,
      payload: host_facts_request(),
      success: host_facts_result(),
      error: elements_watch_tree_error(),
      chunk: None,
      exit: tapes_inject_host_facts_exit(),
      payload_fingerprint: 0x499de26c530b6bfeUL,
      exit_fingerprint: 0x03e73ca8ba3d961cUL,
    },
    {
      tag: "TapeFixture",
      stream: true,
      payload: tape_fixture_request(),
      success: tape_fixture_chunk(),
      error: elements_watch_tree_error(),
      chunk: Some(tapes_tape_fixture_chunk()),
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0x1bf0a658bc01a45cUL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "TapeFixturePut",
      stream: false,
      payload: tape_fixture_chunk(),
      success: tape_fixture_put_result(),
      error: elements_watch_tree_error(),
      chunk: None,
      exit: tapes_tape_fixture_put_exit(),
      payload_fingerprint: 0x7c4b97ab7766e284UL,
      exit_fingerprint: 0xf95c6233e48ac789UL,
    },
  ]
}

///|
pub fn tapes_group() -> DevtoolsGroupDef {
  { name: "Tapes", fingerprint: TAPES_FINGERPRINT, rpcs: tapes_rpc_defs(), }
}

///|
/// The `Network` RpcGroup layout table.
pub fn network_rpc_defs() -> Array[DevtoolsRpcDef] {
  [
    {
      tag: "WatchRequests",
      stream: true,
      payload: watch_history_request(),
      success: network_entry(),
      error: elements_watch_tree_error(),
      chunk: Some(network_watch_requests_chunk()),
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xe8afce5dfdbdcee5UL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "ClearRequests",
      stream: false,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: @rpc.SchemaBinaryLayout::Undefined,
      error: elements_watch_tree_error(),
      chunk: None,
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
  ]
}

///|
pub fn network_group() -> DevtoolsGroupDef {
  {
    name: "Network",
    fingerprint: NETWORK_FINGERPRINT,
    rpcs: network_rpc_defs(),
  }
}

///|
/// The `Performance` RpcGroup layout table.
pub fn performance_rpc_defs() -> Array[DevtoolsRpcDef] {
  [
    {
      tag: "WatchPerformance",
      stream: true,
      payload: watch_history_request(),
      success: perf_sample(),
      error: elements_watch_tree_error(),
      chunk: Some(performance_watch_performance_chunk()),
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xe8afce5dfdbdcee5UL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
  ]
}

///|
pub fn performance_group() -> DevtoolsGroupDef {
  {
    name: "Performance",
    fingerprint: PERFORMANCE_FINGERPRINT,
    rpcs: performance_rpc_defs(),
  }
}

///|
/// The `Observe` RpcGroup layout table.
pub fn observe_rpc_defs() -> Array[DevtoolsRpcDef] {
  [
    {
      tag: "WatchTelemetry",
      stream: true,
      payload: watch_history_request(),
      success: telemetry_batch(),
      error: elements_watch_tree_error(),
      chunk: Some(observe_watch_telemetry_chunk()),
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xe8afce5dfdbdcee5UL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
  ]
}

///|
pub fn observe_group() -> DevtoolsGroupDef {
  {
    name: "Observe",
    fingerprint: OBSERVE_FINGERPRINT,
    rpcs: observe_rpc_defs(),
  }
}

///|
/// The `Screenshot` RpcGroup layout table.
pub fn screenshot_rpc_defs() -> Array[DevtoolsRpcDef] {
  [
    {
      tag: "Capture",
      stream: true,
      payload: screenshot_request(),
      success: screenshot_chunk(),
      error: elements_watch_tree_error(),
      chunk: Some(screenshot_capture_chunk()),
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xa165764feb715c5bUL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
  ]
}

///|
pub fn screenshot_group() -> DevtoolsGroupDef {
  {
    name: "Screenshot",
    fingerprint: SCREENSHOT_FINGERPRINT,
    rpcs: screenshot_rpc_defs(),
  }
}

///|
/// The `Debugger` RpcGroup layout table.
pub fn debugger_rpc_defs() -> Array[DevtoolsRpcDef] {
  [
    {
      tag: "WatchDebugger",
      stream: true,
      payload: watch_history_request(),
      success: debugger_event(),
      error: elements_watch_tree_error(),
      chunk: Some(debugger_watch_debugger_chunk()),
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xe8afce5dfdbdcee5UL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "GetScriptSource",
      stream: true,
      payload: script_source_request(),
      success: script_source_chunk(),
      error: elements_watch_tree_error(),
      chunk: Some(debugger_get_script_source_chunk()),
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0x42fb2b28de7d8ffeUL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "SetBreakpoint",
      stream: false,
      payload: source_location(),
      success: breakpoint_result(),
      error: elements_watch_tree_error(),
      chunk: None,
      exit: debugger_set_breakpoint_exit(),
      payload_fingerprint: 0x877066bc043eebffUL,
      exit_fingerprint: 0x85469b00bb804122UL,
    },
    {
      tag: "RemoveBreakpoint",
      stream: false,
      payload: remove_breakpoint_request(),
      success: @rpc.SchemaBinaryLayout::Undefined,
      error: elements_watch_tree_error(),
      chunk: None,
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xd73e6286e29d0695UL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "SetPauseOnExceptions",
      stream: false,
      payload: pause_on_exceptions_request(),
      success: @rpc.SchemaBinaryLayout::Undefined,
      error: elements_watch_tree_error(),
      chunk: None,
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0x3a01c0bed7a29882UL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "DebugPause",
      stream: false,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: @rpc.SchemaBinaryLayout::Undefined,
      error: elements_watch_tree_error(),
      chunk: None,
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "DebugResume",
      stream: false,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: @rpc.SchemaBinaryLayout::Undefined,
      error: elements_watch_tree_error(),
      chunk: None,
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "DebugStep",
      stream: false,
      payload: debug_step_request(),
      success: @rpc.SchemaBinaryLayout::Undefined,
      error: elements_watch_tree_error(),
      chunk: None,
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0xce62f956444206cdUL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "GetProperties",
      stream: false,
      payload: get_properties_request(),
      success: properties_result(),
      error: elements_watch_tree_error(),
      chunk: None,
      exit: debugger_get_properties_exit(),
      payload_fingerprint: 0xadb71a44ef417f66UL,
      exit_fingerprint: 0xa6243de3d09e4c40UL,
    },
    {
      tag: "SetConditionalBreakpoint",
      stream: false,
      payload: conditional_breakpoint_request(),
      success: breakpoint_result(),
      error: elements_watch_tree_error(),
      chunk: None,
      exit: debugger_set_breakpoint_exit(),
      payload_fingerprint: 0xa2983ce8804eac69UL,
      exit_fingerprint: 0x85469b00bb804122UL,
    },
  ]
}

///|
pub fn debugger_group() -> DevtoolsGroupDef {
  {
    name: "Debugger",
    fingerprint: DEBUGGER_FINGERPRINT,
    rpcs: debugger_rpc_defs(),
  }
}

///|
/// The `Trees` RpcGroup layout table.
pub fn trees_rpc_defs() -> Array[DevtoolsRpcDef] {
  [
    {
      tag: "ListTreeKinds",
      stream: false,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: tree_kind_list(),
      error: elements_watch_tree_error(),
      chunk: None,
      exit: trees_list_tree_kinds_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0xbe2f360a8e1f961dUL,
    },
    {
      tag: "WatchTrees",
      stream: true,
      payload: watch_trees_request(),
      success: trees_chunk(),
      error: elements_watch_tree_error(),
      chunk: Some(trees_watch_trees_chunk()),
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0x0b0c26cf20a3768eUL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
    {
      tag: "TreeSnapshot",
      stream: true,
      payload: tree_snapshot_request(),
      success: trees_chunk(),
      error: elements_watch_tree_error(),
      chunk: Some(trees_watch_trees_chunk()),
      exit: elements_watch_tree_exit(),
      payload_fingerprint: 0x0b0c26cf20a3768eUL,
      exit_fingerprint: 0x2bf918bf85dbab47UL,
    },
  ]
}

///|
pub fn trees_group() -> DevtoolsGroupDef {
  { name: "Trees", fingerprint: TREES_FINGERPRINT, rpcs: trees_rpc_defs(), }
}

///|
/// The `Session` RpcGroup layout table.
pub fn session_rpc_defs() -> Array[DevtoolsRpcDef] {
  [
    {
      tag: "Hello",
      stream: false,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: session_service_info(),
      error: @rpc.SchemaBinaryLayout::Never,
      chunk: None,
      exit: session_hello_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0x01730123f382c26aUL,
    },
    {
      tag: "WatchSessions",
      stream: true,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: session_list(),
      error: @rpc.SchemaBinaryLayout::Never,
      chunk: Some(session_watch_sessions_chunk()),
      exit: app_devtools_logs_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0xeee39b68aaa2406eUL,
    },
    {
      tag: "Shutdown",
      stream: false,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: @rpc.SchemaBinaryLayout::Undefined,
      error: @rpc.SchemaBinaryLayout::Never,
      chunk: None,
      exit: app_devtools_logs_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0xeee39b68aaa2406eUL,
    },
    {
      tag: "Launch",
      stream: false,
      payload: session_launch_request(),
      success: session_record(),
      error: session_launch_error(),
      chunk: None,
      exit: session_launch_exit(),
      payload_fingerprint: 0x03ae402b7c555b98UL,
      exit_fingerprint: 0x566d61e731c79ac4UL,
    },
    {
      tag: "Relaunch",
      stream: false,
      payload: session_ref(),
      success: session_record(),
      error: session_launch_error(),
      chunk: None,
      exit: session_launch_exit(),
      payload_fingerprint: 0x7198c8117a894d3dUL,
      exit_fingerprint: 0x566d61e731c79ac4UL,
    },
    {
      tag: "Quit",
      stream: false,
      payload: session_ref(),
      success: @rpc.SchemaBinaryLayout::Undefined,
      error: session_launch_error(),
      chunk: None,
      exit: session_quit_exit(),
      payload_fingerprint: 0x7198c8117a894d3dUL,
      exit_fingerprint: 0xe6c4e369d8c28bfeUL,
    },
    {
      tag: "WatchLog",
      stream: true,
      payload: session_log_request(),
      success: session_log_line(),
      error: session_launch_error(),
      chunk: Some(session_watch_log_chunk()),
      exit: session_quit_exit(),
      payload_fingerprint: 0xf80c7c2e27f8bc35UL,
      exit_fingerprint: 0xe6c4e369d8c28bfeUL,
    },
  ]
}

///|
pub fn session_group() -> DevtoolsGroupDef {
  {
    name: "Session",
    fingerprint: SESSION_FINGERPRINT,
    rpcs: session_rpc_defs(),
  }
}

///|
/// The `NativeSession` RpcGroup layout table.
pub fn native_session_rpc_defs() -> Array[DevtoolsRpcDef] {
  [
    {
      tag: "Boot",
      stream: false,
      payload: native_session_boot_request(),
      success: @rpc.SchemaBinaryLayout::Json,
      error: native_session_boot_error(),
      chunk: None,
      exit: native_session_boot_exit(),
      payload_fingerprint: 0x6b0f92adcca1fa5bUL,
      exit_fingerprint: 0xc9f133fe7058d8a4UL,
    },
    {
      tag: "Frame",
      stream: false,
      payload: native_session_frame_request(),
      success: @rpc.SchemaBinaryLayout::Json,
      error: native_session_boot_error(),
      chunk: None,
      exit: native_session_boot_exit(),
      payload_fingerprint: 0x290d75c7385161eaUL,
      exit_fingerprint: 0xc9f133fe7058d8a4UL,
    },
    {
      tag: "Eval",
      stream: false,
      payload: native_session_eval_request(),
      success: native_session_eval_result(),
      error: native_session_boot_error(),
      chunk: None,
      exit: native_session_eval_exit(),
      payload_fingerprint: 0xbc3b7aacecfd61d9UL,
      exit_fingerprint: 0x887ec3019490e7acUL,
    },
    {
      tag: "Close",
      stream: false,
      payload: @rpc.SchemaBinaryLayout::Undefined,
      success: @rpc.SchemaBinaryLayout::Undefined,
      error: native_session_boot_error(),
      chunk: None,
      exit: native_session_close_exit(),
      payload_fingerprint: 0xaf63be4c8601b992UL,
      exit_fingerprint: 0xf0bc3537b8336ccbUL,
    },
  ]
}

///|
pub fn native_session_group() -> DevtoolsGroupDef {
  {
    name: "NativeSession",
    fingerprint: NATIVE_SESSION_FINGERPRINT,
    rpcs: native_session_rpc_defs(),
  }
}

///|
/// Every group, contract order (panel groups after AppDevtools and Registry).
pub fn devtools_groups() -> Array[DevtoolsGroupDef] {
  [
    app_devtools_group(),
    registry_group(),
    elements_group(),
    console_group(),
    stats_group(),
    tapes_group(),
    network_group(),
    performance_group(),
    observe_group(),
    screenshot_group(),
    debugger_group(),
    trees_group(),
    session_group(),
    native_session_group(),
  ]
}
