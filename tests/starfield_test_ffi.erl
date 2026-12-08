-module(starfield_test_ffi).
-export([marker/1, clear_marker/1]).

marker(Name) -> result(file:write_file(marker_path(Name), <<>>)).
clear_marker(Name) -> result(file:delete(marker_path(Name))).

marker_path(Name) -> filename:join(os:getenv("STARFIELD_TEST_CONTROL"), binary_to_list(Name)).
result(ok) -> {ok, nil};
result({error, _}) -> {error, nil}.
