# Backstage Cue Board

The crew has two independent subscriptions: a department feed and one pinned cue. A cue covered by both appears once and stays visible until both subscriptions are removed.

Use the [example prerequisites and local server](../README.md). From the repository root, publish `starfield-backstage-cue-board` and generate bindings:

```sh
bash scripts/example.sh backstage_cue_board
```

Start the crew terminal:

```sh
cd examples/backstage_cue_board
gleam run -- crew
```

Type `follow lighting`, `pin 12`, then `drop`, one command per line. The first display has cues 11 and 12. Pinning keeps the same two rows. After `drop`, the board shows only `12 lighting Spotlight on [standby]`.

In the stage manager terminal:

```sh
cd examples/backstage_cue_board
gleam run -- stage_manager advance 12 go
```

The crew now sees `12 lighting Spotlight on [go]` without typing anything. Type `unpin` and the board becomes empty. Start a second crew terminal and type `follow lighting` to see cue 12 already at `go`. The stage manager can then run `gleam run -- stage_manager advance 12 complete`.

Type `q` to leave the crew terminal. To restore the seed cues, stop the clients and run `bash scripts/example.sh backstage_cue_board --reset` from the root. This clears only `starfield-backstage-cue-board` and seeds it again.
