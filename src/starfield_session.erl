-module(starfield_session).
-behaviour(gen_server).
-export([start/4, credentials/1, identity/1, token/1, subscribe/2, unsubscribe/2,
         view/1, disconnect/1, reconnect/1, close/1, submit/3, raw_rows/2, raw_changes/2]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, format_status/1]).

-define(CONNECTION, 'Elixir.Spacetimedbex.Connection').
-define(CACHE, 'Elixir.Spacetimedbex.ClientCache').
-define(SCHEMA, 'Elixir.Spacetimedbex.Schema').
-define(ROWS, 'Elixir.Spacetimedbex.ClientCache.RowDecoder').
-define(ENCODER, 'Elixir.Spacetimedbex.BSATN.ValueEncoder').
-define(DEADLINE, 10000).

-record(session, {
    server, database, token, credentials, emit, schema, cache, relay, transport, generation,
    status = offline, sequence = 0, subscriptions = #{}, pending = #{}, ready = false
}).

start(Server, Database, Token, Emit) ->
    case settings(Server, Database, Token) of
        {ok, Url, Secret} ->
            case gen_server:start(?MODULE, {Url, Database, Secret, Emit}, [{timeout, 15000}]) of
                {ok, _} = Client -> Client;
                {error, schema_unavailable} -> {error, schema_unavailable};
                {error, {Reason, Stack}} when is_list(Stack) ->
                    io:format(standard_error, "Starfield startup ~p ~p~n",
                        [if is_atom(Reason) -> Reason; true -> unknown end,
                         [{M, F, case A of L when is_list(L) -> length(L); _ -> A end}
                          || {M, F, A, _} <- Stack]]),
                    {error, connection_unavailable};
                {error, _} -> {error, connection_unavailable}
            end;
        error -> {error, invalid_config}
    end.

settings(Server, Database, Token) ->
    try
        #{scheme := Scheme, host := Host} = Parsed = uri_string:parse(Server),
        true = byte_size(Host) > 0,
        true = lists:all(fun(K) -> not maps:is_key(K, Parsed) end, [query, fragment, userinfo]),
        true = re:run(Database, <<"^[A-Za-z0-9_-]+$">>, [{capture, none}]) =:= match,
        HTTPScheme = case Scheme of
            <<"http">> -> <<"http">>;
            <<"ws">> -> <<"http">>;
            <<"https">> -> <<"https">>;
            <<"wss">> -> <<"https">>
        end,
        Path = maps:get(path, Parsed, <<>>),
        true = Path =:= <<>> orelse Path =:= <<"/">>,
        Secret = case Token of
            none -> nil;
            {some, Value} when is_binary(Value), byte_size(Value) > 0 ->
                nomatch = binary:match(Value, [<<"\r">>, <<"\n">>]),
                Value
        end,
        {ok, uri_string:recompose(maps:remove(path, Parsed#{scheme := HTTPScheme})), Secret}
    catch _:_ -> error
    end.

credentials(Client) -> ask(Client, credentials).
identity({credentials, Identity, _}) -> Identity.
token({credentials, _, Reveal}) -> Reveal().
subscribe(Client, Queries) -> ask(Client, {subscribe, Queries}).
unsubscribe(Client, Handle) -> ask(Client, {unsubscribe, Handle}).
view(Client) -> ask(Client, view).
disconnect(Client) -> ask(Client, disconnect).
reconnect(Client) -> ask(Client, reconnect).
close(Client) -> ask(Client, close), nil.
submit(Client, Name, Arguments) -> ask(Client, {submit, Name, Arguments}).
raw_rows(View, Table) -> maps:get(Table, View, []).
raw_changes(Transaction, Table) -> maps:get(Table, Transaction, []).

ask(Client, Request) ->
    try gen_server:call(Client, Request, 5000)
    catch
        exit:{timeout, _} -> {error, submission_unknown};
        exit:_ -> {error, closed}
    end.

init({Server, Database, Token, Emit}) ->
    case load_schema(Server, Database, Token) of
        {ok, Schema} ->
            {ok, Cache} = ?CACHE:start_link([{schema, Schema}]),
            State = #session{server = Server, database = Database, token = Token, emit = Emit,
                             schema = Schema, cache = Cache},
            {ok, open(State)};
        error -> {stop, schema_unavailable}
    end.

load_schema(Server, Database, Token) ->
    Url = <<Server/binary, "/v1/database/", Database/binary, "/schema?version=9">>,
    Headers = case Token of
        nil -> [];
        _ -> [{<<"authorization">>, <<"Bearer ", Token/binary>>}]
    end,
    try
        {ok, #{status := 200, body := #{<<"typespace">> := _,
                                       <<"tables">> := _, <<"reducers">> := _} = Body}} =
            'Elixir.Req':get(Url, [{headers, Headers}, {redirect, false},
                                  {retry, false}, {receive_timeout, 5000},
                                  {connect_options, [{timeout, 5000}]}]),
        {ok, normalize_schema(?SCHEMA:parse(Body))}
    catch _:_ -> error
    end.

