import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import starfield
import starfield/codec
import starfield_bindings as cold_chain
import starfield_demo as demo

const shipment = "demo-shipment"

pub fn main() {
  case demo.arguments() {
    ["probe"] -> probe()
    ["monitor"] -> monitor()
    _ -> io.println("Usage: gleam run -- probe | monitor")
  }
}

fn probe() {
  let session = demo.open("starfield-cold-chain-monitor")
  demo.ready(session)
  let batches = [
    #(1, cold_chain.Batch([4, 5, 6], cold_chain.ProbeStateMeasuring, None)),
    #(2, cold_chain.Batch([4, 8, 11], cold_chain.ProbeStateMeasuring, None)),
    #(
      3,
      cold_chain.Batch(
        [],
        cold_chain.ProbeStateFault,
        Some("probe disconnected"),
      ),
    ),
  ]
  list.each(batches, fn(entry) {
    let #(id, batch) = entry
    let assert Ok(call) =
      cold_chain.call_record_batch(session.client, id, shipment, batch)
    io.println(
      "Batch "
      <> int.to_string(id)
      <> ": "
      <> string.inspect(demo.outcome(session, call)),
    )
  })
  starfield.close(session.client)
}

fn monitor() {
  let session = demo.open("starfield-cold-chain-monitor")
  let assert Ok(_) =
    starfield.subscribe(session.client, [
      "SELECT * FROM reading WHERE shipment = '" <> shipment <> "'",
    ])
  demo.ready(session)
  let assert Ok(view) = starfield.view(session.client)
  let assert Ok(rows) = cold_chain.reading_rows(view)
  io.println("Snapshot (demo range 2–8 °C):")
  let seen = display_new(rows, set.new())
  watch(session.events, seen)
  starfield.close(session.client)
}

fn watch(events, seen) {
  case process.receive_forever(events) {
    starfield.Changed(transaction) -> {
      let assert Ok(changes) = cold_chain.reading_changes(transaction)
      let rows =
        list.filter_map(changes, fn(change) {
          case change {
            starfield.Inserted(row) -> Ok(row)
            _ -> Error(Nil)
          }
        })
      watch(events, display_new(rows, seen))
    }
    starfield.Disconnected(_) ->
      io.println("Disconnected; restart the monitor.")
    _ -> watch(events, seen)
  }
}

fn display_new(rows: List(cold_chain.ReadingRow), seen: set.Set(Int)) {
  // The view taken at Ready may already include a queued Changed event.
  rows
  |> list.sort(fn(a, b) { int.compare(a.id, b.id) })
  |> list.fold(seen, fn(seen, row) {
    case set.contains(seen, row.id) {
      True -> seen
      False -> {
        display_row(row)
        set.insert(seen, row.id)
      }
    }
  })
}

fn display_row(row: cold_chain.ReadingRow) {
  let codec.Timestamp(micros) = row.captured_at
  let range = case row.batch.temperatures {
    [] -> "no readings"
    [first, ..rest] -> {
      let #(low, high) =
        list.fold(rest, #(first, first), fn(extremes, value) {
          #(int.min(extremes.0, value), int.max(extremes.1, value))
        })
      int.to_string(low) <> "–" <> int.to_string(high) <> " °C"
    }
  }
  let status = case row.status {
    cold_chain.BatchStatusNormal -> "normal"
    cold_chain.BatchStatusExcursion -> "excursion"
    cold_chain.BatchStatusFault -> "fault"
  }
  let note = case row.batch.note {
    None -> ""
    Some(note) -> " (" <> note <> ")"
  }
  io.println(
    row.shipment
    <> " #"
    <> int.to_string(row.id)
    <> " | "
    <> int.to_string(micros)
    <> " µs since Unix epoch"
    <> " | "
    <> range
    <> " | "
    <> status
    <> note,
  )
}
