# Cold-Chain Monitor

A simulated probe sends three batches for one shipment. The database timestamps and classifies each batch. The illustrative range is **2–8 °C** inclusive; choose real limits for the shipment you are monitoring.

Use the [example prerequisites and local server](../README.md). From the repository root, publish `starfield-cold-chain-monitor` and generate bindings:

```sh
bash scripts/example.sh cold_chain_monitor
```

Start the monitor terminal and wait for `Snapshot (demo range 2–8 °C):`:

```sh
cd examples/cold_chain_monitor
gleam run -- monitor
```

In the probe terminal, run the simulator once:

```sh
cd examples/cold_chain_monitor
gleam run -- probe
```

The monitor prints three batches with their actual server capture times (shown here as `…`):

```text
demo-shipment #1 | … µs since Unix epoch | 4–6 °C | normal
demo-shipment #2 | … µs since Unix epoch | 4–11 °C | excursion
demo-shipment #3 | … µs since Unix epoch | no readings | fault (probe disconnected)
```

Start another monitor to see the same records, sorted by batch ID, in its snapshot. The first two batches have no diagnostic note. The fault has an empty readings list.

Stop monitors with Ctrl+C. To repeat the simulator, run `bash scripts/example.sh cold_chain_monitor --reset` from the root before restarting the monitor and probe. This clears only `starfield-cold-chain-monitor`. The simulator uses fixed batch IDs; running it twice without reset rejects the duplicates.
