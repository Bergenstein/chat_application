
%% a simple chatbot implemented as an FSM using gen_statem behaviour

-module(chat_bot).
-behaviour(gen_statem).

-export([start_link/0, stop/0]).
-export([callback_mode/0, init/1, terminate/3, code_change/4]).
-export([idle/3, greeting/3, joke_mode/3, help_mode/3]).

%% macros for chat server, bot name and bot.. 
-define(CHAT, chat).
-define(BOT_NAME, chat_bot).
-define(BOT_ID, "chatbot").
-define(TIMEOUT, 200). 


%% the hardcoded replies from chabot FSM to users

-define(GREETING, {reply, "Hello! How can I assist you today?"}).
-define(HELP, {reply, "Commands: Hi | Tell me a joke | help | Bye"}).
-define(STATES,{reply, "Known states are: idle, greeting, joke_mode, help_mode"}).
-define(JOKE,{reply, "Why do programmers prefer dark mode? Because light attracts bugs."}).

%% a record to keep track of the chatbot's data
-record(data, {
    session_user = undefined,
    chat_pid = undefined,
    chat_monitor = undefined
}).

%% state and data types 
-type state() :: idle | greeting | joke_mode | help_mode.
-type data()  :: #data{}.

%%@doc starts chatbot if not started already.
-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    gen_statem:start_link({local, ?BOT_NAME}, ?MODULE, [], []).

%%@doc stops chatbot if it is running.
-spec stop() -> ok.
stop() ->
    case whereis(?BOT_NAME) of
        undefined -> ok;
        Pid -> gen_statem:stop(Pid)
    end.

%%@doc callback mode for gen_statem: state_functions
-spec callback_mode() -> state_functions.
callback_mode() -> state_functions.

%%@doc initialises chatbot FSM in idle state with empty dara record.
-spec init(list()) ->
    {ok, state(), data(), gen_statem:state_enter_actions()} | {ok, state(), data()}.
