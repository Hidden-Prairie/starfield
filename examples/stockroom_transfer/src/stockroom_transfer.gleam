import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/list
import gleam/string
import starfield
import starfield_bindings as catalog
import starfield_demo as demo

const receiving = 101

const sales_floor = 102

pub fn main() {
  case demo.arguments() {
    ["setup"] -> setup()
    ["monitor"] -> monitor()
    ["operator", units] ->
      case int.parse(units) {
        Ok(quantity) if quantity > 0 -> transfer(quantity)
        _ -> io.println("Use a positive whole number of units.")
      }
    _ -> io.println("Usage: gleam run -- setup | monitor | operator UNITS")
  }
}

fn setup() {
  let session = demo.open("starfield-stockroom-transfer")
  subscribe(session)
  let assert Ok(view) = starfield.view(session.client)
  let assert Ok(rows) = catalog.item_rows(view)
  put_bin(session, rows, receiving, "Receiving", 10)
  put_bin(session, rows, sales_floor, "Sales floor", 2)
  print_balances(session.client)
  starfield.close(session.client)
}

fn put_bin(
  session: demo.Session,
  rows: List(catalog.ItemRow),
  id,
  label,
  quantity,
) {
  let assert Ok(call) = case list.any(rows, fn(row) { row.id == id }) {
    True -> catalog.call_assign_quantity(session.client, id, quantity)
    False -> catalog.call_add_item(session.client, id, label, quantity)
  }
  let assert starfield.Committed = demo.outcome(session, call)
}

fn subscribe(session: demo.Session) {
  let assert Ok(_) =
    starfield.subscribe(session.client, [
      "SELECT * FROM item WHERE id = 101",
      "SELECT * FROM item WHERE id = 102",
    ])
  demo.ready(session)
}

fn transfer(quantity) {
  let session = demo.open("starfield-stockroom-transfer")
  subscribe(session)
  case catalog.call_transfer(session.client, receiving, sales_floor, quantity) {
    Ok(call) -> {
      let outcome = demo.outcome(session, call)
      io.println(string.inspect(outcome))
      case outcome {
        starfield.OutcomeUnknown -> Nil
        _ -> print_balances(session.client)
      }
    }
    Error(error) -> io.println(string.inspect(error))
  }
  starfield.close(session.client)
}

fn print_balances(client) {
  let assert Ok(view) = starfield.view(client)
  let assert Ok(rows) = catalog.item_rows(view)
  let assert Ok(source) = list.find(rows, fn(row) { row.id == receiving })
  let assert Ok(target) = list.find(rows, fn(row) { row.id == sales_floor })
  io.println(
    "Receiving "
    <> int.to_string(source.quantity)
    <> " | Sales floor "
    <> int.to_string(target.quantity)
    <> " | total "
    <> int.to_string(source.quantity + target.quantity),
  )
}

fn monitor() {
  let session = demo.open("starfield-stockroom-transfer")
  subscribe(session)
  print_balances(session.client)
  watch(session.events)
  starfield.close(session.client)
}

fn watch(events) {
  case process.receive_forever(events) {
    starfield.Changed(transaction) -> {
      let assert Ok(changes) = catalog.item_changes(transaction)
      // Both pairs come from this transaction, even if the view has advanced.
      case update_for(changes, receiving), update_for(changes, sales_floor) {
        Ok(#(from_before, from_after)), Ok(#(to_before, to_after)) ->
          io.println(
            "Receiving "
            <> arrow(from_before, from_after)
            <> " | Sales floor "
            <> arrow(to_before, to_after),
          )
        _, _ -> Nil
      }
      watch(events)
    }
    starfield.Disconnected(_) ->
      io.println("Disconnected; restart the monitor.")
    _ -> watch(events)
  }
}

fn update_for(changes: List(starfield.Change(catalog.ItemRow)), id) {
  list.find_map(changes, fn(change) {
    case change {
      starfield.Updated(before, after) if before.id == id ->
        Ok(#(before.quantity, after.quantity))
      _ -> Error(Nil)
    }
  })
}

fn arrow(before, after) {
  int.to_string(before) <> " → " <> int.to_string(after)
}
