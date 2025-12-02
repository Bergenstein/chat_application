
%% 1. Listens for incoming TCP connections on a specified port.
%% 2. Starts a client connection process for each accepted connection!
%% 3. Supports both manual and supervised modes for starting client connections.

-module(listener_tcp).
-define(CHAT_NAME, chat). 
-define(TIMEOUT, 300000). %% for accept/2

%% Public API
-export([start_link/1]).
-export([init/2]).

%% -------- start_link/1 (single-arity) -----

%%@allows starting listener_tcp module on a given port number 
-spec start_link(Port:: inet:port_number()) -> {ok, pid()}.
start_link(Port) when is_integer(Port), Port >= 0 -> 
    Pid = spawn_link(?MODULE, init, [Port, ?CHAT_NAME]),
    {ok, Pid}.
    % start_link(Port, ChatName).

%% ======init/2 + accept loop ======%
%@doc Initialise listening socket on a given port and then launches accept loop
-spec init(inet:port_number(), atom()) -> no_return().
init(Port, ChatName) ->
    %%trap exit signals and convert them to {'EXIT', Pid, Reason} 
    process_flag(trap_exit, true),
    ListenOptions = [{packet,4}, binary, {active,false}, {reuseaddr,true}, {backlog,128}],
    case gen_tcp:listen(Port, ListenOptions) of
        %% if succeeds -> start the loop 
        {ok, ListenSocket} -> loop(ListenSocket, ChatName);
        {error, Reason} ->
            error_logger:error_msg("listener_tcp: listen(~p) failed: ~p~n", [Port, Reason]),
            exit({listen_failed, Reason})
    end.

-spec loop(port(), atom()) -> ok.
%%@doc starts the accept loop (loop/2) using either manual and supervision mode. 
%% if client supervisor (client_sup) found -> supervision mode else starts children without supervision. 
loop(ListenSocket, ChatName) ->
    case gen_tcp:accept(ListenSocket, ?TIMEOUT) of
        %% A new client socket accepted
        {ok, Sock} ->
            case whereis(client_sup) of
                undefined ->
                   start_manually(Sock, ChatName),
                    loop(ListenSocket, ChatName);
                SupPid when is_pid(SupPid) ->
                    start_with_supervision(Sock, ChatName),
                    loop(ListenSocket, ChatName)
            end;
        %% if listener socket is closed -> terminate loop gracefully!
        {error, closed} -> 
            ok;
        {error, timeout} ->
            %% timed out -> log and loop on (continue listening)!!
            io:format("listener_tcp: no connection received; timed out after ~p ms~n", [?TIMEOUT]),
            loop(ListenSocket, ChatName);
        %% pattern: any other error on accept -> log it and loop on (continue listening)!!
        {error, Reason} ->
            error_logger:error_msg("listener_tcp: accept failed: ~p~n", [Reason]),
            loop(ListenSocket, ChatName)
    end.

start_with_supervision(Sock, ChatName) ->
    %% Supervisor mode: delegate starting children to the supervisior: client_sup!!
    case supervisor:start_child(client_sup, [{Sock, ChatName}]) of
        {ok, ChildPid} ->
            %% transfer control of socker to ChildPid 
            ok = gen_tcp:controlling_process(Sock, ChildPid),
            ChildPid ! socket_ready,
            ok;
        {error, Reason} ->
            error_logger:error_msg("listener_tcp: start_child failed: ~p~n", [Reason]),
            gen_tcp:close(Sock),
            ok
    end.

start_manually(Sock, ChatName) ->
    %% - Manual mode: start a client handler directly on its won without supervision ---
    case client_connection:start_link({Sock, ChatName}) of
        {ok, ChildPid} ->
            %%% transfer control of socket to ChildPid (the newly spanwed client_connection process)!
            ok = gen_tcp:controlling_process(Sock, ChildPid),
            ChildPid ! socket_ready,
            ok;
        {error, Reason} ->
            error_logger:error_msg("listener_tcp: client_connection start_link failed: ~p~n", [Reason]),
            gen_tcp:close(Sock),
            ok
    end.
