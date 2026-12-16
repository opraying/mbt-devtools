// Portable SchemaBinary encoding, bidirectional RPC framing/transport, Dials tuning store,
// and UiHostSession-based DevTools protocol hub/agent (native+js).

name = "opraying/devtools"

version = "0.2.15"

repository = "https://github.com/opraying/mbt-devtools"

readme = "README.md"

license = "Apache-2.0"

keywords = [
  "devtools",
  "rpc",
  "schema-binary",
  "dials",
  "inspector",
  "transport",
  "moonbit",
]

preferred_target = "native"

supported_targets = "native+js"

description = "Portable MoonBit SchemaBinary encoding, bidirectional RPC transport/framing, live Dials store, and UiHostSession-based DevTools hub/agent/inspectors (native+js)."

import {
  "opraying/host-value@0.3.0",
  "opraying/reactive@0.1.8",
  "opraying/fabric@0.5.26",
  "opraying/ui-core@0.1.0",
  "opraying/ui-runtime@0.1.0",
}
