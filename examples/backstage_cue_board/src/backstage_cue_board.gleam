import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import starfield.{type Subscription}
import starfield_bindings as board
import starfield_demo as demo

type Selections {
  Selections(feed: Option(Subscription), pin: Option(Subscription))
}

pub fn main() {
  case demo.arguments() {
    ["crew"] -> crew()
    ["stage_manager", "advance", cue, "go"] -> advance(cue, board.PhaseGo)
    ["stage_manager", "advance", cue, "complete"] ->
      advance(cue, board.PhaseComplete)
    _ ->
      io.println(
        "Usage: gleam run -- crew | stage_manager advance CUE {go|complete}",
      )
  }
}

fn advance(cue, phase) {
  let assert Ok(id) = int.parse(cue)
  let session = demo.open("starfield-backstage-cue-board")
  demo.ready(session)
  case board.call_advance_cue(session.client, id, phase) {
    Ok(call) -> io.println(string.inspect(demo.outcome(session, call)))
    Error(error) -> io.println(string.inspect(error))
  }
  starfield.close(session.client)
}

fn crew() {
  let session = demo.open("starfield-backstage-cue-board")
  let terminal = demo.terminal(session)
  io.println(
    "Crew commands: follow lighting | follow sound | pin ID | drop | unpin | q",
  )
  attend(session.client, terminal, Selections(None, None))
  starfield.close(session.client)
}

fn attend(client, terminal, selections) {
  let next = case process.selector_receive_forever(terminal) {
    demo.EndOfInput -> None
    demo.Input(line) ->
      case
        string.split(string.trim(line), " ")
        |> list.filter(fn(word) { word != "" })
      {
        ["q"] -> None
        words -> Some(command(client, selections, words))
      }
    demo.Network(starfield.Disconnected(_)) -> {
      io.println("Disconnected; restart the crew terminal.")
      None
    }
    demo.Network(starfield.SubscriptionRejected(handle)) -> {
      io.println("Selection rejected.")
      Some(Selections(
        clear_if(selections.feed, handle),
        clear_if(selections.pin, handle),
      ))
    }
    // SnapshotApplied, Unsubscribed, and a rejected subscription are each
    // followed by Ready once all pending membership changes settle.
    demo.Network(starfield.Ready) | demo.Network(starfield.Changed(_)) -> {
      render(client)
      Some(selections)
    }
    demo.Network(_) -> Some(selections)
  }
  case next {
    Some(current) -> attend(client, terminal, current)
    None -> Nil
  }
}

fn command(client, selections, words) {
  case words {
    ["follow", department] if department == "lighting" || department == "sound" ->
      Selections(
        ..selections,
        feed: add(
          client,
          selections.feed,
          "SELECT * FROM cue WHERE department = '" <> department <> "'",
          "Drop the current feed first.",
        ),
      )
    ["pin", number] ->
      case int.parse(number) {
        Ok(id) if id > 0 && id <= 4_294_967_295 ->
          Selections(
            ..selections,
            pin: add(
              client,
              selections.pin,
              "SELECT * FROM cue WHERE id = " <> int.to_string(id),
              "Unpin the current cue first.",
            ),
          )
        _ -> {
          io.println("Use a positive cue number.")
          selections
        }
      }
    ["drop"] -> Selections(..selections, feed: remove(client, selections.feed))
    ["unpin"] -> Selections(..selections, pin: remove(client, selections.pin))
    _ -> {
      io.println(
        "Use follow lighting, follow sound, pin ID, drop, unpin, or q.",
      )
      selections
    }
  }
}

fn add(client, selection, query, already_selected) {
  case selection {
    Some(_) -> {
      io.println(already_selected)
      selection
    }
    None ->
      case starfield.subscribe(client, [query]) {
        Ok(handle) -> Some(handle)
        Error(error) -> {
          io.println(string.inspect(error))
          None
        }
      }
  }
}

fn remove(client, selection) {
  case selection {
    None -> None
    Some(handle) ->
      case starfield.unsubscribe(client, handle) {
        Ok(Nil) -> None
        Error(error) -> {
          io.println(string.inspect(error))
          selection
        }
      }
  }
}

fn clear_if(selection, handle) {
  case selection {
    Some(selected) if selected == handle -> None
    _ -> selection
  }
}

fn render(client) {
  // A Changed event can arrive while a membership request is pending.
  case starfield.view(client) {
    Error(starfield.NotReady) -> Nil
    Ok(view) -> {
      let assert Ok(rows) = board.cue_rows(view)
      let lines =
        rows
        |> list.sort(fn(a, b) { int.compare(a.id, b.id) })
        |> list.map(fn(cue) {
          let phase = case cue.phase {
            board.PhaseStandby -> "standby"
            board.PhaseGo -> "go"
            board.PhaseComplete -> "complete"
          }
          int.to_string(cue.id)
          <> " "
          <> cue.department
          <> " "
          <> cue.label
          <> " ["
          <> phase
          <> "]"
        })
      let display = case lines {
        [] -> "  (none)"
        _ -> string.join(lines, "\n")
      }
      io.println("Visible cues:\n" <> display <> "\n")
    }
    Error(error) -> io.println(string.inspect(error))
  }
}
