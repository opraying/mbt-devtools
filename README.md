# opraying/devtools

Portable (`native+js`) MoonBit foundation for layout-driven `SchemaBinary` encoding, bidirectional `Rpc` framing/transport, live `Dials` tuning, flight-recorder `Tape` validation, and `UiHostSession`-based `Devtools` inspection.

- **Supported targets**: `native+js`

## Packages

| Package | Target | Role |
| --- | --- | --- |
| `opraying/devtools/SchemaBinary` | `native+js` | Stdlib-only layout-driven binary codec and structural fingerprinting (`SchemaBinaryLayout`, `SchemaBinaryValue`, `schema_binary_encode_layout`, `schema_binary_decode_layout`) |
| `opraying/devtools/Rpc` | `native+js` | Bidirectional RPC framing, `FrameParser`, `RpcClient`, in-process pipes (`transport_in_process`), TCP/UDP & RFC 6455 WebSocket framing over `SchemaBinary` |
| `opraying/devtools/Dials` | `native+js` | Live tuning store (`DialStore`, `DialPanel`, `DialControlMeta`, `DialControlKind`, `DialValue`) |
| `opraying/devtools/Tape` | `native+js` | Flight-recorder tape ring (`TapeRing`, `Tape`), JSON validation (`validate_tape_text`), and frame expansion (`expand_frames`) |
| `opraying/devtools/Devtools` | `native+js` | `DevtoolsHub`, `UiHostDevtools`, `DevtoolsWsHost`, `WsDevtoolsServer`, `WsDevtoolsClient`, `collect_ui_host_telemetry`, tree/box snapshots, `@Reactive.Graph` & craft diagnostics |

## Usage

Add to `moon.mod`:

```json
"import": {
  "opraying/devtools": "0.2.15"
}
```

Start a WebSocket DevTools host on an existing `UiHostSession`:

```moonbit
let host = @Devtools.DevtoolsWsHost::start(
  session,
  host="127.0.0.1",
  port=0,
  app_id="example.app",
  app_name="ExampleApp",
  platform="macos",
  announce=false,
).unwrap()
let port = host.bound_port()
ignore(host.poll(now_ms=100.0))
host.close()
```

Use `Dials` for live tuning parameters (same store drives in-app panels and remote consoles):

```moonbit
let dials = @Dials.DialStore::new()
let physics = dials.register(
  @Dials.panel("physics", "Physics", [
    @Dials.slider("stiffness", 260.0, min=50.0, max=500.0, step=10.0),
    @Dials.toggle("paused", false),
    @Dials.select("mode", "fast", [("fast", "Fast"), ("exact", "Exact")]),
    @Dials.color("tint", "#ffcc00"),
    @Dials.spring("motion"),          // folder + spring editor hint
    @Dials.point2d("center", 0.5, 0.5),
    @Dials.action("respawn"),
  ]),
)
let k = physics.num("stiffness")    // typed per-frame reads
let off = physics.on_action("respawn", fn() { () })
// Remote consoles: DevtoolsWsHost::start(..., dials=Some(dials)) serves GetDials / DialCommand
// and pushes DialsChanged (topic "dials"); DevtoolsDialsClient mirrors and edits it from
// any native or js console (UiNativeDevtools.remote_dials_source renders it with dials_panel()).
```

Control kinds on the wire are `slider`, `toggle`, `text`, `color`, `select`, `action`, `folder`; richer editors (`spring`, `point2d`, `vec3`, `origin`, `gradient`, `shape3d`, `stepper`) are carried by the `widget` hint and degrade to the base kind.

## Runtime Caveats

- Package layering is strictly acyclic: `SchemaBinary` → `Rpc` → `Dials` / `Tape` → `Devtools`.
- `Rpc` uses a small portable C stub (`native_tcp.c`) on `--target native` for socket I/O; `SchemaBinary`, `Dials`, and `Tape` are pure MoonBit.
- `DevtoolsWsHost::start` and `WsDevtoolsServer::bind` require a native TCP listener (`--target native`); `WsDevtoolsClient` works on both `native` and `js`.

## Changelog & License

See [CHANGELOG.md](CHANGELOG.md) and [LICENSE](LICENSE) (Apache-2.0).