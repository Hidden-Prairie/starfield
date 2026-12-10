"""Drive the documented terminals against the isolated server from scripts/live.sh."""

from collections import deque
from contextlib import ExitStack
from dataclasses import dataclass
import os
from pathlib import Path
from queue import Empty, Queue
import re
import signal
import subprocess
import sys
from threading import Thread
from time import monotonic


ROOT = Path(__file__).resolve().parents[1]
TIMEOUT = 20


def run(example, *args):
    result = subprocess.run(
        ["gleam", "run", "--", *args],
        cwd=ROOT / "examples" / example,
        capture_output=True, text=True, encoding="utf-8", timeout=TIMEOUT,
    )
    assert result.returncode == 0, result.stdout + result.stderr
    return result.stdout


def reset(example):
    result = subprocess.run(
        ["bash", "scripts/example.sh", example, "--reset"], cwd=ROOT,
        capture_output=True, text=True, encoding="utf-8", timeout=60,
    )
    assert result.returncode == 0, result.stdout + result.stderr


class Terminal:
    def __init__(self, example, *args, server="http://127.0.0.1:3456"):
        self.process = subprocess.Popen(
            ["gleam", "run", "--", *args],
            cwd=ROOT / "examples" / example,
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, encoding="utf-8", start_new_session=True,
            env={**os.environ, "STARFIELD_SERVER": server},
        )
        self.output = Queue()
        self.transcript = []
        self.reader = Thread(target=self.read, daemon=True)
        self.reader.start()

    def read(self):
        for raw in self.process.stdout:
            line = raw.rstrip()
            self.transcript.append(line)
            self.output.put(line)
        self.output.put(None)

    def send(self, command):
        self.process.stdin.write(command + "\n")
        self.process.stdin.flush()

    def wait(self, matches, deadline=None):
        deadline = monotonic() + TIMEOUT if deadline is None else deadline
        try:
            while monotonic() < deadline:
                line = self.output.get(timeout=max(0, deadline - monotonic()))
                if line is None:
                    break
                if matches(line):
                    return line
        except Empty:
            pass
        raise AssertionError("Expected terminal output:\n" + "\n".join(self.transcript[-75:]))

    def expect(self, expected):
        return self.wait(lambda line: line == expected)

    def cues(self, *expected):
        self.expect("Visible cues:")
        for line in expected:
            self.next_line(line)
        self.next_line("")

    def next_line(self, expected):
        actual = self.wait(lambda _: True)
        assert actual == expected, (expected, actual)

    def board(self, matches=lambda _: True):
        deadline = monotonic() + TIMEOUT
        while monotonic() < deadline:
            head = self.wait(lambda line: line.startswith("Round "), deadline)
            rows = tuple(self.wait(lambda _: True, deadline)[1:-1] for _ in range(8))
            scores = self.wait(lambda _: True, deadline)
            assert scores.startswith("Scores: "), scores
            controls = self.wait(lambda _: True, deadline)
            assert controls.startswith("WASD + Enter"), controls
            header = re.fullmatch(r"Round (\d+) \| you ([A-D])(?: \| winner ([A-D]))?", head)
            assert header and all(len(row) == 12 for row in rows), (head, rows)
            frame = Frame(
                int(header[1]), header[2], header[3], rows,
                tuple((entry[0], int(entry[2:])) for entry in scores[8:].split()),
            )
            if matches(frame):
                return frame
        raise AssertionError("Board did not converge:\n" + "\n".join(self.transcript[-75:]))

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.process.stdin.close()
        try:
            self.process.wait(timeout=2)
        except subprocess.TimeoutExpired:
            os.killpg(self.process.pid, signal.SIGTERM)
            self.process.wait(timeout=5)
        self.reader.join(timeout=5)
        self.process.stdout.close()


def stockroom():
    initial = "Receiving 10 | Sales floor 2 | total 12"
    assert initial in run("stockroom_transfer", "setup")
    with Terminal("stockroom_transfer", "monitor") as monitor:
        monitor.expect(initial)
        committed = run("stockroom_transfer", "operator", "3")
        assert "Committed" in committed
        monitor.expect("Receiving 10 → 7 | Sales floor 2 → 5")
        rejected = run("stockroom_transfer", "operator", "8")
        assert "Rejected" in rejected
        assert "Receiving 7 | Sales floor 5 | total 12" in rejected
    assert [line for line in monitor.transcript if "→" in line] == [
        "Receiving 10 → 7 | Sales floor 2 → 5",
    ]
    assert initial in run("stockroom_transfer", "setup")
    print("Stockroom Transfer: one transaction, total preserved, overdraw rejected", flush=True)


