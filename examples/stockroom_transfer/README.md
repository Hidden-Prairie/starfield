# Stockroom Transfer

An operator moves stock between Receiving and Sales floor. The monitor reads the two changes from one transaction. That gives it the matching before and after values even if the cache has already applied another move.

Use the [example prerequisites and local server](../README.md). From the repository root, publish the catalog fixture to `starfield-stockroom-transfer`, generate bindings, and set up the two demo bins:

```sh
bash scripts/example.sh stockroom_transfer
(cd examples/stockroom_transfer && gleam run -- setup)
```

In the monitor terminal, start watching and wait for `Receiving 10 | Sales floor 2 | total 12`:

```sh
cd examples/stockroom_transfer
gleam run -- monitor
```

In the operator terminal:

```sh
cd examples/stockroom_transfer
gleam run -- operator 3
gleam run -- operator 8
```

The first call prints `Committed`. The monitor prints one line from that commit:

```text
Receiving 10 → 7 | Sales floor 2 → 5
```

The second call prints `Rejected` and `Receiving 7 | Sales floor 5 | total 12`. It produces no change line on the monitor.

To repeat, stop the monitor with Ctrl+C, run `gleam run -- setup` in the operator terminal, then start the monitor again. Setup affects only the demo bins (IDs 101 and 102) in `starfield-stockroom-transfer`. The Catalog quickstart still uses its own database and Paper and Ink seeds.
