import gleam/erlang/process
import gleam/io
import gleam/option.{None}
import starfield

pub fn main() {
  let events = process.new_subject()
  let assert Error(starfield.InvalidConfig) =
    starfield.connect("example.test", "catalog", None, events)
  let assert Error(starfield.InvalidConfig) =
    starfield.connect(
      "https://example.test?token=secret",
      "catalog",
      None,
      events,
    )
  let assert Error(starfield.InvalidConfig) =
    starfield.connect("https://example.test", "catalog/test", None, events)
  let assert Nil = check_integer_boundaries()
  let assert Nil = check_special_types()
  io.println("Configuration and codec checks passed")
}

@external(erlang, "starfield_unit_ffi", "check_integer_boundaries")
fn check_integer_boundaries() -> Nil

@external(erlang, "starfield_unit_ffi", "check_special_types")
fn check_special_types() -> Nil
