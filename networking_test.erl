%%==terminal test automation for chat server over TCP===

-module(networking_test).
-export([run/1]).

%% automates the terminal tests I have run for chat server. 
-spec run(Port :: inet:port_number()) -> ok.
run(Port) ->
    {ok,_} = chat:start_link(chat),
    {ok,_} = listener_tcp:start_link(Port),
    {ok,S1} = gen_tcp:connect("localhost", Port, [{packet,4},binary,{active,false}]),
    {ok,S2} = gen_tcp:connect("localhost", Port, [{packet,4},binary,{active,false}]),

    send(S1, {register, "juan"}),
    print(recv(S1)),
    send(S1, {send, "elizaveta", "hey eliza, pub after work?"}),
    print(recv(S1)),

    send(S2, {register, "elizaveta"}),
    print(recv(S2)),
    print(recv(S1)),

    send(S1, {send, "elizaveta", "hey elizaveta, Belgian beers after work?"}),
    print(recv(S1)),
    print(recv(S2)),

    send(S2, {send, "juan", "sounds good, westmalle?"}),
    print(recv(S2)),
    print(recv(S1)),

    send(S1, list_users),
    print(recv(S1)),

    {ok,S3} = gen_tcp:connect("localhost", Port, [{packet,4},binary,{active,false}]),
    send(S3, {register, "rosaria"}),
    print(recv(S3)),
    print(recv(S1)),
    print(recv(S2)),

    send(S1, {broadcast, "see you at 6 pm?"}),
    print(recv(S1)),
    print(recv(S2)),
    print(recv(S3)),

    send(S1, {send, "rosaria", "we are going for beers tonight. Wanna join?"}),
    print(recv(S1)),
    print(recv(S3)),

    send(S3, {send, "juan", "and bringing my boyfriend:)"}),
    print(recv(S3)),
    print(recv(S1)),

    send(S2, unregister),
    print(recv(S2)),
    print(recv(S1)),
    print(recv(S3)),

    send(S1, list_users),
    print(recv(S1)),

    send(S1, {broadcast, "are you there elizaveta?"}),
    print(recv(S1)),
    print(recv(S3)),

    send(S1, {broascast, "typo shall be rejected"}),
    print(recv(S1)),

    {ok,SA} = gen_tcp:connect("localhost", Port, [{packet,4},binary,{active,false}]),
    gen_tcp:send(SA, <<"garbage">>),
    print(recv(SA)),
    gen_tcp:send(SA, term_to_binary({drop, db, now})),
    print(recv(SA)),
    gen_tcp:send(SA, term_to_binary({register})),
    print(recv(SA)),
    gen_tcp:send(SA, term_to_binary(self())),
    print(recv(SA)),
    gen_tcp:send(SA, term_to_binary({register, attacker})),
    print(recv(SA)),
    gen_tcp:close(SA),

    {ok,S4} = gen_tcp:connect("localhost", Port, [{packet,4},binary,{active,false}]),
    send(S4, {register, "juan"}),
    print(recv(S4)),

    send(S3, {send, "juan", "message to the new juan socket"}),
    print(recv(S3)),
    print(recv(S4)),

    send(S4, {send, "juan", "self note: book the table at the Belgian bar!"}),
    print(recv(S4)),
    print(recv(S4)),

    send(S3, list_users),
    print(recv(S3)),

    gen_tcp:close(S3),
    print(recv(S4)),

    send(S4, list_users),
    print(recv(S4)),

    {ok,S5} = gen_tcp:connect("localhost", Port, [{packet,4},binary,{active,false}]),
    send(S5, {register, "temporary_guest"}),
    print(recv(S5)),
    print(recv(S4)),

    send(S4, {broadcast, "welcome aboard"}),
    print(recv(S4)),
    print(recv(S5)),

    gen_tcp:close(S5),
    print(recv(S4)),

    send(S4, list_users),
    print(recv(S4)),

    gen_tcp:close(S1),
    gen_tcp:close(S2),
    gen_tcp:close(S4),
    ok.

%% helper functions to assist with: sending and recving terms over TCP sockets as well as printin them in terminal
-spec send(Sock :: port(), Term :: term()) -> ok.
send(Sock, Term) ->
    gen_tcp:send(Sock, term_to_binary(Term)).

-spec recv(Sock :: port()) -> term() | timeout.
recv(Sock) ->
    case gen_tcp:recv(Sock, 0, 2000) of
        {ok, Bin} -> catch binary_to_term(Bin);
        {error, timeout} -> timeout
    end.

-spec print(term() | timeout) -> ok.
print(Term) ->
    case Term of
        ok -> io:format("server sent back ok~n");
        {ok, Msg} -> io:format("the server sends : ~p~n", [Msg]);
        {error, Reason} -> io:format("error: ~p~n", [Reason]);
        {msg, From, M} -> io:format("message received from from ~p: ~p~n", [From, M]);
        {broadcast, From, M} -> io:format("Broadcasted message received from ~p: ~p~n", [From, M]);
        {join, U} -> io:format("Another user ~p joined the chat~n", [U]);
        {leave, U} -> io:format("Another user ~p left the chat~n", [U]);
        {users, Users} -> io:format("the users currently online are: ~p~n", [Users]);
        timeout -> io:format("reply: (timeout)~n", []);
        Other -> io:format("Unknown message: ~p~n", [Other])
    end.
