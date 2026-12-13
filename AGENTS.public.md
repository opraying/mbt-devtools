# opraying/devtools — Consumer Guide

## Architecture

`opraying/devtools` is structured in strict acyclic layers (`SchemaBinary` → `Rpc` → `Dials` / `Tape` → `Devtools`). `SchemaBinary` encodes typed layouts with structural fingerprints, `Rpc` frames unary/streaming calls over byte pipes or WebSockets, `Dials` and `Tape` manage live parameters and input recordings, and `Devtools` attaches `UiHostDevtools` / `DevtoolsWsHost` to any `UiHostSession`.

## Packages

- `opraying/devtools/SchemaBinary` (`native+js`): `SchemaBinaryLayout`, `SchemaBinaryValue`, `schema_binary_encode_layout`, `schema_binary_decode_layout`, `schema_binary_layout_fingerprint`.
- `opraying/devtools/Rpc` (`native+js`): `RpcClient`, `FrameParser`, `TransportConn`, `transport_in_process`, `ws_accept_stream`, `ws_encode_binary_frame`.
- `opraying/devtools/Dials` (`native+js`): `DialStore`, `DialPanel`, `DialControlMeta`, `DialControlKind`, `DialValue`.
- `opraying/devtools/Tape` (`native+js`): `TapeRing`, `Tape`, `create_tape_ring`, `record_tape_frame`, `export_tape_ring`, `validate_tape_text`, `expand_frames`.
- `opraying/devtools/Devtools` (`native+js`): `DevtoolsHub`, `UiHostDevtools`, `DevtoolsWsHost`, `WsDevtoolsServer`, `WsDevtoolsClient`, `FnServeFrameSource`, `collect_ui_host_telemetry`.

## Common Usage Patterns

```moonbit
// Attach in-process agent + WebSocket server to a UiHostSession
let host = @Devtools.DevtoolsWsHost::start(
  session,
  host="127.0.0.1",
  port=0,
  app_id="example.app",
  app_name="Example",
  platform="macos",
  announce=false,
).unwrap()
// Pump incoming RPCs and surface broadcasts in your frame/event loop:
ignore(host.poll(now_ms=now_ms))
host.close()
```

- Use `transport_in_process()` with `RpcClient::new` or `UiHostDevtools::pipes()` for zero-socket loopback testing across `native` and `js`.

## Consumer Invariants & Pitfalls

- **Pump `poll()` regularly**: `DevtoolsWsHost::poll` and `RpcClient::pump` are non-blocking; drive them on your runloop or frame tick so handshakes, heartbeats, and RPC replies advance.
- **Close hosts on shutdown**: call `host.close()` (or `agent.detach()`) to release listeners and unsubscribe `UiHostSession` event sinks.
- **Preserve layout fingerprints**: `schema_binary_encode_layout_fp` / `schema_binary_decode_layout_fp` reject mismatched fingerprints; keep client and server `SchemaBinaryLayout` definitions aligned.
- **Keep `Dials` and `Tape` decoupled**: neither `Dials` nor `Tape` depends on `UiHost` or `Rpc`, so they can be imported directly in headless models.
