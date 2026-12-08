import gleam/io
import starfield_transport_probe

pub fn main() {
  let assert Ok(Nil) = starfield_transport_probe.run()
  io.println("Transport probe passed: snapshot, commit and second-client update")
}
