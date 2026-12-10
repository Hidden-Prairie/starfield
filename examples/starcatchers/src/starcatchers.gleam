import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import starfield
import starfield/codec
import starfield_bindings as game
import starfield_demo as demo

type Action {
  Join
  Move(game.Direction)
  NextRound
}

type State {
  Syncing(join_on_ready: Bool)
  Reconnecting(join_on_ready: Bool)
  Playing
  Pending(action: Action, call: starfield.Call)
}

pub fn main() {
  let session = demo.open("starfield-starcatchers")
  let assert Ok(_) =
    starfield.subscribe(session.client, [
      "SELECT * FROM arena",
      "SELECT * FROM player",
    ])
  let terminal = demo.terminal(session)
  io.println("Connecting to Starcatchers…")
  play(session.client, terminal, Syncing(True))
  starfield.close(session.client)
}

fn play(client, terminal, state) {
  let next = case state {
    Reconnecting(join_on_ready) ->
      case process.selector_receive(terminal, 1000) {
        Ok(message) -> update(client, state, message)
        Error(Nil) -> {
          case starfield.reconnect(client) {
            Ok(Nil) -> Some(Syncing(join_on_ready))
            Error(_) -> Some(state)
          }
        }
      }
    _ -> update(client, state, process.selector_receive_forever(terminal))
  }
  case next {
    Some(next) -> play(client, terminal, next)
    None -> Nil
  }
}

