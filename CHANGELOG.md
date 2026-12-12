# Changelog

## [0.2.15] - 2026-12-12

_Milestone m1: pin-update._

## [0.2.14] - 2026-12-12

_Milestone m0: pin-update._

## [0.2.13] - 2026-12-12

_Milestone m0: pin-update, unpublished._

## 0.2.13

- Fix: `RunCraftAudit` no longer reports legitimate layout changes as `sizes_steady` faults. It stepped `SizesSteadyAudit` once per RPC on a synthetic +16.7 ms clock, so two audits many frames apart (every client connect / refresh asks for one) turned any scroll, tab switch or window resize in between into a `Jump` plus a `VelocitySpike` (velocity = delta / 16.6667 ms), and the faults accumulated for the life of the process (a live Verx Studio target showed `faults=996`, all `sizes_steady`). New `UiHostDevtools::check_sizes_steady_at_frame` compares only samples of consecutive frames and re-baselines after a gap or on the same frame; `check_sizes_steady` is unchanged.
- Test: `Devtools/sizes_steady_rpc_test.mbt` (gap re-baseline, repeated audits of one frame, a jump between consecutive frames still reported).

## 0.2.10

- Fix: `Rpc/native_tcp.c` no longer maps `WSAENOTCONN` from `send()` / `recv()` to "would block" unconditionally on Windows. Winsock reports `WSAENOTCONN` both while a non-blocking `connect()` is pending and after it failed, so a refused connect polled forever; the state is now resolved with a zero-timeout `select()` (writefds / exceptfds) plus `SO_ERROR`, and a failed connect surfaces as an error. POSIX `read` / `write` likewise return the `SO_ERROR` code instead of retrying on `ENOTCONN` after a failed connect.
- Test: `Rpc/tcp_native_wbtest.mbt` (native) covers a refused connect and a loopback connect / write / read.

## 0.2.9

- Feat: Effect UI inspector timeline. New `EffectUiEntrySnapshot {seq, path, kind, detail, model_json}` + `effect_ui_entries_json` serializer; `UiHostDevtools` gains `effect_ui_entries~` / `effect_ui_restore~` providers (setters for late attach). Extended RPCs `"GetEffectUiEntries"` (last 1024 entries, redacted models, absolute seqs) and `"EffectUiTimeTravel"` (`{seq}` -> restore callback -> frame sync) serve the inspector Messages list, per-entry model diffs, and time travel over both `RpcPipes` and `WsDevtoolsServer`.

## 0.2.8

- Feat: serve the guest `"effect-ui"` Trees kind end-to-end. `UiHostDevtools::new` gains `effect_ui~` (and `set_effect_ui_provider` for late attach) taking `() -> Array[EffectUiNodeSnapshot]`; `sync_frame` refreshes `effect_ui_snapshots()`. `ListTreeKinds` now advertises `effect-ui` (available only when a provider is bound, otherwise `"no Effect UI root mounted"`), and `WatchTrees(kind="effect-ui")` serves real component rows (`kind`=component, `name`=path, attrs `component`/`path`/redacted `model`/`lastMessage`/`seq`/`commands`/`subscriptions`) instead of mislabelled layout rows. New pure converters `effect_ui_tree_row` / `effect_ui_node_attrs` mirror `effect_ui_tree_snapshot_json`.

## 0.2.7

- Fix: `Rpc/native_tcp.c` links `ws2_32.lib` itself on Windows (`#pragma comment(lib, ...)` under MSVC and clang-cl), so consumers of the native TCP / WebSocket transport link without a box-only Winsock flag.

## 0.2.6

- Deps: align `opraying/host-value@0.2.0`, `opraying/reactive@0.1.6`, `opraying/fabric@0.5.24`, and `opraying/ui-host@0.1.43`.

## 0.2.5

- Feat: add `"GetNodeStyles"` unary RPC returning live Chrome-DevTools-grade `box_model` (resolved Taffy `margin`/`border`/`padding`/`gap` + rect), `computed` (`display`, `flex_direction`, `align_items`, `justify_content`, `overflow`, `opacity`, `border_radius`, `border_width`, `fg_hex`, `bg_hex`, `chrome_mode`, `font_size`, `font_weight`, `z_index`, `pointer_events`), `classes`, and `a11y` (`role`, `aria_label`, `aria_checked`, `testid`, `focusable`, `pressable`, `wcag_contrast`) over both `RpcPipes` and `WsDevtoolsServer`.
- Feat: add `"set_class"` action (`{ action: "set_class", node_id, text }`) to `"RemoteControl"` RPC for live class mutation, flush, and frame sync.

## 0.2.4

- Fix: preserve real semantic node `kind` tags in `MemoryCoreTrees::snapshot` (`stamp_kind` reserved for `trees_fixed_source` only) and strip `"ui:"` / `"ui:custom:"` prefixes in `collect_kernel_node_boxes` (`root`, `vstack`, `hstack`, `button`, `label`, etc.).
- Feat: extract non-sensitive `text` previews alongside `class` and `role` in `sync_kernel_tree_attrs` (auto-redacted if password/secure).
- Feat: add 4 live remote introspection & control RPCs (`"RunCraftAudit"`, `"GetTelemetry"`, `"StepFrame"`, `"RemoteControl"` supporting `click_node`, `click_point`, `scroll_node`, `edit_node`, `tape_start`, `tape_stop`, `tape_replay`) across both `RpcPipes` and `WsDevtoolsServer` via `DevtoolsHub` + `UiHostDevtools::handle_extended_unary`.

