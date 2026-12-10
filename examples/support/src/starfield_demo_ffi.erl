-module(starfield_demo_ffi).
-export([read_line/0, environment/1, arguments/0]).

read_line() ->
    case io:get_line("") of
        Line when is_list(Line); is_binary(Line) ->
            {ok, unicode:characters_to_binary(Line)};
        _ -> {error, nil}
    end.

environment(Name) ->
    case os:getenv(binary_to_list(Name)) of
        false -> none;
        Value -> {some, unicode:characters_to_binary(Value)}
    end.

arguments() -> lists:map(fun unicode:characters_to_binary/1, init:get_plain_arguments()).
