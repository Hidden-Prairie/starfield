-module(starfield_probe_ffi).
-export([run/0]).

run() ->
    process_flag(trap_exit, true),
    Host = list_to_binary(os:getenv("STARFIELD_SERVER", "http://127.0.0.1:3456")),
    Database = list_to_binary(os:getenv("STARFIELD_DB", "starfield-catalog")),
    try
        {ok, Origin} = start(Host, Database, self()),
        try
            wait_identity(),
            Parent = self(),
            {Observer, Monitor} = spawn_monitor(fun() -> observe(Host, Database, Parent) end),
            try
                receive
                    observer_ready -> ok;
                    {'DOWN', Monitor, process, Observer, _Reason} -> error(observer_failed)
                after 10000 -> error(observer_not_ready)
                end,
                ok = 'Elixir.Spacetimedbex.Connection':call_reducer(
                    Origin, <<"assign_quantity">>, <<1:32/little, 14:32/little>>, [{request_id, 19}]
                ),
                receive
                    {spacetimedb, {reducer_result, 19, _, {ok, _, _}}} -> ok;
                    {spacetimedb, {reducer_result, 19, _, Other}} ->
                        erlang:error({reducer_did_not_commit, element(1, Other)})
                after 10000 -> error(missing_reducer_outcome)
                end,
                receive observer_updated -> {ok, nil}
                after 10000 -> error(missing_observer_update)
                end
            after
                exit(Observer, shutdown)
            end
        after
            exit(Origin, shutdown)
        end
    catch
        Class:Reason:Stack ->
            io:format(standard_error, "Transport probe failed (~p) at ~p~n", [
                Class, [{M, F, A} || {M, F, A, _} <- Stack, is_integer(A)]
            ]),
            case is_atom(Reason) of
                true -> {error, atom_to_binary(Reason)};
                false -> {error, <<"transport_probe_failed">>}
            end
    end.

start(Host, Database, Handler) ->
    'Elixir.Spacetimedbex.Connection':start_link([
        {host, Host}, {database, Database}, {handler, Handler}, {max_reconnect_attempts, 1}
    ]).

wait_identity() ->
    receive
        {spacetimedb, {identity, Identity, _, Token}}
          when is_binary(Identity), is_binary(Token), byte_size(Token) > 0 -> ok
    after 10000 -> error(missing_identity)
    end.

observe(Host, Database, Parent) ->
    {ok, Schema} = 'Elixir.Spacetimedbex.Schema':fetch(Host, Database),
    {ok, Connection} = start(Host, Database, self()),
    try
        wait_identity(),
        ok = 'Elixir.Spacetimedbex.Connection':subscribe(
            Connection, [<<"SELECT * FROM item">>], [{query_set_id, 7}, {request_id, 12}]
        ),
        receive
            {spacetimedb, {subscribe_applied, 7, Rows}} ->
                [{<<"item">>, Snapshot}] =
                    'Elixir.Spacetimedbex.ClientCache.RowDecoder':decode_table_rows(Schema, Rows),
                2 = length(Snapshot),
                true = lists:member(#{<<"id">> => 1, <<"label">> => <<"Paper">>, <<"quantity">> => 10}, Snapshot)
        after 10000 -> error(missing_initial_snapshot)
        end,
        Parent ! observer_ready,
        receive
            {spacetimedb, {transaction_update, QuerySets}} ->
                [#{inserts := [#{<<"id">> := 1, <<"quantity">> := 14}],
                   deletes := [#{<<"id">> := 1, <<"quantity">> := 10}]}] =
                    'Elixir.Spacetimedbex.ClientCache.RowDecoder':decode_query_sets(Schema, QuerySets),
                Parent ! observer_updated
        after 10000 -> error(missing_transaction)
        end
    after
        exit(Connection, shutdown)
    end.