## 0.2.3

- Fix: preserve real layout `(box_x, box_y)` coordinates in `TreeRowMem`, `collect_kernel_tree_rows`, `trees_chunk_rows`, `trees_chunk_rows_with_attrs`, `protocol_encode_elements_node`, and `native_encode_tree_row` (`WatchTrees` RPC) instead of emitting hardcoded `0.0`.
- Feat: sync live `UiHostSession` node `class` and `role` attributes into `MemoryCoreTrees` (`sync_kernel_tree_attrs`) during `UiHostDevtools::sync_frame` without clobbering manual `set_node_attrs` entries.

## 0.2.2

- Deps: bump `opraying/reactive@0.1.6`, `opraying/fabric@0.5.23`, and `opraying/ui-host@0.1.35`.
- Feat: add `[W2-P0-3]` secret redaction (`Devtools/redacted.mbt`: `is_sensitive_key`, `redact_sensitive_value`, `redact_sensitive_pairs`, `redact_json_value`, `redact_json_text`) consuming `@reactive.Redacted`, wired into `UiHostDiagnostics` (`ExportMetrics`, `HostJournal`, `RuntimeConfiguration`), `ProtocolStats`, `MemoryCoreTrees`/`WatchTrees` node attrs (`set_node_attrs`), and `effect_ui_tree_snapshot_json`.
- Feat: surface expanded `HostTesting` craft gates (`contrast_faults`, `unasked_frame_faults`, `focus_visible_faults` via `run_extended_audit` / `check_contrast` / `check_unasked_frames` / `check_focus_visible`) and `SizesSteadyAudit` (`check_sizes_steady`, `sizes_steady_summary`) in `UiHostDevtools`, `UiHostTelemetrySnapshot`, `UiHostDiagnostics`, and `ProtocolStats`.

## 0.2.1

- Fix: add non-blocking `OutboundWriteQueue` (`ByteTransport::write_step`) in `Devtools/ws_server.mbt` (`WsDevtoolsServer` & `WsDevtoolsClient`), fixing `EAGAIN` / `"tcp write would block"` aborts when transferring large (`>= 1.25 MB` Retina PNG `Capture` / `3,000+`-node `WatchTrees`) payloads over same-thread loopback TCP.
- Fix: fix 64-bit extended payload length encoding (`len > 0xffff`) in `Rpc/ws.mbt` (`ws_encode_frame`) using `Int64` bit shifts so frames `> 64 KB` decode cleanly without spurious `"websocket message too large"`.
- Perf: chunk `WatchTrees` snapshots at `256` nodes per `Chunk` in `Devtools/native_rpc.mbt` and default `Capture` `chunkSize` to `65536` bytes when omitted.

## 0.2.0

- Deps: bump `opraying/reactive@0.1.5`, `opraying/ui-host@0.1.31`, and add `opraying/fabric@0.5.22`.
- Feat: add unified telemetry & diagnostics bridge (`Devtools/telemetry_bridge.mbt`: `UiHostTelemetrySnapshot`, `collect_ui_host_telemetry`, `telemetry_snapshot_json`, `publish_telemetry_to_protocol`, `UiHostDiagnostics` serving `ExportMetrics`, `HostJournal`, `RuntimeConfiguration`) and reactive causal/read-guard serializers (`reactive_causal_json`, `reactive_read_guard_json` in `Devtools/reactive_inspect.mbt`).
- Feat: extend `UiHostDevtools[Node]` (`Devtools/ui_host_agent.mbt` + `Devtools/ui_host_control.mbt`) with optional `graph`, `causal`, `work_meter`, plus `run_audit(highlight_first~)`, `check_layout_parity()`, `step_frame(dt_ms~)`, `dispatch_input_tape()`, `start_recording_tape()`, `stop_recording_tape()`, `capture_film_step(...)`, `diagnostics()`, `telemetry()`, and SchemaBinary `Diagnostics` RPC handling in `DevtoolsHub`.

## 0.1.1

- `Devtools`: add portable `KernelNodeFrames[Node]` and `UiHostDevtools[Node]` binding live `UiHostSession[Node]` layout/hit-testing/tree snapshots directly into SchemaBinary `RpcPipes` (`devtools.hub` and `devtools.app`)

## 0.1.0

- Initial standalone extraction from `holt` (`opraying/devtools@0.1.0`, `native+js`):
  - `SchemaBinary`: portable SchemaBinary codec & structural fingerprinting
  - `Rpc`: portable RPC framing, byte transport, and RFC 6455 WebSocket framing
  - `Dials`: live parameter Dials store, schema, and presets
  - `Devtools`: DevTools Hub/Agent, `UiHostSession` tree/box snapshots (`collect_kernel_node_boxes`), Reactive/Effect-UI inspectors, and CDP/diagnostics traits



