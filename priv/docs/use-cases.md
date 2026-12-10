# Choose a Starfield example

Starfield runs in a Gleam process on the Erlang VM. Use it to maintain a local view of subscribed SpacetimeDB rows and submit reducers with generated Gleam types. A web frontend can display data from a BEAM service using Starfield; the package itself does not run in the browser.

| I want to… | Start here | What to look for |
| --- | --- | --- |
| Read and update an inventory row | [Catalog quickstart](index.html#quickstart) | Subscribe, wait for the snapshot, call a generated reducer, and read the updated row after `Committed`. |
| Report every stock transfer with its before and after counts | [Stockroom Transfer](https://github.com/Hidden-Prairie/starfield/tree/main/examples/stockroom_transfer) | Read the two affected rows from the same `Changed` transaction. A rejected transfer produces no change line. |
| Combine a department feed with pinned items | [Backstage Cue Board](https://github.com/Hidden-Prairie/starfield/tree/main/examples/backstage_cue_board) | Keep one handle per query set. A cue covered by both remains visible after either handle is removed. |
| Monitor structured telemetry | [Cold-Chain Monitor](https://github.com/Hidden-Prairie/starfield/tree/main/examples/cold_chain_monitor) | Decode a list of readings, a status variant, an optional diagnostic note, and a server timestamp. |
| Keep a shared board in sync through a disconnect | [Starcatchers](https://github.com/Hidden-Prairie/starfield/tree/main/examples/starcatchers) | Reconnect the same client, wait for a fresh view, and avoid replaying uncertain moves. |

## Generate bindings for your schema

Export your database schema with `spacetime describe --json`, following the [quickstart](index.html#quickstart), then run this from the Starfield checkout:

```sh
python3 priv/starfield_generate.py /path/to/schema.json /path/to/your_app/src
```

The generated `starfield_bindings` module contains row types, `<table>_rows` and `<table>_changes` accessors, and `call_<reducer>` functions. Names are based on your schema, so use the functions from your generated module. Generate again and rebuild after a change; start a new session after deploying an incompatible schema. See the [supported schema types and limits](index.html#supported-schema-types) before choosing what to model in persistent tables.

## Read the current view or inspect one commit

- **Render the current state:** Wait for the `SnapshotApplied` event for each subscription you need and for `Ready`. Take a fresh [`view`](starfield.html#view) and decode the tables with the generated row accessors. Treat `Ready` as a signal that the session can serve reads, not as proof that every query was accepted; handle `SubscriptionRejected` explicitly. Sort the decoded rows in your application if display order matters.
- **React to a specific commit:** Read the `Transaction` carried by `Changed` and pass it to the generated change accessors. For example, `catalog.item_changes(transaction)` provides the two updates from one stock transfer. A fresh `view` can already reflect later commits. An initial snapshot or an unsubscribe changes the view through its own lifecycle event, not through `Changed`.
- **Change which rows you watch:** Keep each [`subscribe`](starfield.html#subscribe) handle and remove the one you no longer need with [`unsubscribe`](starfield.html#unsubscribe). Track its `Unsubscribed` event and wait for `Ready` again before rebuilding your view. Other handles can still cover the same row.

## Handle reducer outcomes and recover from a disconnect

Save the `Call` returned by a generated reducer function and match it to `ReducerFinished`. `Ok(call)` confirms local submission. On `Committed`, the server outcome is known and any visible changes from the commit have already been applied. On `Rejected`, report failure. On `OutcomeUnknown` or `SubmissionUnknown`, reconcile against the database before deciding whether to issue the operation again. A late commit can still update the view, and Starfield never retries a reducer automatically.

On `Disconnected`, mark your display as stale and stop taking fresh reads or making writes. [`reconnect`](starfield.html#reconnect) on the same client reuses its latest credentials and reapplies retained subscriptions. Wait for the needed snapshots and `Ready`, then replace your displayed state with a fresh view. An application that needs to resume the same identity after a process restart should save the server-issued token itself and supply it to [`connect`](starfield.html#connect).
