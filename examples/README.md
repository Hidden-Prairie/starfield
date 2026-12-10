# Starfield examples

| To learn how to… | Run |
| --- | --- |
| Connect, call a reducer, and see your first update | [Catalog quickstart](../README.md#quickstart) |
| Read two changes from one committed transaction | [Stockroom Transfer](stockroom_transfer/) |
| Keep a pinned row when an overlapping feed goes away | [Backstage Cue Board](backstage_cue_board/) |
| Decode lists, variants, optional notes, and a server timestamp | [Cold-Chain Monitor](cold_chain_monitor/) |
| Share a live terminal board and recover it after a disconnect | [Starcatchers](starcatchers/) |

These examples use the [quickstart toolchain](../README.md#quickstart), including SpacetimeDB Standalone and CLI 2.17.0, Gleam on Erlang, Node.js 22.23.5, npm, and Python 3.10+. Activate CLI 2.17.0 and start one server in its own terminal:

```sh
spacetime version install 2.17.0
spacetime version use 2.17.0
spacetime start --listen-addr 127.0.0.1:3456 --data-dir "$(mktemp -d)"
```

Run the setup commands from the repository root. Each example uses its own database on this server. The setup script builds and publishes the TypeScript module, exports the live schema, and generates local Gleam bindings. It stores the local server's publishing identity in the ignored `.starfield-examples/` directory so the same checkout can reset its demos. Keep that directory while you use those databases.

Keep the server running while using the examples. Its temporary data directory can be removed after stopping it.
