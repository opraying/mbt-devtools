# opraying/devtools

Portable (`native+js`) MoonBit foundation for encoding, bidirectional RPC framing/transport, live parameter Dials, and `UiHostSession`-based DevTools hub/agent/inspectors.

## Packages

- `opraying/devtools/SchemaBinary`: Transport-agnostic SchemaBinary binary codec and structural fingerprinting (stdlib-only).
- `opraying/devtools/Rpc`: Bidirectional RPC framing, in-process byte pipes, and RFC 6455 WebSocket framing over `SchemaBinary`.
- `opraying/devtools/Dials`: Live parameter Dials store, schema normalization, presets, and JSON snapshots (stdlib-only).
- `opraying/devtools/Devtools`: DevTools Hub, App Agent, `UiHostSession` tree/box snapshots, `@reactive.Graph` inspection, Effect UI inspection, CDP bus, and host traits over `Rpc`, `Dials`, `opraying/ui-host`, `opraying/reactive`, and `opraying/host-value`.

## Verify

```bash
./scripts/ci.sh
```
