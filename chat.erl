%========== %% Chat Server =======================%
%%===============================================================
%% 1. Manage registration of users.
%% 2. handle message communication (routing) between users
%% 3. provide support for braodcasting operations!!

-module(chat).
-behaviour(gen_server).

%% External functions (API)

-export([start_link/1, stop/0]).
-export([register/3, unregister/2, send/4, broadcast/2, list_users/1]).

%% gen_server related funcs. 

-export([init/1, handle_call/3, handle_cast/2, handle_info/2,
         terminate/2, code_change/3]).

%% ===========================================================
%% Using a record of maps to handle state of the chat. 
-record(state, {users = #{}, pid_to_uid = #{}, monitors = #{}}).

%%@doc starts the link using a generic server 
-spec start_link(Name :: atom()) -> {ok, pid()} | {error, term()}.
start_link(Name) ->
    gen_server:start_link({local, Name}, ?MODULE, [], []).

%%@doc sync call to stop the server 
-spec stop() -> ok.
stop() ->
    gen_server:call(?MODULE, stop).

%%%@doc registration operations dealing wuth user registration also done synchronously 
-spec register(Name :: atom(), UserId :: term(), UserPid :: pid()) -> ok.
register(Name, UserId, UserPid) ->
    gen_server:call(Name, {register, UserId, UserPid}).

%%@@ doc removing users via async calls handled by gen server's cast. 
-spec unregister(Name :: atom(), UserId :: term()) -> ok.
unregister(Name, UserId) ->
    gen_server:cast(Name, {unregister, UserId}), ok.

%%@ doc logic for meessage (private) communication between two users in sync fashion
-spec send(Name :: atom(), FromUserId :: term(), ToUserId :: term(), Msg :: list()) ->
    ok | {error, not_found}.
send(Name, FromUserId, ToUserId, Msg) ->
    gen_server:call(Name, {send, FromUserId, ToUserId, Msg}).

%%@doc async broadcasting logic--broadcasting a msg to all users 
-spec broadcast(FromUserId :: term(), Message :: term()) -> ok.
broadcast(FromUserId, Message) ->
    gen_server:cast(?MODULE, {broadcast, FromUserId, Message}), ok.

%%@ listing all users present and registered 
-spec list_users(Name :: atom()) -> [term()].
list_users(Name) ->
    gen_server:call(Name, list_users).

%% ========================%%
%%gen_server Callbacks

-spec init([]) -> {ok, #state{}}.
init([]) ->
    {ok, #state{}}.

%% logoc to handle all sync requested made to the server.
-spec handle_call(term(), {pid(), term()}, #state{}) ->
        {reply, term(), #state{}} | {stop, normal, ok, #state{}}.

%%@doc hands sync calls dealing with user registration and user state update
handle_call({register, UserId, UserPid}, _From,
            Curr_State = #state{users=Users, pid_to_uid=PidsToUids, monitors=MonitorsMap}) ->
        %% check if user already exists in the users map 
    case maps:find(UserId, Users) of %% reconnecting user
        %% if it does then stop monitoring its old PID and instead update its PID with new PID in the UsersPId map. 2. Monitor its new PID by adding it to the map of monitored processes 3. update the state and continue looping
        {ok, PreviousPid} ->
            demonitor_processes(PreviousPid, MonitorsMap),
            MonitorRef = erlang:monitor(process, UserPid),
            UpdatedUsers = Users#{UserId => UserPid},
            UpdatedPidsToUids = (maps:remove(PreviousPid, PidsToUids))#{UserPid => UserId},
            UpdatedMonitorsMap = (maps:remove(PreviousPid, MonitorsMap))#{UserPid => MonitorRef},

            {reply, ok, Curr_State#state{users=UpdatedUsers,
                                         pid_to_uid=UpdatedPidsToUids,
                                         monitors=UpdatedMonitorsMap}};
        %% If the PID cannot be found, user doesnt exist so add it to the maps, broadcast it to clients and loop on
        error ->
            MonitorRef = erlang:monitor(process, UserPid),
            UpdatedUsers = Users#{UserId => UserPid},
            UpdatedPidsToUids = PidsToUids#{UserPid => UserId},

            UpdatedMonitorsMap = MonitorsMap#{UserPid => MonitorRef},
            broadcast_to_clients(Users, UserId, {join, UserId}),
            {reply, ok, Curr_State#state{users=UpdatedUsers,
                                         pid_to_uid=UpdatedPidsToUids,
                                         monitors=UpdatedMonitorsMap}}
    end;
%% handler logic for sync calls to server to deal with request to send private messages between two processes. 
handle_call({send, FromUserId, ToUserId, Msg}, _From,
            Curr_State = #state{users=Users}) -> 
    Reply =                       
        case {maps:is_key(FromUserId, Users), maps:find(ToUserId, Users)} of
            %% check sender is registered && find the pid of the recipient 
            {true, {ok, ToPid}} -> 
                ToPid ! {msg, FromUserId, Msg}, 
                ok;                        
            _ ->  %% if you arent registered you camt send messages
                {error, not_found}             
        end,
    {reply, Reply, Curr_State}; %% return reply; do not alter state of server


%%@doc dealing with sync request to server to list users 
handle_call(list_users, _From, Curr_State = #state{users=Users}) ->
    {reply, maps:keys(Users), Curr_State};

%%@doc dealing with normal stopping request 
handle_call(stop, _From, Curr_State) ->
    {stop, normal, ok, Curr_State}.

%5@doc asynchronous logic 
-spec handle_cast(term(), #state{}) -> {noreply, #state{}}.

%% handler logic dealing with async requests to unregister a user 
handle_cast({unregister, UserId},
            Curr_State = #state{users=Users, pid_to_uid=PidsToUids, monitors=MonitorsMap}) ->
    case maps:take(UserId, Users) of
        error -> %% if user doesnt exist just loop on ( do nothing) 
            {noreply, Curr_State};
        {Pid, UpdatedUsers} -> %% if PId is found 
            %% stop monitoring the process and remove it from the maps all 
            demonitor_processes(Pid, MonitorsMap),
            UpdatedPidsToUids = maps:remove(Pid, PidsToUids),
            UpdatedMonitorsMap = maps:remove(Pid, MonitorsMap),

            %% broadcast this removal operation to all other members 
            broadcast_to_clients(UpdatedUsers, UserId, {leave, UserId}),
            %%loop on with the updated state 
            {noreply, Curr_State#state{users=UpdatedUsers,
                                       pid_to_uid=UpdatedPidsToUids,
                                       monitors=UpdatedMonitorsMap}}
    end;

%% async request handler for broadcasting operations
%% async request handler for broadcasting operations
handle_cast({broadcast, FromUserId, Message}, Curr_State = #state{users=Users}) ->
    case maps:is_key(FromUserId, Users) of
        true ->
            %% If the user is registered, broadcast the message
            broadcast_to_clients(Users, FromUserId, {broadcast, FromUserId, Message});
        false ->
            %% If the user is not registered, do nothing
            ok
    end,
    {noreply, Curr_State}.


-spec handle_info(term(), #state{}) -> {noreply, #state{}}.

%% extra logic that Handle monitor 'DOWN' for a client process 
handle_info({'DOWN', _Ref, process, Pid, _Reason},
            Curr_State = #state{users=Users, pid_to_uid=PidsToUids, monitors=MonitorsMap}) ->
    case maps:take(Pid, PidsToUids) of
        {UserId, UpdatedPidsToUids} ->
            UpdatedUsers = maps:remove(UserId, Users),
            UpdatedMonitorsMap = maps:remove(Pid, MonitorsMap),
            broadcast_to_clients(UpdatedUsers, UserId, {leave, UserId}),
            {noreply, Curr_State#state{users=UpdatedUsers,
                                       pid_to_uid=UpdatedPidsToUids,
                                       monitors=UpdatedMonitorsMap}};
        error ->
            {noreply, Curr_State}
    end;

handle_info(_Info, Curr_State) ->
    {noreply, Curr_State}.

-spec terminate(term(), #state{}) -> ok.
terminate(_Reason, _Curr_State) -> 
    ok.

-spec code_change(term(), #state{}, term()) -> {ok, #state{}}.
code_change(_OldVsn, Curr_State, _Extra) -> {ok, Curr_State}.


%% ===========================================================
%% Internal Helper Functions

%% mentioned in my theoretical notes and report that this can be done in alternate ways.
-spec broadcast_to_clients(map(), term(), term()) -> ok.
broadcast_to_clients(Users, FromUserId, Event) ->
    _ = [Pid ! Event || {Uid, Pid} <- maps:to_list(Users), Uid =/= FromUserId],
    ok.

-spec demonitor_processes(pid(), map()) -> ok.
demonitor_processes(Pid, MonitorsMap) ->
    case maps:find(Pid, MonitorsMap) of
        {ok, Ref} -> erlang:demonitor(Ref, [flush]);
        error -> ok
    end.
