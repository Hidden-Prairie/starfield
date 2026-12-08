import gleam/erlang/process
import gleam/io
import gleam/option.{None, Some}
import starfield
import starfield/codec
import telemetry_bindings as telemetry

pub fn main() {
  let events = process.new_subject()
  let assert Ok(client) =
    starfield.connect(
      "http://127.0.0.1:3456",
      "starfield-telemetry",
      None,
      events,
    )
  let assert Ok(sub) = starfield.subscribe(client, ["SELECT * FROM sample"])
  await(events, fn(event) { event == starfield.SnapshotApplied(sub) }, 24)
  await(events, fn(event) { event == starfield.Ready }, 24)
  let assert Ok(empty) = starfield.view(client)
  let assert Ok([]) = telemetry.sample_rows(empty)

  let max_u256 =
    0xffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff
  let min_i256 = -0
  x8000000000000000000000000000000000000000000000000000000000000000
  let payload = <<0, 128, 255>>
  let details =
    telemetry.Details(
      True,
      [-32_768, 0, 32_767],
      Some("field"),
      telemetry.StateDetail("ok"),
    )
  let assert Error(starfield.InvalidArguments) =
    telemetry.call_record_sample(
      client,
      1,
      max_u256 + 1,
      min_i256,
      payload,
      details,
      1.5,
      9.25,
    )
  let assert Error(starfield.InvalidArguments) =
    telemetry.call_record_sample(
      client,
      1,
      max_u256,
      min_i256 - 1,
      payload,
      details,
      1.5,
      9.25,
    )
  let assert Ok(call) =
    telemetry.call_record_sample(
      client,
      1,
      max_u256,
      min_i256,
      payload,
      details,
      1.5,
      9.25,
    )
  await(
    events,
    fn(event) { event == starfield.ReducerFinished(call, starfield.Committed) },
    24,
  )

  let assert Ok(current) = starfield.view(client)
  let assert Ok([row]) = telemetry.sample_rows(current)
  let assert True = row.unsigned == max_u256
  let assert True = row.signed == min_i256
  let assert True = row.payload == payload
  let assert True = row.details == details
  let assert 1.5 = row.reading
  let assert 9.25 = row.precision
  let assert Ok(credentials) = starfield.credentials(client)
  let codec.Identity(owner) = row.owner
  let assert True = owner == starfield.identity(credentials)
  let codec.Timestamp(captured_at) = row.captured_at
  let assert True = captured_at > 0

  let detail_without_tag =
    telemetry.Details(False, [], None, telemetry.StateIdle)
  let assert Ok(second) =
    telemetry.call_record_sample(
      client,
      2,
      0,
      0,
      <<>>,
      detail_without_tag,
      0.0,
      0.0,
    )
  await(
    events,
    fn(event) {
      event == starfield.ReducerFinished(second, starfield.Committed)
    },
    24,
  )
  starfield.close(client)
  io.println(
    "Telemetry live checks passed with nested types and exact 256-bit bounds",
  )
}

fn await(events, matches, remaining) {
  case remaining {
    0 -> panic as "expected telemetry event did not arrive"
    _ -> {
      case process.receive(events, 500) {
        Ok(event) ->
          case matches(event) {
            True -> Nil
            False -> await(events, matches, remaining - 1)
          }
        Error(Nil) -> await(events, matches, remaining - 1)
      }
    }
  }
}