def backstage():
    first = "11 lighting House lights down [standby]"
    spotlight = "12 lighting Spotlight on [standby]"
    spotlight_go = "12 lighting Spotlight on [go]"
    with Terminal("backstage_cue_board", "crew") as crew:
        crew.cues("  (none)")
        crew.send("follow lighting")
        crew.cues(first, spotlight)
        crew.send("pin 12")
        crew.cues(first, spotlight)
        crew.send("drop")
        crew.cues(spotlight)
        assert "Committed" in run("backstage_cue_board", "stage_manager", "advance", "12", "go")
        crew.cues(spotlight_go)
        crew.send("unpin")
        crew.cues("  (none)")
        with Terminal("backstage_cue_board", "crew") as late:
            late.cues("  (none)")
            late.send("follow lighting")
            late.cues(first, spotlight_go)
            # Dropping a pin while the feed remains is also independent.
            late.send("pin 12")
            late.cues(first, spotlight_go)
            late.send("unpin")
            late.cues(first, spotlight_go)
            assert "Committed" in run("backstage_cue_board", "stage_manager", "advance", "12", "complete")
            late.cues(first, "12 lighting Spotlight on [complete]")
    reset("backstage_cue_board")
    with Terminal("backstage_cue_board", "crew") as restored:
        restored.cues("  (none)")
        restored.send("follow lighting")
        restored.cues(first, spotlight)
    print("Backstage Cue Board: overlap, independent removal, live advance and late join", flush=True)


def cold_chain():
    def batches(terminal):
        return [terminal.wait(lambda line: line.startswith("demo-shipment #")) for _ in range(3)]

    snapshot = "Snapshot (demo range 2–8 °C):"
    with Terminal("cold_chain_monitor", "monitor") as monitor:
        monitor.expect(snapshot)
        probe = run("cold_chain_monitor", "probe")
        assert all(f"Batch {i}: Committed" in probe for i in (1, 2, 3)), probe
        observed = batches(monitor)
        for i, status in enumerate((
            "4–6 °C | normal", "4–11 °C | excursion", "no readings | fault (probe disconnected)",
        ), 1):
            assert re.fullmatch(
                rf"demo-shipment #{i} \| [1-9]\d* µs since Unix epoch \| {re.escape(status)}",
                observed[i - 1],
            ), observed
        with Terminal("cold_chain_monitor", "monitor") as late:
            late.expect(snapshot)
            assert batches(late) == observed
    reset("cold_chain_monitor")
    assert run("cold_chain_monitor", "probe").count("Committed") == 3
    print("Cold-Chain Monitor: three typed results and identical late snapshot", flush=True)


@dataclass(frozen=True)
class Frame:
    round: int
    you: str
    winner: str | None
    rows: tuple
    scores: tuple

    def world(self):
        return self.round, self.winner, self.rows, self.scores

    def position(self, marker):
        return next((row.index(marker), y) for y, row in enumerate(self.rows) if marker in row)


DIRECTIONS = {"w": (0, -1), "a": (-1, 0), "s": (0, 1), "d": (1, 0)}


def route(frame):
    target = frame.position("*")
    start = frame.position("A")
    blocked = {frame.position(ship) for ship, _ in frame.scores if ship != "A"}
    frontier = deque([(start, [])])
    visited = {start}
    while frontier:
        (x, y), path = frontier.popleft()
        if (x, y) == target:
            return path
        for key, (dx, dy) in DIRECTIONS.items():
            cell = (x + dx, y + dy)
            if 0 <= cell[0] < 12 and 0 <= cell[1] < 8 and cell not in blocked | visited:
                visited.add(cell)
                frontier.append((cell, [*path, (key, cell)]))
    raise AssertionError("No path to star")


