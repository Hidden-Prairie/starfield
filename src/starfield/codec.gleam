//// Combinators used by generated bindings. Raw rows stay inside the BEAM adapter.
////
//// Application code usually consumes the row types and reducer functions in
//// `starfield_bindings` directly. This module documents the special field types
//// and the errors returned by generated row and change accessors.

import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// A database identity in canonical hexadecimal form.
pub type Identity {
  Identity(String)
}

/// Microseconds since the Unix epoch, with the range of a signed 64-bit integer.
pub type Timestamp {
  Timestamp(Int)
}

/// Microseconds with the range of a signed 64-bit integer.
pub type Duration {
  Duration(Int)
}

/// The received value does not match what a generated or custom codec expects.
pub type DecodeError {
  /// A value had an unexpected representation.
  WrongType
  /// A product did not contain the named field.
  MissingField(String)
  /// A sum used a variant name the codec does not recognize.
  UnknownVariant(String)
}

/// An opaque received value from the BEAM adapter.
pub type Raw

/// A value prepared for reducer submission. The live schema supplies wire types
/// and bounds, which are validated before the call is sent.
pub type Value {
  Integer(Int)
  Boolean(Bool)
  Float32(Float)
  Float64(Float)
  Text(String)
  Bytes(BitArray)
  Array(List(Value))
  Optional(Option(Value))
  Product(List(#(String, Value)))
  Sum(String, Value)
}

/// Reads a raw value as `a` and encodes `a` for reducer arguments.
pub opaque type Codec(a) {
  Codec(read: fn(Raw) -> Result(a, DecodeError), write: fn(a) -> Value)
}

pub fn custom(
  read: fn(Raw) -> Result(a, DecodeError),
  write: fn(a) -> Value,
) -> Codec(a) {
  Codec(read, write)
}

pub fn decode(codec: Codec(a), raw: Raw) -> Result(a, DecodeError) {
  codec.read(raw)
}

pub fn encode(codec: Codec(a), value: a) -> Value {
  codec.write(value)
}

pub fn field(raw: Raw, name: String, codec: Codec(a)) -> Result(a, DecodeError) {
  use value <- result.try(raw_field(raw, name))
  decode(codec, value)
}

pub fn integer() -> Codec(Int) {
  Codec(read_int, Integer)
}

pub fn boolean() -> Codec(Bool) {
  Codec(read_bool, Boolean)
}

/// Encodes a finite float using 32-bit wire precision.
pub fn float32() -> Codec(Float) {
  Codec(read_float, Float32)
}

pub fn float64() -> Codec(Float) {
  Codec(read_float, Float64)
}

pub fn text() -> Codec(String) {
  Codec(read_binary, Text)
}

/// Decodes bytes and encodes byte-aligned bit arrays for submission.
pub fn bytes() -> Codec(BitArray) {
  Codec(read_bytes, Bytes)
}

pub fn identity() -> Codec(Identity) {
  Codec(fn(raw) { result.map(read_binary(raw), Identity) }, fn(value) {
    let Identity(hex) = value
    Text(hex)
  })
}

pub fn timestamp() -> Codec(Timestamp) {
  Codec(fn(raw) { result.map(read_timestamp(raw), Timestamp) }, fn(value) {
    let Timestamp(microseconds) = value
    Integer(microseconds)
  })
}

pub fn duration() -> Codec(Duration) {
  Codec(fn(raw) { result.map(read_duration(raw), Duration) }, fn(value) {
    let Duration(microseconds) = value
    Integer(microseconds)
  })
}

pub fn unit() -> Codec(Nil) {
  Codec(read_unit, fn(_) { Product([]) })
}

pub fn array(inner: Codec(a)) -> Codec(List(a)) {
  Codec(
    fn(raw) {
      use values <- result.try(read_list(raw))
      list.try_map(values, fn(value) { decode(inner, value) })
    },
    fn(values) { Array(list.map(values, fn(value) { encode(inner, value) })) },
  )
}

pub fn option(inner: Codec(a)) -> Codec(Option(a)) {
  Codec(
    fn(raw) {
      use value <- result.try(read_option(raw))
      case value {
        None -> Ok(None)
        Some(value) -> result.map(decode(inner, value), Some)
      }
    },
    fn(value) {
      Optional(option.map(value, fn(value) { encode(inner, value) }))
    },
  )
}

@external(erlang, "starfield_codec_ffi", "read_variant")
pub fn variant(raw: Raw) -> Result(#(String, Raw), DecodeError)

@external(erlang, "starfield_codec_ffi", "raw_field")
fn raw_field(raw: Raw, name: String) -> Result(Raw, DecodeError)

@external(erlang, "starfield_codec_ffi", "read_int")
fn read_int(raw: Raw) -> Result(Int, DecodeError)

@external(erlang, "starfield_codec_ffi", "read_bool")
fn read_bool(raw: Raw) -> Result(Bool, DecodeError)

@external(erlang, "starfield_codec_ffi", "read_float")
fn read_float(raw: Raw) -> Result(Float, DecodeError)

@external(erlang, "starfield_codec_ffi", "read_binary")
fn read_binary(raw: Raw) -> Result(String, DecodeError)

@external(erlang, "starfield_codec_ffi", "read_binary")
fn read_bytes(raw: Raw) -> Result(BitArray, DecodeError)

@external(erlang, "starfield_codec_ffi", "read_list")
fn read_list(raw: Raw) -> Result(List(Raw), DecodeError)

@external(erlang, "starfield_codec_ffi", "read_option")
fn read_option(raw: Raw) -> Result(Option(Raw), DecodeError)

@external(erlang, "starfield_codec_ffi", "read_unit")
fn read_unit(raw: Raw) -> Result(Nil, DecodeError)

@external(erlang, "starfield_codec_ffi", "read_timestamp")
fn read_timestamp(raw: Raw) -> Result(Int, DecodeError)

@external(erlang, "starfield_codec_ffi", "read_duration")
fn read_duration(raw: Raw) -> Result(Int, DecodeError)
