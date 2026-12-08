import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None}
import starfield
import starfield_bindings as catalog

pub fn main() {
  let events = process.new_subject()
  let assert Ok(client) =
    starfield.connect(
      "http://127.0.0.1:3456",
      "starfield-catalog",
      None,
      events,
    )
  let assert Ok(subscription) =
    starfield.subscribe(client, ["SELECT * FROM item"])
  wait_for(
    events,
    fn(event) { event == starfield.SnapshotApplied(subscription) },
    20,
  )
  wait_for(events, fn(event) { event == starfield.Ready }, 20)
  let old_quantity = quantity(client)
  let assert Ok(call) =
    catalog.call_assign_quantity(client, 1, old_quantity + 4)
  wait_for(
    events,
    fn(event) { event == starfield.ReducerFinished(call, starfield.Committed) },
    20,
  )
  let new_quantity = quantity(client)
  io.println(
    "Paper quantity "
    <> int.to_string(old_quantity)
    <> " → "
    <> int.to_string(new_quantity),
  )
  starfield.close(client)
}

fn quantity(client: starfield.Client) -> Int {
  let assert Ok(view) = starfield.view(client)
  let assert Ok(rows) = catalog.item_rows(view)
  let assert Ok(paper) = list.find(rows, fn(item) { item.id == 1 })
  paper.quantity
}

fn wait_for(
  events: process.Subject(starfield.Event),
  matches: fn(starfield.Event) -> Bool,
  remaining: Int,
) {
  case remaining {
    0 -> panic as "expected event did not arrive"
    _ -> {
      let assert Ok(event) = process.receive(events, 500)
      case matches(event) {
        True -> Nil
        False -> wait_for(events, matches, remaining - 1)
      }
    }
  }
}
