%% ====This module automates testing the chat server======.

-module(chat_test).
-export([run/0]).

-define (SLEEP, 60000).  

%%@doc This is automating the chat server terminal tests. 
-spec run() -> ok. 
run() ->
    {ok,_} = chat:start_link(chat),
    io:format("~p~n", [chat:list_users(chat)]),
    io:format("~p~n", [chat:register(chat, kevin, self())]),
    flush_loop(),
    io:format("~p~n", [chat:send(chat, andrew, kevin, "Good morning, kevin")]),
    io:format("~p~n", [chat:register(chat, elizaveta, self())]),
    flush_loop(),
    io:format("~p~n", [chat:list_users(chat)]),
    io:format("~p~n", [chat:send(chat, kevin, elizaveta, "Hi Elizaveta! What are your plans for this afternoon?A know a great Belgian pub!!")]),
    flush_loop(),
    io:format("~p~n", [chat:send(chat, elizaveta, kevin, "Absolutely, Kev! I love Trappist beers! Shall we get a Westmalle? or Straffe Hendrik?")]),
    flush_loop(),
    io:format("~p~n", [chat:send(chat, kevin, rosaria, "Hey, Rosaria, do you want tag along and bring your boyfriend over for some beers today?")]),
    io:format("~p~n", [chat:register(chat, rosaria, self())]),
    io:format("~p~n", [chat:register(chat, rosaria, self())]),
    flush_loop(),
    io:format("~p~n", [chat:send(chat, kevin, rosaria, "Hey, Rosaria, do you want tag along and bring your boyfriend over for some beers today?")]),
    flush_loop(),
    io:format("~p~n", [chat:broadcast(rosaria, "hey guys! We are definitely up for some solid beer today")]),
    flush_loop(),
    io:format("~p~n", [chat:list_users(chat)]),
    io:format("~p~n", [chat:send(chat, rosaria, kevin, "We'll meet at 18:00 near the station.")]),
    flush_loop(),
    io:format("~p~n", [chat:send(chat, kevin, kevin, "Selfnote: book the table.")]),
    flush_loop(),
    io:format("~p~n", [chat:list_users(chat)]),
    io:format("~p~n", [chat:unregister(chat, elizaveta)]),
    flush_loop(),
    io:format("~p~n", [chat:list_users(chat)]),
    io:format("~p~n", [chat:broadcast(kevin, "See you both there.")]),
    flush_loop(),
    Temp2 = spawn(fun() -> timer:sleep(?SLEEP) end),
    io:format("~p~n", [chat:register(chat, temporary_guest, Temp2)]),
    flush_loop(),
    io:format("~p~n", [chat:list_users(chat)]),
    exit(Temp2, kill),
    flush_loop(),
    io:format("~p~n", [chat:register(chat, elizaveta, self())]),
    flush_loop(),
    io:format("~p~n", [chat:list_users(chat)]),
    io:format("~p~n", [chat:send(chat, unknown_user, kevin, "Ping from an unregistered user")]),
    io:format("~p~n", [chat:stop()]),
    ok.

%%@doc loop that deals with incoming messages from the server; For basic server to client communication.
-spec flush_loop() -> ok.
flush_loop() ->
    receive
        {msg, From, Message} ->
            io:format("Shell got ~p~n", [{msg, From, Message}]),
            flush_loop();
        {broadcast, From, Message} ->
            io:format("Shell got ~p~n", [{broadcast, From, Message}]),
            flush_loop();
        {join, U} ->
            io:format("Shell got ~p~n", [{join, U}]),
            flush_loop();
        {leave, U} ->
            io:format("Shell got ~p~n", [{leave, U}]),
            flush_loop()
    after 50 ->
        ok
    end.
