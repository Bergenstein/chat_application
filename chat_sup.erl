
%% 1. Supervises the chat server, client supervisor, and TCP listener.
%% 2. Uses rest_for_one strategy.
%% 3. Flags: intensity => 5, period => 10
-module(chat_sup).
-behaviour(supervisor).

-define(CHAT_NAME, chat). %macro for name of chat server 

-export([start_link/1]).
-export([init/1]).

%% @doc Start the supervision tree for a given TCP Port.
-spec start_link(inet:port_number()) -> {ok, pid()} | {error, term()}.
start_link(Port) when is_integer(Port), Port >= 0 ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, [Port]).

%% @doc Supervisor spec: rest_for_one + child specs (map-style).
-spec init([inet:port_number()]) ->
          {ok, {supervisor:sup_flags(), [supervisor:child_spec()]}}.
init([Port]) ->
    Flags_Sup = #{strategy => rest_for_one, intensity => 5, period => 10},

    ChatSpec = #{
        id => chat,
        start => {chat, start_link, [?CHAT_NAME]},
        restart => permanent,
        shutdown => 2000,
        type => worker,
        modules => [chat]
    },

    ClientSupSpec = #{
        id => client_sup,
        start => {client_sup, start_link, []},
        restart => permanent,
        type => supervisor,
        modules => [client_sup]
    },

    ListenerSpec = #{
        id => listener_tcp,
        start => {listener_tcp, start_link, [Port]},
        restart => permanent,
        shutdown => 2000,
        type => worker,
        modules => [listener_tcp]
    },

    %% Start order is imporant for rest_for_on strat:
    %% chat then ->  client_sup and then -> listener_tcp
    {ok, {Flags_Sup, [ChatSpec, ClientSupSpec, ListenerSpec]}}.