fn update(client, state, message) {
  case message {
    demo.EndOfInput -> None
    demo.Input(line) ->
      case string.lowercase(string.trim(line)) {
        "q" -> None
        key -> {
          case state {
            Playing -> command(client, key)
            Pending(_, _) -> {
              io.println("Waiting for the last action; input ignored.")
              Some(state)
            }
            _ -> {
              io.println("Waiting for the board; input ignored.")
              Some(state)
            }
          }
        }
      }
    demo.Network(starfield.Disconnected(_)) -> {
      io.println("Disconnected; reconnecting…")
      case state {
        Pending(_, _) -> announce_unknown()
        _ -> Nil
      }
      let join_on_ready = case state {
        Syncing(join_on_ready) | Reconnecting(join_on_ready) -> join_on_ready
        _ -> False
      }
      Some(Reconnecting(join_on_ready))
    }
    demo.Network(starfield.Ready) ->
      case state {
        Syncing(join_on_ready) ->
          case board(client) {
            Ok(#(arena, ships, Some(seat))) -> {
              render(arena, ships, seat)
              Some(Playing)
            }
            Ok(#(_, _, None)) if join_on_ready -> submit(client, Join)
            Ok(#(_, _, None)) -> {
              io.println("No seat in this snapshot. Restart to request one.")
              None
            }
            Error(_) -> Some(state)
          }
        _ -> Some(state)
      }
    demo.Network(starfield.SubscriptionRejected(_)) -> {
      io.println(
        "Board subscription rejected; check that the example is published.",
      )
      None
    }
    demo.Network(starfield.Changed(_)) if state == Playing -> {
      redraw(client)
      Some(state)
    }
    demo.Network(starfield.ReducerFinished(handle, outcome)) ->
      case state {
        Pending(action, call) if handle == call ->
          finished(client, action, outcome)
        _ -> Some(state)
      }
    demo.Network(_) -> Some(state)
  }
}

fn command(client, key) {
  case key {
    "w" -> submit(client, Move(game.DirectionUp))
    "a" -> submit(client, Move(game.DirectionLeft))
    "s" -> submit(client, Move(game.DirectionDown))
    "d" -> submit(client, Move(game.DirectionRight))
    "n" -> submit(client, NextRound)
    _ -> {
      io.println("Use WASD, n for next round, or q to quit; press Enter.")
      Some(Playing)
    }
  }
}

fn submit(client, action) {
  let result = case action {
    Join -> game.call_join_round(client)
    Move(direction) -> game.call_move(client, direction)
    NextRound -> game.call_next_round(client)
  }
  case result {
    Ok(call) -> Some(Pending(action, call))
    Error(starfield.SubmissionUnknown) -> resync(client)
    Error(starfield.NotReady) | Error(starfield.ConnectionUnavailable) ->
      Some(Syncing(action == Join))
    Error(error) -> {
      io.println("Could not submit: " <> string.inspect(error))
      Some(Playing)
    }
  }
}

fn finished(client, action, outcome) {
  case outcome, action {
    starfield.OutcomeUnknown, _ -> resync(client)
    starfield.Rejected, Join -> {
      io.println("Join rejected; all four seats are taken.")
      None
    }
    starfield.Rejected, Move(_) -> {
      io.println("Move rejected: edge, occupied cell, or finished round.")
      redraw(client)
      Some(Playing)
    }
    starfield.Rejected, NextRound -> {
      io.println("Next round rejected: wait for a winner.")
      redraw(client)
      Some(Playing)
    }
    starfield.Committed, _ -> {
      // Starfield applies committed changes before reporting the outcome.
      redraw(client)
      Some(Playing)
    }
  }
}

fn resync(client) {
  announce_unknown()
  // Request a fresh snapshot even if only the result timed out. Never replay.
  let _ = starfield.disconnect(client)
  Some(Syncing(False))
}

fn announce_unknown() {
  io.println("Last action outcome unknown; checking the board on reconnect.")
}

fn redraw(client) {
  case board(client) {
    Ok(#(arena, ships, Some(seat))) -> render(arena, ships, seat)
    _ -> Nil
  }
}

fn board(client) {
  use view <- result.try(starfield.view(client))
  use credentials <- result.try(starfield.credentials(client))
  let assert Ok([arena]) = game.arena_rows(view)
  let assert Ok(ships) = game.player_rows(view)
  let identity = codec.Identity(starfield.identity(credentials))
  let seat = case list.find(ships, fn(ship) { ship.identity == identity }) {
    Ok(ship) -> Some(ship.seat)
    Error(Nil) -> None
  }
  Ok(#(arena, ships, seat))
}

fn render(arena: game.ArenaRow, ships: List(game.PlayerRow), seat: Int) {
  let heading =
    "Round "
    <> int.to_string(arena.round)
    <> " | you "
    <> marker(seat)
    <> case arena.winner {
      Some(winner) -> " | winner " <> marker(winner)
      None -> ""
    }
  let grid =
    indices(8)
    |> list.map(fn(y) {
      indices(12)
      |> list.map(fn(x) { cell(arena, ships, x, y) })
      |> string.join("")
      |> fn(row) { "|" <> row <> "|" }
    })
    |> string.join("\n")
  let scores =
    ships
    |> list.sort(fn(a, b) { int.compare(a.seat, b.seat) })
    |> list.map(fn(ship) {
      marker(ship.seat) <> ":" <> int.to_string(ship.score)
    })
    |> string.join(" ")
  // One printed frame is enough. Keeping terminal input in line mode also makes
  // piping commands and inspecting the transcript possible.
  io.println(
    heading
    <> "\n"
    <> grid
    <> "\nScores: "
    <> scores
    <> "\nWASD + Enter | n next round after a win | q quit",
  )
}

fn cell(arena: game.ArenaRow, ships, x, y) {
  case
    list.find(ships, fn(ship: game.PlayerRow) { ship.x == x && ship.y == y })
  {
    Ok(ship) -> marker(ship.seat)
    Error(Nil) ->
      case arena.winner {
        None if x == arena.star_x && y == arena.star_y -> "*"
        _ -> "."
      }
  }
}

fn marker(seat) {
  case seat {
    0 -> "A"
    1 -> "B"
    2 -> "C"
    3 -> "D"
    _ -> panic as "Unexpected player seat"
  }
}

fn indices(count) {
  int.range(0, count, [], fn(acc, i) { [i, ..acc] })
  |> list.reverse
}