init([]) ->
    {ok, idle, #data{}, [{state_timeout, 0, try_register}]}.

%%@doc handles termination of chatbot FSM.
-spec terminate(term(), state(), data()) -> ok.
terminate(_, _, _) -> ok.

%%@doc code change handler for chatbot FSM.
-spec code_change(term(), state(), data(), term()) -> {ok, state(), data()}.
code_change(_, StateName, DataRecord, _) -> {ok, StateName, DataRecord}.


-spec idle(gen_statem:event_type(), term(), data()) ->
          gen_statem:event_handler_result(state()).

%%try to register. If failure, retry every 200 ms without changing state.
idle(state_timeout, try_register, BotData) ->
    case check_registry(BotData) of
        {ok, UpdatedData} -> {keep_state, UpdatedData};
        retry -> {keep_state, BotData, [{state_timeout, ?TIMEOUT, try_register}]}
    end;
%% Chat process went down => clear both chat_pid and chat_monitor in the record and retry registration straight away.
idle(info, {'DOWN', ChatMonitorRef, process, ChatPid, _}, BotData = #data{chat_monitor = ChatMonitorRef, chat_pid = ChatPid}) ->
    {keep_state, BotData#data{chat_monitor = undefined, chat_pid = undefined}, [{state_timeout, 0, try_register}]};

%% the active session user has just left => clear session_user by setting it to undefined inside of BotData's data record.
idle(info, {leave, LeavingUser}, BotData = #data{session_user = LeavingUser}) ->
    {keep_state, BotData#data{session_user = undefined}};

%% sendds response to system queries 
idle(info, {msg, FromUserId, {system, FromUserId, list_states}}, BotData) ->
    send(FromUserId, ?STATES), {keep_state, BotData}; %% send list of states
idle(info, {msg, FromUserId, {system, FromUserId, next_state}}, BotData) ->
    %% the state is ilde
    send(FromUserId, {reply, "Current state is: idle"}), {keep_state, BotData};
%% user wants to disconnect
idle(info, {msg, FromUserId, {system, FromUserId, bye}}, BotData) ->
    send(FromUserId, {reply, disconnected}), {keep_state, BotData};

%% FSM transitions based on text commands from user
idle(info, {msg, FromUserId, Text}, BotData) when is_list(Text) ->
    case parse_classify_user_text(Text) of
        joke ->
            send(FromUserId, ?JOKE), %% transition to joke state
            {next_state, joke_mode, BotData#data{session_user = FromUserId}};
        help ->
            send(FromUserId, ?HELP), %% transitoon to help state 
            {next_state, help_mode, BotData#data{session_user = FromUserId}};
        hi ->
            send(FromUserId, ?GREETING), %% transition to greeting state
            {next_state, greeting, BotData#data{session_user = FromUserId}};
         
        bye -> 
            send(FromUserId, {reply, disconnected}),
            {keep_state, BotData};
        time ->
            send_time(FromUserId), %%send time to user 
            {next_state, greeting, BotData#data{session_user = FromUserId}};
        other -> %% unrecognized command so greet and transition to greeting state
            send(FromUserId, ?GREETING),
            {next_state, greeting, BotData#data{session_user = FromUserId}}
    end;
%% catch-all in idle. Ignore any other events, other than provided, and stay in idle
idle(_, _, BotData) ->
    {keep_state, BotData}.

%% @doc
-spec greeting(gen_statem:event_type(), term(), data()) ->
          gen_statem:event_handler_result(state()).


%% when bot is in greeting state and if the active user leaves whilest, release the session and then go to idle state.
greeting(info, {leave, LeavingUser}, BotData = #data{session_user = LeavingUser}) ->
    {next_state, idle, BotData#data{session_user = undefined}};


%-----system commands from active user----------------%

%% handle when active user asks for states 
greeting(info, {msg, FromUserId, {system, FromUserId, list_states}}, BotData = #data{session_user = FromUserId}) ->
    send(FromUserId, ?STATES), {keep_state, BotData};
%% handle when user asks for current state and send it back to session user
greeting(info, {msg, FromUserId, {system, FromUserId, next_state}}, BotData = #data{session_user = FromUserId}) ->
    send(FromUserId, {reply, "Current state is: greeting"}), {keep_state, BotData};

%% user wants to disconnect => acknowledge; go to idle state and clear session_user
greeting(info, {msg, FromUserId, {system, FromUserId, bye}}, BotData = #data{session_user = FromUserId}) ->
    send(FromUserId, {reply, disconnected}), {next_state, idle, BotData#data{session_user = undefined}};

%% ---Text commands from the active session user
greeting(info, {msg, FromUserId, Text}, BotData = #data{session_user = FromUserId}) when is_list(Text) -> 
    %% parse and classify text into: joke, help, hi, bye, time, other using parse_classify_user_text helper function and then transition 
    case parse_classify_user_text(Text) of
        joke ->
            send(FromUserId, ?JOKE),
            {next_state, joke_mode, BotData}; %% transition to joke mode
        help ->
            send(FromUserId, ?HELP),
            {next_state, help_mode, BotData}; %% FSM transition to help mode
        hi ->
            send(FromUserId, ?GREETING),
            {keep_state, BotData}; %% stay in greeting state
        bye ->
            send(FromUserId, {reply, disconnected}),
            {next_state, idle, BotData#data{session_user = undefined}};
        time ->
            send_time(FromUserId),
            {keep_state, BotData};
        other ->
            send(FromUserId, {reply, "I can tell jokes or help or even tell you the time if you haven't a watch around, mate. Try 'Tell me a joke' or 'help' or 'time'."}),
            {keep_state, BotData}
    end;

%% Busy reply to other users while a session is active
greeting(info, {msg, OtherUserId, _}, BotData = #data{session_user = CurrentUser}) when OtherUserId =/= CurrentUser ->
    send(OtherUserId, {reply, lists:flatten(io_lib:format("Busy with ~p. Please try later. Not designed to handle multiple users mate!!", [CurrentUser]))}),
    {keep_state, BotData};

%% Ignore any other events, and stay in greeting
greeting(_, _, BotData) ->
    {keep_state, BotData}.

%%JOKE MODE --
-spec joke_mode(gen_statem:event_type(), term(), data()) ->
          gen_statem:event_handler_result(state()).
%% handle when active user leaves whilst in joke mode => release session and go to idle state.
joke_mode(info, {leave, LeavingUser}, BotData = #data{session_user = LeavingUser}) ->
    {next_state, idle, BotData#data{session_user = undefined}};

%% the active user asks for states when bot is in joke mode. send list of states back to user.
joke_mode(info, {msg, FromUserId, {system, FromUserId, list_states}}, BotData = #data{session_user = FromUserId}) ->
    send(FromUserId, ?STATES), {keep_state, BotData};

%% active user asks for next state when bot is in joke mode. Send it back to him/her.
joke_mode(info, {msg, FromUserId, {system, FromUserId, next_state}}, BotData = #data{session_user = FromUserId}) ->
    send(FromUserId, {reply, "Current state is: joke_mode"}), {keep_state, BotData};

%% disconnect request when FSM bot in joke state. Acknowledge, go to idle state; also clear session_user.
joke_mode(info, {msg, FromUserId, {system, FromUserId, bye}}, BotData = #data{session_user = FromUserId}) ->
    send(FromUserId, {reply, disconnected}), {next_state, idle, BotData#data{session_user = undefined}};

joke_mode(info, {msg, FromUserId, Text}, BotData = #data{session_user = FromUserId}) when is_list(Text) ->
    %% parse and classify text, received when bot in joke state, into: joke, help, hi, bye, time, other using parse_classify_user_text helper function and then transition 
    case parse_classify_user_text(Text) of
        joke ->
            send(FromUserId, ?JOKE),
            {keep_state, BotData};
        help ->
            send(FromUserId, ?HELP),
            {next_state, help_mode, BotData};
        hi ->
            send(FromUserId, ?GREETING),
            {next_state, greeting, BotData};
        bye ->
            send(FromUserId, {reply, disconnected}),
            {next_state, idle, BotData#data{session_user = undefined}};
        time ->
            send_time(FromUserId),
            {keep_state, BotData};
        other ->
            send(FromUserId, {reply, "What do you mean? I didn't get that. Type 'help'."}),
            {keep_state, BotData}
    end;

joke_mode(info, {msg, OtherUserId, _}, BotData = #data{session_user = CurrentUser}) when OtherUserId =/= CurrentUser ->
    send(OtherUserId, {reply, lists:flatten(io_lib:format("Busy with ~p. Please try later. Cannot handle multiple users mate", [CurrentUser]))}),
    {keep_state, BotData};

%% Wildcard pattern: Ignore any other events, and stay in joke mode
joke_mode(_, _, BotData) ->
    {keep_state, BotData}.

%% Help Mode 
-spec help_mode(gen_statem:event_type(), term(), data()) ->
          gen_statem:event_handler_result(state()).

%% handle when active user leaves whilst FSM bot is in help mode.
help_mode(info, {leave, LeavingUser}, BotData = #data{session_user = LeavingUser}) ->
    {next_state, idle, BotData#data{session_user = undefined}};

help_mode(info, {msg, FromUserId, {system, FromUserId, list_states}}, BotData = #data{session_user = FromUserId}) ->
    send(FromUserId, ?STATES), {keep_state, BotData};

help_mode(info, {msg, FromUserId, {system, FromUserId, next_state}}, BotData = #data{session_user = FromUserId}) ->
    send(FromUserId, {reply, "Current state is: help_mode"}), {keep_state, BotData};

help_mode(info, {msg, FromUserId, {system, FromUserId, bye}}, BotData = #data{session_user = FromUserId}) ->
    send(FromUserId, {reply, disconnected}), {next_state, idle, BotData#data{session_user = undefined}};

help_mode(info, {msg, FromUserId, Text}, BotData = #data{session_user = FromUserId}) when is_list(Text) ->
    case parse_classify_user_text(Text) of
        joke ->
            send(FromUserId, ?JOKE),
            {next_state, joke_mode, BotData};
        help ->
            send(FromUserId, ?HELP),
            {keep_state, BotData};
        hi ->
            send(FromUserId, ?GREETING),
            {next_state, greeting, BotData};
        bye ->
            send(FromUserId, {reply, disconnected}),
            {next_state, idle, BotData#data{session_user = undefined}};
        time ->
            send_time(FromUserId),
            {keep_state, BotData};
        other ->
            send(FromUserId, {reply, "What do you mean? I didn't get that. Type 'help'."}),
            {keep_state, BotData}
    end;

help_mode(info, {msg, OtherUserId, _}, BotData = #data{session_user = CurrentUser}) when OtherUserId =/= CurrentUser ->
    send(OtherUserId, {reply, lists:flatten(io_lib:format("Busy with ~p. Please try later. Cannot handle multiple users mate", [CurrentUser]))}),
    {keep_state, BotData};

%% Wildcard pattern: Ignore any other events, and stay in help mode
help_mode(_, _, BotData) ->
    {keep_state, BotData}.

%% Internal Helper routines 
-spec send(term(), term()) -> ok | {error, not_found}.
send(RecipientId, Payload) ->
    chat:send(?CHAT, ?BOT_ID, RecipientId, Payload).

-spec send_time(term()) -> ok | {error, not_found}.
send_time(RecipientId) ->
    Timestamp = format_time(),
    send(RecipientId, {reply, lists:concat(["Current time where I am located is: ", Timestamp])}).

-spec check_registry(data()) -> {ok, data()} | retry.
%% checks if chat is availabke. if available, tries to register the bot with it. If successful, monitors chat process and updates data record. If chat process cannnot be found or if registration fails, returns 'retry'.
check_registry(BotData) ->
    case whereis(?CHAT) of
        undefined ->
            retry;
        ChatPid when is_pid(ChatPid) ->
            case catch chat:register(?CHAT, ?BOT_ID, self()) of
                ok ->
                    case BotData#data.chat_monitor of
                        %% if not monitored yet, monitor it and update data record
                        undefined ->
                            MonitorRef = erlang:monitor(process, ChatPid),
                            {ok, BotData#data{chat_pid = ChatPid, chat_monitor = MonitorRef}};
                        %% else if monitored => demonitor the old chat process and istead monitor the new chat process and update data record
                        OldMonitorRef ->
                            erlang:demonitor(OldMonitorRef, [flush]),
                            MonitorRef = erlang:monitor(process, ChatPid),
                            {ok, BotData#data{chat_pid = ChatPid, chat_monitor = MonitorRef}}
                    end;
                {'EXIT', _} ->
                    retry
            end
    end.


-spec parse_classify_user_text(string()) -> joke | help | hi | bye | time | other.
%% command parsing helper function that handles when user input is in quotes by removing the quotes using helpers cleam_text/1 and remove_quotes/1. It then classified the cleaned input into one of the system commands 
parse_classify_user_text(Text) ->
    Norm = clean_text(Text),
    case Norm of
        "Tell me a joke" -> joke;
        "help" -> help;
        "Hi" -> hi;
        "Bye" -> bye;
        "time"-> time;
        _  -> other
    end.

-spec clean_text(string()) -> string().
clean_text(Str) ->
    string:trim(remove_quotes(Str)).


-spec remove_quotes(string()) -> string().
%% if string is 2 chars or more and starts and ends with same quote char, remove the quotes. Else return the string as is.
remove_quotes(Str) when is_list(Str), length(Str) >= 2 ->
    case {hd(Str), lists:last(Str)} of
        {$", $"} -> lists:sublist(Str, 2, length(Str) - 2);
        {$', $'} -> lists:sublist(Str, 2, length(Str) - 2);
        _  -> Str
    end;
%% if string is less than 2 characters long. Return untouched 
remove_quotes(Str) ->
    Str.

-spec format_time() -> string().
format_time() ->
    {{Y,Mo,D},{H,Mi,S}} = erlang:localtime(),
    lists:flatten(
      io_lib:format("~4..0B-~2..0B-~2..0B ~2..0B:~2..0B:~2..0B", [Y,Mo,D,H,Mi,S])
    ).
