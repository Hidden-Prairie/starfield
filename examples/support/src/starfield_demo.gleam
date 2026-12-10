//// Small terminal helpers shared by the runnable examples.

import gleam/erlang/process.{type Selector, type Subject}
import gleam/option.{type Option, None, Some}
import starfield

pub type Session {
  Session(client: starfield.Client, events: Subject(starfield.Event))
}

pub type Message {
  Network(starfield.Event)
  Input(String)
  EndOfInput
}

pub fn open(database: String) -> Session {
  let events = process.new_subject()
  let server = case environment("STARFIELD_SERVER") {
    Some(url) -> url
    None -> "http://127.0.0.1:3456"
  }
  let assert Ok(client) = starfield.connect(server, database, None, events)
  Session(client, events)
}

pub fn ready(session: Session) -> Nil {
  wait_for(session.events, fn(event) { event == starfield.Ready }, 48)
  Nil
}

pub fn outcome(session: Session, call: starfield.Call) -> starfield.Outcome {
  let assert starfield.ReducerFinished(_, outcome) =
    wait_for(
      session.events,
      fn(event) {
        case event {
          starfield.ReducerFinished(handle, _) -> handle == call
          _ -> False
        }
      },
      48,
    )
  outcome
}

fn wait_for(events, matches, remaining) {
  case remaining {
    0 -> panic as "Expected Starfield event did not arrive"
    _ ->
      case process.receive(events, 250) {
        Ok(starfield.Disconnected(_)) -> panic as "Connection lost"
        Ok(event) ->
          case matches(event) {
            True -> event
            False -> wait_for(events, matches, remaining - 1)
          }
        Error(Nil) -> wait_for(events, matches, remaining - 1)
      }
  }
}

/// Only stdin is read by the child. The session process still owns its events.
pub fn terminal(session: Session) -> Selector(Message) {
  let input = process.new_subject()
  let _reader = process.spawn(fn() { read_input(input) })
  process.new_selector()
  |> process.select_map(session.events, Network)
  |> process.select(input)
}

fn read_input(input: Subject(Message)) {
  case read_line() {
    Ok(line) -> {
      process.send(input, Input(line))
      read_input(input)
    }
    Error(Nil) -> process.send(input, EndOfInput)
  }
}

@external(erlang, "starfield_demo_ffi", "read_line")
fn read_line() -> Result(String, Nil)

@external(erlang, "starfield_demo_ffi", "environment")
fn environment(name: String) -> Option(String)

@external(erlang, "starfield_demo_ffi", "arguments")
pub fn arguments() -> List(String)
