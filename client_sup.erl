%% 1. Supervises client_connection processes.
%% 2. Uses simple_one_for_one strategy to add and remove children dynamically
%% 3. Flags: intensity => 1, period => 5 

-module(client_sup).
-behaviour(supervisor).

%% Public API
-export([start_link/0, start_child/1, stop_child/1,
         which_children/0, count_children/0]).

%% Supervisor callback
-export([init/1]).

%% @doc start_link/0 Starts and registers the client supervisor as client_sup.
-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

%% @doc Start a new client_connection worker.
-spec start_child({port(), atom()}) -> {ok, pid()} | {error, term()} | {ok, undefined}.
start_child(Arg = {_Sock, _ChatName}) ->
    supervisor:start_child(?MODULE, [Arg]).

%% @doc Stop a specific client_connection worker (Pid).
-spec stop_child(pid()) -> ok | {error, term()}.
stop_child(Pid) when is_pid(Pid) ->
    supervisor:terminate_child(?MODULE, Pid).

%% @doc Returns all child processes coupled with their details.
-spec which_children() -> [{undefined | term(), pid(), worker | supervisor, [module()]}].
which_children() ->
    supervisor:which_children(?MODULE).

%% @doc Returns a map plus counts of all different types of child processes unders its supervision.
-spec count_children() -> #{active := non_neg_integer(), specs := non_neg_integer(),
                            supervisors := non_neg_integer(), workers := non_neg_integer()}.
count_children() ->
    supervisor:count_children(?MODULE).

%%@doc this is callback that inits the client supervisor.
-spec init([]) -> {ok, {supervisor:sup_flags(), [supervisor:child_spec()]}}.
init([]) ->
    SupFlags = #{strategy => simple_one_for_one, intensity => 1, period => 5},
    ChildSpec = #{
        id => client_connection, %% ignored for simple_one_for_one
        start => {client_connection, start_link, []},
        restart => temporary, 
        shutdown => 5000,
        type => worker,
        modules => [client_connection]
    },

    {ok, {SupFlags, [ChildSpec]}}.
