<p align="center"><img src="https://raw.githubusercontent.com/Hidden-Prairie/starfield/main/assets/starfield-icon.webp" alt="Starfield folded star map" width="140"></p>

# Starfield

Starfield is an unofficial SpacetimeDB client for Gleam on the Erlang VM. Generate typed bindings from a database schema, subscribe to rows, read a consistent local view, and call reducers with compiler-checked arguments.

See the [Starfield website](https://hidden-prairie.github.io/starfield/) for a simulated Catalog update, or browse the [generated guides and API reference](https://hidden-prairie.github.io/starfield/docs/).

<a id="quickstart"></a>

## Quickstart

The example uses SpacetimeDB Standalone and CLI **2.17.0**, Gleam **1.14.0**, Erlang/OTP **28.5**, Elixir and Mix **1.19.5**, and Rebar3 on your `PATH`. Use Python 3.10+ for binding generation. The fixture requires Node.js 22 and npm. Initialize the build tools with `mix local.hex --force` and `mix local.rebar --force` if needed. Make the installed Rebar3 executable available on `PATH`.

Start an isolated local server in one terminal.

```sh
spacetime version install 2.17.0
spacetime version use 2.17.0
spacetime start --listen-addr 127.0.0.1:3456 --data-dir "$(mktemp -d)"
```

In another terminal, publish the example and save its schema.

```sh
git clone https://github.com/Hidden-Prairie/starfield.git
cd starfield
(cd fixtures/catalog && npm install)
spacetime publish --server http://127.0.0.1:3456 --anonymous --yes \
  --module-path fixtures/catalog starfield-catalog
spacetime describe --server http://127.0.0.1:3456 --anonymous --json \
  starfield-catalog > /tmp/starfield-catalog-schema.json
python3 priv/starfield_generate.py /tmp/starfield-catalog-schema.json examples/catalog/src
(cd examples/catalog && gleam run)
```

The first run prints **Paper quantity 10 → 14**. The [runnable example](https://github.com/Hidden-Prairie/starfield/blob/main/examples/catalog/src/starfield_catalog.gleam) connects, waits for the snapshot, matches the server outcome to the generated reducer call, and reads the resulting row.

For a fresh consumer beside the checkout, run `gleam new catalog_demo` and add these entries under its existing `[dependencies]`.

```toml
starfield = { path = "../starfield" }
gleam_erlang = ">= 1.3.0 and < 2.0.0"
```

Run the same generator with `catalog_demo/src` as the destination. Copy the runnable example into that directory and run `gleam run -m starfield_catalog` in the consumer. Each successful run adds four to the current quantity.

Once you have a first update, browse the **Use cases** guide in the documentation or pick a [runnable example](https://github.com/Hidden-Prairie/starfield/tree/main/examples). They cover transaction changes, overlapping subscriptions, typed telemetry, and reconnecting a shared terminal game.

## Runtime contract

| API or event | Behavior |
| --- | --- |
| `connect`, `Connected`, `credentials` | Accepts an HTTP(S) or WS(S) server origin, database name or identity, and an optional token. `Connected` indicates the server provided an identity and token. The caller chooses whether to persist the token. |
| `subscribe`, `SnapshotApplied`, `SubscriptionRejected` | A handle identifies a query set. `SnapshotApplied` confirms the initial snapshot, including an empty snapshot. A rejected set emits `SubscriptionRejected` and is removed. |
| `Ready`, `view` | Reads and reducer submissions require readiness. Pending subscription changes temporarily suspend readiness. Each view is an immutable copy captured after a complete cache operation. Row order is unspecified. |
| `Changed` | One batch of effective row changes per committed transaction with visible changes. Replacements of the same primary key produce `Updated(before, after)`. Changes without a primary key are inserts and deletes. Initial snapshots and unsubscribe deltas use their lifecycle events. A subsequent view can include later commits. |
| `unsubscribe`, `Unsubscribed` | Removes one handle’s contribution to the view. Rows still covered by another subscription remain visible. |
| Generated reducer call and `ReducerFinished` | `Ok(call)` acknowledges local submission. The event reports `Committed`, `Rejected`, or `OutcomeUnknown`. Local argument validation happens before submission. `SubmissionUnknown` means the local wait expired after the request may have been queued. The cache applies a known commit before its outcome event. |
| `Disconnected`, `reconnect`, `close` | Reconnect is explicit. Disconnect clears the cache and resolves pending calls as uncertain. Reconnect uses the last issued token and reapplies retained handles. Wait for `Ready` again before reading. Close is idempotent. |

Keep the event subject owned by the process that drives the session. To read changes received while establishing readiness, take a fresh view at `Ready`. A call times out after ten seconds without a reducer result. The cache still applies any committed changes from a late result. Starfield never automatically retries a reducer.

<a id="supported-schema-types"></a>

## Supported schema types

| SpacetimeDB | Generated Gleam type | Representation |
| --- | --- | --- |
| `U8`, `U16`, `U32`, `U64`, `U128`, `U256` | `Int` | 0 through 2ⁿ−1. |
| `I8`, `I16`, `I32`, `I64`, `I128`, `I256` | `Int` | −2ⁿ⁻¹ through 2ⁿ⁻¹−1. BEAM integers preserve wide values exactly. |
| `Bool`, `String` | `Bool`, `String` | Native Gleam values. |
| `F32`, `F64` | `Float` | Finite values. F32 rounds to its wire precision. |
| Bytes and `Array<U8>` | `BitArray` | Byte-aligned values. |
| Other arrays, options | `List(a)`, `Option(a)` | Recursively typed elements and payloads. |
| Products, sums | Generated records and variants | Named fields and variants, including unit variants. |
| Identity, connection ID, UUID | `codec.Identity`, `String`, `String` | Canonical hexadecimal identifiers and hyphenated UUIDs. |
| Timestamp, time duration | `codec.Timestamp`, `codec.Duration` | Signed 64-bit microseconds. Timestamps use the Unix epoch. |

The generator accepts the V10 output of `spacetime describe --json` and the canonical V9 HTTP schema projection. Generation works offline with a saved schema. After a schema change, export again, regenerate into the same directory, and rebuild the consumer. Open a new session after deploying an incompatible schema. The generator owns only `starfield_bindings.gleam`. It validates before atomically replacing the file, removes bindings for deleted definitions, and retains exact server identifiers.

The first version supports persistent tables and reducer outcomes. Procedures, view and event-table bindings, typed reducer return values and error payloads, maps, anonymous product fields, submodules, and recursive types are outside the supported contract. Server rejection is surfaced as a typed outcome. Use a server origin with no URL path prefix.

## Reference and release checks

API declarations live in [starfield](https://github.com/Hidden-Prairie/starfield/blob/main/src/starfield.gleam) and [starfield/codec](https://github.com/Hidden-Prairie/starfield/blob/main/src/starfield/codec.gleam). Run `gleam docs build` to render the guides and API reference locally in `build/dev/docs/starfield/`.

Starfield uses [spacetimedbex 0.2.1](https://github.com/phiat/spacetimedbex/tree/v0.2.1) (MIT) for the v2 BSATN WebSocket connection, schema parsing, row encoding and decoding, and reference-counted cache storage. Starfield supplies the Gleam API, lifecycle, request correlation, transaction and readiness contracts, and offline binding generator. The separate `spacetimedb_ex` 0.2.0 package documents v1. The investigation found no publicly reusable `gleam-spacetimedb` package. The [organization’s verification run](https://github.com/Hidden-Prairie/starfield/actions/runs/48671327667) exercised the packaged BEAM bridge and transport with SpacetimeDB 2.17.0.

Run the checks from the repository root.

```sh
gleam format --check src test examples tests
gleam check
gleam test
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s tests
gleam docs build
gleam export hex-tarball
bash scripts/check-archive.sh
bash scripts/live.sh
```

The live suite starts a local server on port 3456 and a loopback-only fault proxy on port 3457. It builds a fresh consumer from the Hex archive, checks the Catalog quickstart, and runs the four examples with independent terminal processes. The official TypeScript SDK observer is pinned to 2.17.0. Its disposable bindings are generated by `spacetime generate --lang typescript --module-path fixtures/catalog --out-dir <temp-dir> --yes`. The release archive contains the project's Gleam source, its generated Erlang output, the BEAM bridge, the generator, and the project license. Third-party dependency sources and SDK-generated fixtures are excluded.

## License

Starfield is released under [The Unlicense](https://github.com/Hidden-Prairie/starfield/blob/main/LICENSE).
