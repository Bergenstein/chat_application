%% 1. handles client connection to the chat server.
%% 2. Uses gen_server behaviour
%% 3. It processes incoming messages from the client and sends them to the chat server.

-module(client_connection).
-behaviour(gen_server).

%% API public 
-export([start_link/1]).

%% gen_server functions 
-export([init/1, handle_info/2,
         terminate/2]).

%%a record to keep a track of the state of client connections
-record(state, {
    sock :: port(), %TCP socket
    chat_name :: atom(), %chat server name
    user_id :: term() | undefined 
}).

%%------------------------------------------------------------------
%% Public API %%%%
%%------------------------------------------------------------------

%%@doc Spawns a connection handler. 
-spec start_link({Port:: port(), atom()}) -> {ok, pid()}.
start_link({Socket, ChatName})->
    gen_server:start_link(?MODULE, {Socket, ChatName}, []).


%% -------gen_server fuctions -----------

%%@doc initialises state of client connection process 
-spec init({port(), atom()}) -> {ok, #state{}}.
init({Socket, ChatName}) ->
    process_flag(trap_exit, true),
    %% we keep the socket passive until a listener transfers ownership and signals to us.
    ok = inet:setopts(Socket, [binary, {packet,4}, {active,false}]),
    {ok, #state{sock = Socket, chat_name = ChatName, user_id = undefined}}.

%%@doc this func is not used in this module
% -spec handle_call(term(), gen_server:from(), #state{}) -> {reply, term(), #state{}}.
% handle_call(_Req, _FromUserId, State) ->
%     {reply, ok, State}.

%%@doc not used in this module 
% -spec handle_cast(term(), #state{}) -> {noreply, #state{}}.
% handle_cast(_Msg, State) ->
%     {noreply, State}.

%% Listener has transferred ownership and can now now go active.

%%@doc handles all different types of incoming messages to client_connection!!
-spec handle_info(term(), #state{}) -> {noreply, #state{}} | {stop, term(), #state{}}.
%% socket_ready; listener transferred control => set active to once
handle_info(socket_ready, State = #state{sock = Sock}) ->
    ok = inet:setopts(Sock, [{active,once}]),
    {noreply, State};

%%TCP input FromUserId the remote client --
% handle_info({tcp, Sock, Bin}, State = #state{sock = Sock}) ->
%     Term = binary_to_term(Bin), %% convert the binary received to Term
%     {noreply, handle_client_msg(Term, State)};

handle_info({tcp, Sock, Bin}, State = #state{sock = Sock}) ->
    %% prevents malicious users sending terms to crash server 
    case catch binary_to_term(Bin, [safe]) of
        {'EXIT', _} ->
            ok = gen_tcp:send(Sock, term_to_binary({error, bad_request})),
            ok = inet:setopts(Sock, [{active,once}]),
            {noreply, State};
        Term ->
            NewState = handle_client_msg(Term, State),
            ok = inet:setopts(Sock, [{active,once}]),
            {noreply, NewState}
    end;

handle_info({tcp_closed, Sock}, State = #state{sock = Sock, chat_name = Chat, user_id = UserId}) ->
    case UserId of %% if user was registered, unregister from chat server!
        undefined -> ok;
        _ -> chat:unregister(Chat, UserId)
    end,
    {stop, normal, State};

%% TCP error from remote client
handle_info({tcp_error, Sock, Reason}, State = #state{sock = Sock, chat_name = Chat, user_id = UserId}) ->
    case UserId of
        undefined -> ok;
        _ -> chat:unregister(Chat, UserId)
    end,
    gen_tcp:close(Sock),
    {stop, {tcp_error, Reason}, State};

%%Forwardsprivate messages from chat server to the client socket.
handle_info({msg, FromUserId, Message}, State = #state{sock = Sock}) ->
    ok = gen_tcp:send(Sock, term_to_binary({msg, FromUserId, Message})),
    {noreply, State};

handle_info({broadcast, FromUserId, Message}, State = #state{sock = Sock}) ->
    ok = gen_tcp:send(Sock, term_to_binary({broadcast, FromUserId, Message})),
    {noreply, State};

handle_info({join, UserId}, State = #state{sock = Sock}) ->
    ok = gen_tcp:send(Sock, term_to_binary({join, UserId})),
    {noreply, State};

handle_info({leave, UserId}, State = #state{sock = Sock}) ->
    ok = gen_tcp:send(Sock, term_to_binary({leave, UserId})),
    {noreply, State};

%% Other other forms of messages are ignored
handle_info(_Other, State) ->
    {noreply, State}.

terminate(_Reason, #state{chat_name = Chat, user_id = Uid}) ->
    case Uid of
        undefined -> ok;
        _ -> chat:unregister(Chat, Uid)
    end,
    ok.

% code_change(_OldVsn, State, _Extra) ->
%     {ok, State}.


%% Internal helper functions-----

handle_client_msg({register, NewUid},
                  State = #state{sock = Sock, chat_name = Chat}) ->
    chat:register(Chat, NewUid, self()),
    ok = gen_tcp:send(Sock, term_to_binary({ok, registered})),
    State#state{user_id = NewUid};

handle_client_msg({send, To, Msg},
                  State = #state{sock = Sock, chat_name = Chat, user_id = FromUserId}) when FromUserId =/= undefined ->
    Reply = chat:send(Chat, FromUserId, To, Msg),
    ok = gen_tcp:send(Sock, term_to_binary(Reply)),
    State;
handle_client_msg({send, _To, _Msg},
                  State = #state{sock = Sock, user_id = undefined}) ->
    ok = gen_tcp:send(Sock, term_to_binary({error, not_registered})),
    State;

handle_client_msg({broadcast, Msg},
                  State = #state{sock = Sock, user_id = FromUserId}) when FromUserId =/= undefined ->
    _ = chat:broadcast(FromUserId, Msg),
    ok = gen_tcp:send(Sock, term_to_binary({ok, broadcasted})),
    State;
handle_client_msg({broadcast, _Msg},
                  State = #state{sock = Sock, user_id = undefined}) ->
    ok = gen_tcp:send(Sock, term_to_binary({error, not_registered})),
    State;

handle_client_msg(list_users,
                  State = #state{sock = Sock, chat_name = Chat}) ->
    Users = chat:list_users(Chat),
    ok = gen_tcp:send(Sock, term_to_binary({users, Users})),
    State;

handle_client_msg(unregister,
                  State = #state{sock = Sock, chat_name = Chat, user_id = Uid}) when Uid =/= undefined ->
    chat:unregister(Chat, Uid),
    ok = gen_tcp:send(Sock, term_to_binary({ok, unregistered})),
    State#state{user_id = undefined};
handle_client_msg(unregister,
                  State = #state{sock = Sock, user_id = undefined}) ->
    ok = gen_tcp:send(Sock, term_to_binary({error, not_registered})),
    State;

%% support the chatbot FSM system commands
handle_client_msg({system, To, Cmd},
                  State = #state{sock = Sock, chat_name = Chat, user_id = FromUserId}) when FromUserId =/= undefined ->
    Reply = chat:send(Chat, FromUserId, To, {system, FromUserId, Cmd}),
    ok = gen_tcp:send(Sock, term_to_binary(Reply)),
    State;
handle_client_msg({system, _To, _Cmd},
                  State = #state{sock = Sock, user_id = undefined}) ->
    ok = gen_tcp:send(Sock, term_to_binary({error, not_registered})),
    State;

handle_client_msg(_Other, State = #state{sock = Sock}) ->
    ok = gen_tcp:send(Sock, term_to_binary({error, bad_request})),
    State.
