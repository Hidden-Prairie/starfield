-module(starfield_codec_ffi).
-export([raw_field/2, read_int/1, read_bool/1, read_float/1, read_binary/1,
         read_list/1, read_option/1, read_unit/1, read_variant/1, read_timestamp/1,
         read_duration/1, native/1]).

raw_field(Raw, Name) when is_map(Raw) ->
    case maps:find(Name, Raw) of
        {ok, Value} -> {ok, Value};
        error -> {error, {missing_field, Name}}
    end;
raw_field(_, _) -> wrong_type().

read_int(Value) when is_integer(Value) -> {ok, Value};
read_int(_) -> wrong_type().

read_bool(Value) when is_boolean(Value) -> {ok, Value};
read_bool(_) -> wrong_type().

read_float(Value) when is_float(Value) -> {ok, Value};
read_float(_) -> wrong_type().

read_binary(Value) when is_binary(Value) -> {ok, Value};
read_binary(_) -> wrong_type().

read_list(Value) when is_list(Value) -> {ok, Value};
read_list(_) -> wrong_type().

read_option(nil) -> {ok, none};
read_option({some, _} = Value) -> {ok, Value};
read_option(_) -> wrong_type().

read_unit(Value) when is_map(Value), map_size(Value) =:= 0 -> {ok, nil};
read_unit(_) -> wrong_type().

read_variant({Name, _} = Value) when is_binary(Name) -> {ok, Value};
read_variant(_) -> wrong_type().

read_timestamp(Value) ->
    special(fun 'Elixir.Spacetimedbex.Types':timestamp_to_micros/1, Value).

read_duration(Value) ->
    special(fun 'Elixir.Spacetimedbex.Types':duration_to_micros/1, Value).

special(Convert, Value) ->
    case Convert(Value) of
        {ok, Micros} -> {ok, Micros};
        _ -> wrong_type()
    end.

wrong_type() -> {error, wrong_type}.

native({integer, Value}) -> Value;
native({boolean, Value}) -> Value;
native({float32, Value}) ->
    case abs(Value) =< 3.4028234663852886e38 of
        true -> Value;
        false -> throw(invalid_arguments)
    end;
native({float64, Value}) -> Value;
native({text, Value}) -> Value;
native({bytes, Value}) when is_binary(Value) -> Value;
native({bytes, _}) -> throw(invalid_arguments);
native({array, Values}) -> lists:map(fun native/1, Values);
native({optional, none}) -> nil;
native({optional, {some, Value}}) -> {some, native(Value)};
native({product, Fields}) -> maps:from_list([{Name, native(Value)} || {Name, Value} <- Fields]);
native({sum, Name, Value}) -> {Name, native(Value)}.