def starcatchers(control):
    with ExitStack() as stack:
        def player(**kwargs):
            return stack.enter_context(Terminal("starcatchers", **kwargs))

        a = player(server="http://127.0.0.1:3457")
        a.board(lambda frame: frame.you == "A")
        b = player()
        start = b.board(lambda frame: frame.you == "B" and len(frame.scores) == 2)
        a.board(lambda frame: frame.world() == start.world())
        assert start.scores == (("A", 0), ("B", 0))
        assert [start.position(mark) for mark in "A*B"] == [(0, 0), (1, 0), (2, 0)]

        a.send("w")
        a.expect("Move rejected: edge, occupied cell, or finished round.")
        assert a.board().world() == start.world()

        # Give both clients the same target and submit both moves without waiting.
        a.send("d")
        b.send("a")
        race = a.board(lambda frame: frame.position("*") == (0, 1))
        b.board(lambda frame: frame.world() == race.world())
        assert sum(score for _, score in race.scores) == 1
        winner = next(ship for ship, score in race.scores if score == 1)
        assert race.position(winner) == (1, 0)
        loser = b if winner == "A" else a
        rejected = "Move rejected: edge, occupied cell, or finished round."
        if loser.transcript.count(rejected) < (2 if loser is a else 1):
            loser.expect(rejected)

        b.send("s")
        idle_update = a.board(lambda frame: frame.position("B") == (race.position("B")[0], 1))
        b.board(lambda frame: frame.world() == idle_update.world())
        c = player()
        late = c.board(lambda frame: frame.you == "C")
        assert late.scores[:2] == idle_update.scores and late.position("*") == (0, 1)
        assert late.position("A") == race.position("A") and late.position("B") == idle_update.position("B")
        d = player()
        four = d.board(lambda frame: frame.you == "D")
        for terminal in (a, b, c):
            terminal.board(lambda frame: frame.world() == four.world())
        with Terminal("starcatchers") as full:
            full.expect("Join rejected; all four seats are taken.")

        if four.position("A") != (0, 0):
            a.send("a")
            a.board(lambda frame: frame.position("A") == (0, 0))
        score_before = dict(four.scores)["A"]
        hold, cut = control / "hold", control / "cut"
        try:
            # A's move commits, but the relay drops the response. B can still see it.
            hold.touch()
            a.send("s")
            picked_up = b.board(lambda frame: dict(frame.scores)["A"] == score_before + 1)
            assert picked_up.position("A") == (0, 1)
            cut.touch()
            a.expect("Disconnected; reconnecting…")
            a.expect("Last action outcome unknown; checking the board on reconnect.")
        finally:
            hold.unlink(missing_ok=True)
            cut.unlink(missing_ok=True)
        # A replay of "s" would advance to (0,2); the recovered board must match B's.
        current = a.board()
        assert current.you == "A" and current.world() == picked_up.world()

        for expected_score in range(score_before + 2, 6):
            for key, cell in route(current):
                a.send(key)
                current = a.board(lambda frame: frame.position("A") == cell)
            assert dict(current.scores)["A"] == expected_score
        assert current.winner == "A" and dict(current.scores)["A"] == 5
        for terminal in (b, c, d):
            terminal.board(lambda frame: frame.world() == current.world())

        a.send("d")
        a.expect("Move rejected: edge, occupied cell, or finished round.")
        assert a.board().world() == current.world()

        b.send("n")
        next_round = b.board(lambda frame: frame.round == 2)
        assert next_round.winner is None
        assert next_round.scores == (("A", 0), ("B", 0), ("C", 0), ("D", 0))
        assert [next_round.position(mark) for mark in "A*BCD"] == [
            (0, 0), (1, 0), (2, 0), (0, 7), (11, 7),
        ]
        for terminal in (a, c, d):
            terminal.board(lambda frame: frame.world() == next_round.world())
    reset("starcatchers")
    with Terminal("starcatchers") as fresh:
        frame = fresh.board()
        assert frame.round == 1 and frame.you == "A" and frame.scores == (("A", 0),)
    print("Starcatchers: idle redraw, contested star, four seats, uncertain pickup recovery, win and reset", flush=True)


if __name__ == "__main__":
    stockroom()
    backstage()
    cold_chain()
    starcatchers(Path(sys.argv[1]))