%% SATS arrays of U8 and byte arrays have the same binary representation.
normalize_schema(#{tables := Tables, reducers := Reducers} = Schema) ->
    Normalize = fun(_, Definition) ->
        maps:map(fun
            (columns, Entries) -> normalize_fields(Entries);
            (params, Entries) -> normalize_fields(Entries);
            (_, Value) -> Value
        end, Definition)
    end,
    Schema#{tables := maps:map(Normalize, Tables), reducers := maps:map(Normalize, Reducers)}.

normalize_fields(Fields) ->
    [Field#{type := normalize_type(Type)} || #{type := Type} = Field <- Fields].

normalize_type({array, u8}) -> bytes;
normalize_type({array, Item}) -> {array, normalize_type(Item)};
normalize_type({option, Item}) -> {option, normalize_type(Item)};
normalize_type({product, Fields}) -> {product, normalize_fields(Fields)};
normalize_type({sum, Fields}) -> {sum, normalize_fields(Fields)};
normalize_type(Type) -> Type.

open(#session{server = Server, database = Database, token = Token} = State) ->
    Parent = self(),
    Generation = make_ref(),
    {Pid, Monitor} = spawn_monitor(fun() -> relay(Parent, Generation, Server, Database, Token) end),
    timer(Generation, connect),
    State#session{generation = Generation, relay = {Pid, Monitor}, status = connecting}.

relay(Parent, Generation, Server, Database, Token) ->
    Monitor = monitor(process, Parent),
    case ?CONNECTION:start_link([{host, Server}, {database, Database}, {token, Token},
                                 {handler, self()}, {max_reconnect_attempts, 0}]) of
        {ok, Connection} ->
            Parent ! {transport, Generation, {started, Connection}},
            forward(Parent, Monitor, Generation, Connection);
        _ -> ok
    end.

forward(Parent, Monitor, Generation, Connection) ->
    receive
        {spacetimedb, Payload} ->
            Parent ! {transport, Generation, Payload},
            forward(Parent, Monitor, Generation, Connection);
        {'DOWN', Monitor, process, Parent, _} ->
            exit(Connection, shutdown)
    end.

handle_call(credentials, _From, #session{credentials = undefined} = State) ->
    {reply, {error, not_ready}, State};
handle_call(credentials, _From, #session{credentials = Credentials} = State) ->
    {reply, {ok, Credentials}, State};
handle_call(view, _From, #session{ready = true, schema = #{tables := Tables}, cache = Cache} = State) ->
    View = maps:map(fun(Name, _) -> ?CACHE:get_all(Cache, Name) end, Tables),
    {reply, {ok, View}, State};
handle_call(view, _From, State) ->
    {reply, {error, not_ready}, State};
handle_call({subscribe, Queries}, _From, State) ->
    reply(subscribe_request(Queries, State));
handle_call({unsubscribe, Handle}, _From, State) ->
    reply(unsubscribe_request(Handle, State));
handle_call({submit, Name, Args}, _From, State) ->
    reply(submit_request(Name, Args, State));
handle_call(disconnect, _From, State) ->
    {reply, {ok, nil}, offline(requested, State)};
handle_call(reconnect, _From, #session{status = offline} = State) ->
    {reply, {ok, nil}, open(State)};
handle_call(reconnect, _From, State) ->
    {reply, {ok, nil}, State};
handle_call(close, _From, State) ->
    {stop, normal, nil, offline(requested, State)}.

handle_cast(_, State) -> {noreply, State}.

reply({Response, State}) -> {reply, Response, State}.

subscribe_request([], State) -> {{error, invalid_query}, State};
subscribe_request(Queries, State) ->
    case lists:all(fun(Query) -> string:trim(Query) =/= <<>> end, Queries) of
        false -> {{error, invalid_query}, State};
        true ->
            with_id(State, fun(Id, Current) ->
                Subscription = {subscription, self(), Id},
                Subscriptions = maps:put(Id, {waiting, Queries}, Current#session.subscriptions),
                Next = Current#session{subscriptions = Subscriptions},
                case Current#session.status of
                    online ->
                        case send_subscription(Id, Queries, Next) of
                            ok -> {{ok, Subscription}, Next#session{ready = false}};
                            error -> {{error, connection_unavailable}, offline(transport_lost, Current)}
                        end;
                    _ -> {{ok, Subscription}, Next}
                end
            end)
    end.

unsubscribe_request({subscription, Owner, Id}, State) when Owner =:= self() ->
    case maps:find(Id, State#session.subscriptions) of
        error -> {{error, unknown_subscription}, State};
        {ok, {removing, _}} -> {{error, unknown_subscription}, State};
        {ok, {_, Queries}} when State#session.status =:= online ->
            with_id(State, fun(Request, Current) ->
                case send_frame(fun() ->
                    ?CONNECTION:unsubscribe(Current#session.transport, Id,
                        [{request_id, Request}, {send_dropped_rows, true}])
                end) of
                    ok ->
                        timer(Current#session.generation, {subscription, Id, removing}),
                        { {ok, nil}, update_subscription(Id, {removing, Queries}, Current#session{ready = false}) };
                    error ->
                        {{error, connection_unavailable}, offline(transport_lost, Current)}
                end
            end);
        {ok, _} ->
            emit(State, {unsubscribed, {subscription, self(), Id}}),
            {{ok, nil}, remove_subscription(Id, State)}
    end;
unsubscribe_request(_, State) -> {{error, unknown_subscription}, State}.

submit_request(_, _, #session{ready = false} = State) -> {{error, not_ready}, State};
submit_request(Name, Args, #session{schema = #{reducers := Reducers}} = State) ->
    case maps:find(Name, Reducers) of
        error -> {{error, unknown_reducer}, State};
        {ok, #{params := Params}} ->
            case encode(Args, Params) of
                {ok, Bytes} ->
                    with_id(State, fun(Id, Current) ->
                        case send_frame(fun() ->
                            ?CONNECTION:call_reducer(Current#session.transport, Name, Bytes, [{request_id, Id}])
                        end) of
                            ok ->
                                Call = {call, self(), Id},
                                Timer = timer(Current#session.generation, {call, Id}),
                                Pending = maps:put(Id, Timer, Current#session.pending),
                                {{ok, Call}, Current#session{pending = Pending}};
                            error ->
                                {{error, connection_unavailable}, offline(transport_lost, Current)}
                        end
                    end);
                error -> {{error, invalid_arguments}, State}
            end
    end.

encode(Args, Params) ->
    try
        Values = maps:from_list([{Name, starfield_codec_ffi:native(Value)} || {Name, Value} <- Args]),
        true = lists:sort(maps:keys(Values)) =:= lists:sort([Name || #{name := Name} <- Params]),
        {ok, Encoded} = ?ENCODER:encode_reducer_args(Values, Params),
        {ok, Encoded}
    catch _:_ -> error
    end.

with_id(#session{sequence = 16#ffffffff} = State, _) -> {{error, id_exhausted}, State};
with_id(#session{sequence = Previous} = State, Action) ->
    Id = Previous + 1,
    Action(Id, State#session{sequence = Id}).

send_frame(Action) ->
    try case Action() of ok -> ok; _ -> error end
    catch _:_ -> error
    end.

send_subscription(Id, Queries, State) ->
    case send_frame(fun() ->
        ?CONNECTION:subscribe(State#session.transport, Queries, [{request_id, Id}, {query_set_id, Id}])
    end) of
        ok -> timer(State#session.generation, {subscription, Id, waiting}), ok;
        error -> error
    end.

timer(Generation, Operation) ->
    erlang:send_after(?DEADLINE, self(), {deadline, Generation, Operation}).

handle_info({transport, Gen, Payload}, #session{generation = Gen} = State) ->
    try {noreply, transport(Payload, State)}
    catch _:_ -> {noreply, offline(protocol_error, State)}
    end;
handle_info({'DOWN', Monitor, process, Pid, _}, #session{relay = {Pid, Monitor}} = State) ->
    {noreply, offline(transport_lost, State)};
handle_info({deadline, Gen, connect}, #session{generation = Gen, status = connecting} = State) ->
    {noreply, offline(timed_out, State)};
handle_info({deadline, Gen, {subscription, Id, Phase}}, #session{generation = Gen} = State) ->
    case maps:get(Id, State#session.subscriptions, undefined) of
        {Phase, _} -> {noreply, offline(timed_out, State)};
        _ -> {noreply, State}
    end;
handle_info({deadline, Gen, {call, Id}}, #session{generation = Gen} = State) ->
    {noreply, complete(Id, outcome_unknown, State)};
handle_info(_, State) -> {noreply, State}.

transport({started, Pid}, State) ->
    State#session{transport = Pid};
transport({identity, Identity, _ConnectionId, Token}, #session{status = connecting} = State) ->
    Online = State#session{status = online, token = Token,
                           credentials = {credentials, Identity, fun() -> Token end}},
    emit(Online, connected),
    case lists:all(fun({Id, {waiting, Queries}}) -> send_subscription(Id, Queries, Online) =:= ok end,
                   lists:sort(maps:to_list(Online#session.subscriptions))) of
        true -> mark_ready(Online);
        false -> offline(transport_lost, Online)
    end;
transport({subscribe_applied, Id, Rows}, State) ->
    case maps:get(Id, State#session.subscriptions, undefined) of
        {Phase, Queries} when Phase =:= waiting; Phase =:= removing ->
            apply_snapshot(inserts, Rows, State),
            emit(State, {snapshot_applied, {subscription, self(), Id}}),
            case Phase of
                waiting -> mark_ready(update_subscription(Id, {active, Queries}, State));
                removing -> State
            end;
        _ -> State
    end;
transport({subscription_error, Id, _Reason}, State) ->
    case maps:get(Id, State#session.subscriptions, undefined) of
        undefined -> State;
        {Phase, _} ->
            emit(State, {subscription_rejected, {subscription, self(), Id}}),
            Next = remove_subscription(Id, State),
            case Phase of
                waiting -> mark_ready(Next);
                _ -> offline(protocol_error, Next)
            end
    end;
transport({unsubscribe_applied, Id, OptionalRows}, State) ->
    case OptionalRows of
        {some, Rows} -> apply_snapshot(deletes, Rows, State);
        nil -> ok
    end,
    emit(State, {unsubscribed, {subscription, self(), Id}}),
    mark_ready(remove_subscription(Id, State));
transport({transaction_update, Sets}, State) -> transaction(Sets, State), State;
transport({reducer_result, Id, _, {ok, _, #{query_sets := Sets}}}, State) ->
    transaction(Sets, State),
    complete(Id, committed, State);
transport({reducer_result, Id, _, ok_empty}, State) ->
    complete(Id, committed, State);
transport({reducer_result, Id, _, {error, _}}, State) ->
    complete(Id, rejected, State);
transport({reducer_result, Id, _, {internal_error, _}}, State) ->
    complete(Id, rejected, State);
transport({disconnected, _, _}, State) -> offline(transport_lost, State);
transport(connection_failed, State) -> offline(transport_lost, State);
transport({terminated, _}, State) -> offline(transport_lost, State);
transport(_, State) -> State.

apply_snapshot(Kind, Rows, #session{schema = Schema, cache = Cache}) ->
    Parts = ?ROWS:decode_table_rows(Schema, Rows),
    Changes = [maps:put(Kind, Values, #{table_name => Name, inserts => [], deletes => []})
               || {Name, Values} <- Parts],
    validate(Changes, Schema),
    ?CACHE:apply_changes(Cache, Changes).

transaction(Sets, #session{schema = Schema, cache = Cache} = State) ->
    Changes = ?ROWS:decode_query_sets(Schema, Sets),
    validate(Changes, Schema),
    Effective = ?CACHE:apply_changes(Cache, Changes),
    Typed = maps:from_list([{Name, pair_rows(Name, Inserts, Deletes, Schema)}
        || #{table_name := Name, inserts := Inserts, deletes := Deletes} <- Effective,
           Inserts =/= [] orelse Deletes =/= []]),
    case map_size(Typed) of
        0 -> ok;
        _ -> emit(State, {changed, Typed})
    end.

validate(Changes, #{tables := Tables}) ->
    lists:foreach(fun(#{table_name := Name, inserts := Inserts, deletes := Deletes} = Change) ->
        true = maps:is_key(Name, Tables),
        [] = maps:get(events, Change, []),
        lists:foreach(fun valid_row/1, Inserts ++ Deletes)
    end, Changes).

valid_row({decode_error, _}) -> error(invalid_row);
valid_row(Value) when is_map(Value) -> lists:foreach(fun valid_row/1, maps:values(Value));
valid_row(Value) when is_list(Value) -> lists:foreach(fun valid_row/1, Value);
valid_row({_, Value}) -> valid_row(Value);
valid_row(_) -> ok.

pair_rows(Name, Inserts, Deletes, Schema) ->
    case ?SCHEMA:primary_key_names(Schema, Name) of
        {ok, []} ->
            [{removed, Row} || Row <- Deletes] ++ [{added, Row} || Row <- Inserts];
        {ok, Keys} ->
            Key = fun(Row) -> [maps:get(Field, Row) || Field <- Keys] end,
            Previous = maps:from_list([{Key(Row), Row} || Row <- Deletes]),
            {Changes, Remaining} = lists:mapfoldl(fun(Row, Left) ->
                case maps:take(Key(Row), Left) of
                    {Old, Rest} -> {{replaced, Old, Row}, Rest};
                    error -> {{added, Row}, Left}
                end
            end, Previous, Inserts),
            [{removed, Row} || Row <- maps:values(Remaining)] ++ Changes
    end.

update_subscription(Id, Value, #session{subscriptions = Subs} = State) ->
    State#session{subscriptions = maps:put(Id, Value, Subs)}.

remove_subscription(Id, #session{subscriptions = Subs} = State) ->
    State#session{subscriptions = maps:remove(Id, Subs)}.

mark_ready(#session{status = online, ready = false, subscriptions = Subs} = State) ->
    case lists:all(fun({Phase, _}) -> Phase =:= active end, maps:values(Subs)) of
        true -> emit(State, ready), State#session{ready = true};
        false -> State
    end;
mark_ready(State) -> State.

complete(Id, Outcome, #session{pending = Pending} = State) ->
    case maps:take(Id, Pending) of
        error -> State;
        {Timer, Remaining} ->
            erlang:cancel_timer(Timer),
            emit(State, {reducer_finished, {call, self(), Id}, Outcome}),
            State#session{pending = Remaining}
    end.

offline(_, #session{status = offline} = State) -> State;
offline(Reason, #session{cache = Cache, subscriptions = Subs, pending = Pending} = State) ->
    stop_relay(State),
    ?CACHE:clear(Cache),
    emit(State, {disconnected, Reason}),
    lists:foreach(fun({Id, Timer}) ->
        erlang:cancel_timer(Timer),
        emit(State, {reducer_finished, {call, self(), Id}, outcome_unknown})
    end, maps:to_list(Pending)),
    Remaining = maps:fold(fun(Id, {Phase, Queries}, Acc) ->
        case Phase of
            removing -> emit(State, {unsubscribed, {subscription, self(), Id}}), Acc;
            _ -> maps:put(Id, {waiting, Queries}, Acc)
        end
    end, #{}, Subs),
    State#session{ready = false, status = offline, pending = #{}, subscriptions = Remaining,
                   relay = undefined, transport = undefined, generation = undefined}.

stop_relay(#session{relay = undefined}) -> ok;
stop_relay(#session{relay = {Pid, Monitor}}) ->
    demonitor(Monitor, [flush]),
    exit(Pid, kill),
    ok.

emit(#session{emit = Emit}, Event) -> Emit(Event), ok.

terminate(_, #session{cache = Cache} = State) ->
    stop_relay(State),
    try gen_server:stop(Cache) catch _:_ -> ok end,
    ok.

%% OTP diagnostics must not print credentials or transport messages.
format_status(Status) ->
    maps:without([message, log, reason, state], Status).
