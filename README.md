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

Use `Dials` for live tuning parameters:

```moonbit
let dials = @Dials.DialStore::new()
dials.register_panel(
  id="physics",
  name="Physics",
  [{ path: "stiffness", label: "Stiffness", kind: Slider(50.0, 500.0, 10.0) }],
  defaults=[("stiffness", Num(260.0))],
)
```

## Runtime Caveats

- Package layering is strictly acyclic: `SchemaBinary` → `Rpc` → `Dials` / `Tape` → `Devtools`.
- `Rpc` uses a small portable C stub (`native_tcp.c`) on `--target native` for socket I/O; `SchemaBinary`, `Dials`, and `Tape` are pure MoonBit.
- `DevtoolsWsHost::start` and `WsDevtoolsServer::bind` require a native TCP listener (`--target native`); `WsDevtoolsClient` works on both `native` and `js`.

## Changelog & License

See [CHANGELOG.md](CHANGELOG.md) and [LICENSE](LICENSE) (Apache-2.0).
