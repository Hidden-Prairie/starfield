# Starcatchers

Two to four ships chase one star on a shared 12×8 board. The first turn can be a race: A and B start on either side of the star. The server rejects moves off the board or into another ship. It moves the ship, updates the score, and places the next star on a free cell in one transaction.

Use the [example prerequisites and local server](../README.md). From the repository root, publish `starfield-starcatchers` and generate bindings, then start player A:

```sh
bash scripts/example.sh starcatchers
cd examples/starcatchers
gleam run
```

In a second terminal, from the repository root, start player B:

```sh
cd examples/starcatchers
gleam run
```

Wait for both ships to appear. A can enter `d` and B can enter `a`. Each terminal redraws when any ship moves, even while its player is idle. On the first pickup, both boards show one player with one point and the new star at column 0, row 1 (counting from zero). A third or fourth player can run the same command while the round is underway.

Use **W/A/S/D then Enter** to move and **Q then Enter** to quit. The heading identifies your ship, the star is `*`, and the scores are below the board. The first player to five wins. A seated player presses **N then Enter** to start the next round with the same seats and zero scores.

Each process starts with its own server identity. Leave the terminal open during a transport interruption: it reconnects the existing client, waits for a fresh board, and keeps your seat and score. Input is ignored during recovery, and an uncertain move is never replayed. Quitting discards that process’s credentials but leaves its seat reserved in the demo. To start over with a different group, quit all the clients and run `bash scripts/example.sh starcatchers --reset` from the root. This clears only `starfield-starcatchers` and makes all four seats available again.
