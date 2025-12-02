%%  TCP client for chat application.
%% 1- Connects to a chat server
%% 2- Sends user commands as Erlang terms 
%% 3. Receives and displays messages from server
%% 4- Handles both user input and network messages concurrently

-module(client_tcp).
-export([start/2]).
-export([loop/1, input_loop/2]).

%%@doc starts the client; connects to the server at a given host and given port.
-spec start(Host :: inet:ip_address(), Port :: inet:port_number()) -> ok.
start(Host, Port) ->
    case gen_tcp:connect(Host, Port, [{packet,4}, binary, {active,true}]) of
        %% if connection is successful, start the main network loop and
        %% a separate linked process for user input running input_loop.
        {ok, Socket} ->
            _InputPid = spawn_link(?MODULE, input_loop, [Socket, self()]),
            loop(Socket);
        {error, Reason} -> 
            io:format("Couldn't connect because of ~p~n", [Reason]), 
            ok
    end.

%% @doc Main client loop for handling incoming messages from the server.
-spec loop(Socket :: port()) -> ok.
loop(Socket) ->
    receive
        {user_quit, _From} ->
            %% socket may already be closed by inpue so ignore errors
            catch gen_tcp:close(Socket),
            ok;
        {tcp, Socket, Binary} ->
            %% changes incoming binary daya to erlang term 
            case catch binary_to_term(Binary) of
                {'EXIT', _Reason} ->
                    io:format("malformed data received: ~p~n", [Binary]);
                ErlangTerm -> 
                    process_requests(ErlangTerm)
            end,
            loop(Socket); 
        {tcp_error, Socket, Reason} ->
            io:format("closing connection due to network error ~p~n", [Reason]),
            gen_tcp:close(Socket),
            ok;
        % pattern matches when the connection is closed.
        {tcp_closed, Socket} ->
            io:format("server is currently offline~n"),
            ok
    end.

%% @doc helper function that Processes and displays different types of messages received from the server.
-spec process_requests(term()) -> ok.
process_requests(ErlangTerm) ->
    case ErlangTerm of
        {ok, Message} ->
            io:format("the server sends : ~p~n", [Message]);
        {error, Reason} ->
            io:format("error: ~p~n", [Reason]);
        {msg, FromUserId, Message} ->
            io:format("message received from from ~p: ~p~n", [FromUserId, Message]);
        {broadcast, FromUserId, Message} ->
            io:format("Broadcasted message received from ~p: ~p~n", [FromUserId, Message]);
        {join, UserId} ->
            io:format("Another user ~p joined the chat~n", [UserId]);
        {leave, UserId} ->
            io:format("Another user ~p left the chat~n", [UserId]);
        {users, Users} ->
            io:format("the users currently online are: ~p~n", [Users]);
        ok -> 
            io:format("server sent back ok~n");
        _ ->
            io:format("Unknown message: ~p~n", [ErlangTerm])
    end.
%% @doc loop handing and processing user input. Client to server communication.
-spec input_loop(port(), pid()) -> ok.
input_loop(Socket, OwnerPid) ->
    case io:get_line("> ") of
        eof ->
            gen_tcp:close(Socket), %% close the Socket if user inputs eof
            OwnerPid ! {user_quit, self()},
            ok;
        Line ->
            %% trim and parse user input into erlang term
            case parse_input(string:trim(Line)) of
                quit ->
                    gen_tcp:close(Socket), %close after quit 
                    OwnerPid ! {user_quit, self()},
                    ok;
                ErlangTerm ->
                    %% convert term to binary and send to server 
                    Bin = term_to_binary(ErlangTerm),
                    gen_tcp:send(Socket, Bin),
                    input_loop(Socket, OwnerPid) 
            end
    end.


%%@doc parses inputs from user into erlang terms so that server can handle them!!
-spec parse_input(Line :: string()) -> quit | tuple().
parse_input(Line) ->
    Tokens = string:tokens(Line, " "),
    case process_token_chatpot(Tokens) of
        {error, bad_command} ->
            process_token(Tokens);  
        Term -> Term
    end.

-spec process_token([string()]) -> quit | list_users | unregister | tuple().
process_token(Tokens) -> 
    case Tokens of
        %%user relevant commands for chat server and user communications
        ["register", SomeUser] -> {register, SomeUser};
        ["send", To | Rest] ->
            Msg = lists:flatten(string:join(Rest, " ")),
            {send, To, Msg};
        ["broadcast" | Rest] ->
            Msg = lists:flatten(string:join(Rest, " ")),
            {broadcast, Msg};
        ["users"] -> list_users;
        ["unregister"] -> unregister;
        ["quit"] -> quit;
        _ -> {error, bad_command}
    end.

%%@doc processes commands related to the chatbot FSM.
-spec process_token_chatpot([string()]) -> tuple().
process_token_chatpot(Tokens) ->
     case Tokens of
        ["send", "chatbot", "next_state"] -> {system, "chatbot", next_state};
        ["send", "chatbot", "list_states"] -> {system, "chatbot", list_states};
        ["send", "chatbot", "Bye"] -> {system, "chatbot", bye};
        _ -> {error, bad_command}
    end.
