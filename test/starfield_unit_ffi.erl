-module(starfield_unit_ffi).
-export([check_integer_boundaries/0, check_special_types/0]).

-define(ENCODER, 'Elixir.Spacetimedbex.BSATN.ValueEncoder').
-define(DECODER, 'Elixir.Spacetimedbex.ClientCache.RowDecoder').

check_integer_boundaries() ->
    lists:foreach(fun({Unsigned, Signed, Bits}) ->
        check_range(Unsigned, 0, (1 bsl Bits) - 1),
        check_range(Signed, -(1 bsl (Bits - 1)), (1 bsl (Bits - 1)) - 1)
    end, [{u8, i8, 8}, {u16, i16, 16}, {u32, i32, 32}, {u64, i64, 64},
          {u128, i128, 128}, {u256, i256, 256}]),
    nil.

check_range(Type, Min, Max) ->
    {ok, Min} = starfield_codec_ffi:read_int(round_trip(Type, Min)),
    {ok, Max} = starfield_codec_ffi:read_int(round_trip(Type, Max)),
    {error, _} = ?ENCODER:encode_value(Min - 1, Type),
    {error, _} = ?ENCODER:encode_value(Max + 1, Type).

check_special_types() ->
    {ok, 1700000000000123} =
        starfield_codec_ffi:read_timestamp(round_trip(timestamp, 1700000000000123)),
    {ok, -9000000} = starfield_codec_ffi:read_duration(round_trip(time_duration, -9000000)),
    Hex = <<"0123456789abcdef0123456789abcdef">>,
    Id = <<Hex/binary, Hex/binary>>,
    {ok, Id} = starfield_codec_ffi:read_binary(round_trip(identity, Id)),
    {ok, Hex} = starfield_codec_ffi:read_binary(round_trip(connection_id, Hex)),
    Uuid = <<"01234567-89ab-cdef-0123-456789abcdef">>,
    {ok, Uuid} = starfield_codec_ffi:read_binary(round_trip(uuid, Uuid)),
    nil.

round_trip(Type, Value) ->
    {ok, Bytes} = ?ENCODER:encode_value(Value, Type),
    {ok, Decoded, <<>>} = ?DECODER:decode_value(Bytes, Type),
    Decoded.
