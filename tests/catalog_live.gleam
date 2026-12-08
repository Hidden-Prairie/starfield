import catalog_bindings as catalog
import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import starfield

pub fn main() {
  let events = process.new_subject()
  let assert Ok(client) = connect(None, events)
  let assert Ok(base) = starfield.subscribe(client, ["SELECT * FROM item"])
  wait(events, fn(event) { event == starfield.SnapshotApplied(base) }, 24)
  ready(events)
  let assert [#(1, 10), #(2, 20)] = quantities(client)
  let assert Ok(credentials) = starfield.credentials(client)
  let identity = starfield.identity(credentials)
  let token = starfield.token(credentials)
  let assert False = token == ""
  let assert Ok(overlap) =
    starfield.subscribe(client, ["SELECT * FROM item WHERE id = 1"])
  wait(events, fn(event) { event == starfield.SnapshotApplied(overlap) }, 24)
  ready(events)
  let assert [#(1, 10), #(2, 20)] = quantities(client)
  let assert Ok(Nil) = starfield.unsubscribe(client, overlap)
  wait(events, fn(event) { event == starfield.Unsubscribed(overlap) }, 24)
  ready(events)
  let assert [#(1, 10), #(2, 20)] = quantities(client)
  let assert Error(starfield.UnknownSubscription) =
    starfield.unsubscribe(client, overlap)

  let assert Ok(invalid) =
    starfield.subscribe(client, ["SELECT * FROM does_not_exist"])
  wait(
    events,
    fn(event) { event == starfield.SubscriptionRejected(invalid) },
    24,
  )
  ready(events)

  let assert Ok(call) = catalog.call_transfer(client, 1, 2, 3)
  let assert starfield.Changed(transaction) = wait(events, is_change, 24)
  let assert Ok(changes) = catalog.item_changes(transaction)
  let assert 2 = list.length(changes)
  let assert True =
    list.all(changes, fn(change) {
      case change {
        starfield.Updated(before, after) -> before.id == after.id
        _ -> False
      }
    })
  let assert [#(1, 7), #(2, 23)] = quantities(client)
  outcome(events, call, starfield.Committed)

  let assert Error(starfield.InvalidArguments) =
    catalog.call_transfer(client, 1, 2, -1)
  let assert Ok(rejected) = catalog.call_transfer(client, 1, 2, 100)
  outcome(events, rejected, starfield.Rejected)
  let assert [#(1, 7), #(2, 23)] = quantities(client)

  let assert Ok(first) = catalog.call_add_item(client, 3, "Card", 5)
  let assert Ok(second) = catalog.call_add_item(client, 4, "Tape", 8)
  let assert False = first == second
  await_calls(events, [first, second], 24)
  let assert [#(1, 7), #(2, 23), #(3, 5), #(4, 8)] = quantities(client)

  let assert Ok(Nil) = starfield.disconnect(client)
  wait(
    events,
    fn(event) { event == starfield.Disconnected(starfield.Requested) },
    24,
  )
  let assert Error(starfield.NotReady) = starfield.view(client)

  let other_events = process.new_subject()
  let assert Ok(other) = connect(Some(token), other_events)
  ready(other_events)
  let assert Ok(other_credentials) = starfield.credentials(other)
  let assert True = starfield.identity(other_credentials) == identity
  let assert Ok(remove) = catalog.call_remove_item(other, 3)
  outcome(other_events, remove, starfield.Committed)
  let assert Ok(change) = catalog.call_assign_quantity(other, 4, 16)
  outcome(other_events, change, starfield.Committed)
  starfield.close(other)

  let assert Ok(Nil) = starfield.reconnect(client)
  wait(events, fn(event) { event == starfield.SnapshotApplied(base) }, 24)
  ready(events)
  let assert [#(1, 7), #(2, 23), #(4, 16)] = quantities(client)

  let assert Ok(Nil) = starfield.disconnect(client)
  wait(
    events,
    fn(event) { event == starfield.Disconnected(starfield.Requested) },
    24,
  )
  let assert Ok(Nil) = starfield.reconnect(client)
  wait(events, fn(event) { event == starfield.SnapshotApplied(base) }, 24)
  ready(events)
  let assert [#(1, 7), #(2, 23), #(4, 16)] = quantities(client)

  let assert Ok(last) = catalog.call_assign_quantity(client, 4, 17)
  let assert starfield.Changed(last_tx) = wait(events, is_change, 24)
  let assert Ok([starfield.Updated(before, after)]) =
    catalog.item_changes(last_tx)
  let assert 16 = before.quantity
  let assert 17 = after.quantity
  outcome(events, last, starfield.Committed)
  let assert Error(Nil) = process.receive(events, 250)
  let assert [#(1, 7), #(2, 23), #(4, 17)] = quantities(client)
  uncertain_call(client, events)
  starfield.close(client)
  starfield.close(client)
  let assert Error(starfield.Closed) = starfield.view(client)
  io.println("Catalog live checks passed")
}

fn connect(token, events) {
  starfield.connect("http://127.0.0.1:3456", "starfield-catalog", token, events)
}

fn quantities(client) {
  let assert Ok(view) = starfield.view(client)
  let assert Ok(rows) = catalog.item_rows(view)
  rows
  |> list.sort(fn(x, y) { int.compare(x.id, y.id) })
  |> list.map(fn(row) { #(row.id, row.quantity) })
}

fn ready(events) {
  wait(events, fn(event) { event == starfield.Ready }, 24)
}

fn outcome(events, call, expected) {
  let assert starfield.ReducerFinished(_, actual) =
    wait(
      events,
      fn(event) {
        case event {
          starfield.ReducerFinished(handle, _) -> handle == call
          _ -> False
        }
      },
      24,
    )
  let assert True = actual == expected
  Nil
}

fn is_change(event) {
  case event {
    starfield.Changed(_) -> True
    _ -> False
  }
}

fn await_calls(events, calls, remaining) {
  case calls, remaining {
    [], _ -> Nil
    _, 0 -> panic as "missing concurrent reducer result"
    _, _ -> {
      case process.receive(events, 500) {
        Ok(starfield.ReducerFinished(call, outcome)) -> {
          let assert True = list.contains(calls, call)
          let assert starfield.Committed = outcome
          await_calls(
            events,
            list.filter(calls, fn(item) { item != call }),
            remaining - 1,
          )
        }
        _ -> await_calls(events, calls, remaining - 1)
      }
    }
  }
}

fn wait(events, matches, remaining) {
  case remaining {
    0 -> panic as "timed out waiting for Starfield event"
    _ -> {
      case process.receive(events, 500) {
        Ok(event) ->
          case matches(event) {
            True -> event
            False -> wait(events, matches, remaining - 1)
          }
        Error(Nil) -> wait(events, matches, remaining - 1)
      }
    }
  }
}

fn uncertain_call(observer, observer_events) {
  let events = process.new_subject()
  let assert Ok(client) =
    starfield.connect(
      "http://127.0.0.1:3457",
      "starfield-catalog",
      None,
      events,
    )
  let assert Ok(sub) = starfield.subscribe(client, ["SELECT * FROM item"])
  wait(events, fn(event) { event == starfield.SnapshotApplied(sub) }, 24)
  ready(events)
  let assert Ok(Nil) = marker("hold")
  let assert Ok(call) = catalog.call_increase_quantity(client, 4)
  wait(observer_events, is_change, 24)
  let assert [#(1, 7), #(2, 23), #(4, 18)] = quantities(observer)
  let assert Ok(Nil) = marker("cut")
  wait(
    events,
    fn(event) { event == starfield.Disconnected(starfield.TransportLost) },
    24,
  )
  outcome(events, call, starfield.OutcomeUnknown)
  let assert Error(starfield.NotReady) = starfield.view(client)
  let assert Ok(Nil) = clear_marker("hold")
  let assert Ok(Nil) = clear_marker("cut")
  let assert Ok(Nil) = starfield.reconnect(client)
  wait(events, fn(event) { event == starfield.SnapshotApplied(sub) }, 24)
  ready(events)
  let assert [#(1, 7), #(2, 23), #(4, 18)] = quantities(client)
  let assert Error(Nil) = process.receive(events, 250)
  starfield.close(client)
}

@external(erlang, "starfield_test_ffi", "marker")
fn marker(name: String) -> Result(Nil, Nil)

@external(erlang, "starfield_test_ffi", "clear_marker")
fn clear_marker(name: String) -> Result(Nil, Nil)
