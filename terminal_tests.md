--- chat.erl -----

Actual Tests:

PART 1 CHAT server tests:

c(chat).
chat:start_link(chat).
chat:list_users(chat).
chat:register(chat, juan, self()).
flush().
chat:send(chat, andrew, juan, "Good morning, juan").
chat:register(chat, elizaveta, self()).
flush().
chat:list_users(chat).
chat:send(chat, juan, elizaveta, "Hi Elizaveta! What are your plans for this afternoon?A know a great Belgian pub!!").
flush().
chat:send(chat, elizaveta, juan, "Absolutely, Kev! I love Trappist beers! Shall we get a Westmalle? or Straffe Hendrik?").
flush().
chat:send(chat, juan, rosaria, "Hey, Rosaria, do you want tag along and bring your boyfriend over for some beers today?").
chat:register(chat, rosaria, self()).
chat:register(chat, rosaria, self()).
flush().
chat:send(chat, juan, rosaria, "Hey, Rosaria, do you want tag along and bring your boyfriend over for some beers today?").
flush().
chat:broadcast(rosaria, "hey guys! We are definitely up for some solid beer today").
flush().
chat:list_users(chat).
chat:send(chat, rosaria, juan, "We'll meet at 18:00 near the station.").
flush().
chat:send(chat, juan, juan, "Selfnote: book the table.").
flush().
chat:list_users(chat).
chat:unregister(chat, elizaveta).
flush().
chat:list_users(chat).
chat:broadcast(juan, "See you both there.").
flush().
Temp2 = spawn(fun() -> timer:sleep(60000) end).
chat:register(chat, temporary_guest, Temp2).
flush().
chat:list_users(chat).
exit(Temp2, kill).
flush().
chat:register(chat, elizaveta, self()).
flush().
chat:list_users(chat).
chat:send(chat, unknown_user, juan, "Ping from an unregistered user").
chat:stop().

====================================
PART 2: Networking Tests: 

--- networking tests -----

%% Server node ---------
1> c(chat).
2> c(listener_tcp).
3> c(client_tcp).
4> chat:start_link(chat).
5> listener_tcp:start_link(5091).

%% ------ juan node %%--------
1> c(client_tcp).
2> client_tcp:start({127,0,0,1}, 5091).
> register juan
> send elizaveta hey elizaveta, pub after work?
> send elizaveta hey elizaveta, pub after work?
> send elizaveta oh boy! love these Belgian beers!
> users
> broadcast see you at 6 pm?
> send rosaria we are going for beers tonight. wanna join?
> users
> broadcast are yo
> broadcast are you there elizaveta?
> unregister
> users
> quit

------%% Elizaveta node--------------
1> c(client_tcp).
2> client_tcp:start({127,0,0,1}, 5091).
> register elizaveta
> send juan sounds good, westmalle?
> users
> unregister
> users
> unregister

%% Rosaria node

c(client_tcp).
client_tcp:start({127,0,0,1}, 5091).
> register rosaria
> broadcast what are you talking about Kev?
> send juan and bringing my boyfriend:)
> send elizaveta did you leave?
> users
> unregister

%% Attack terminal (attacking server)

1> RunAttackTests =
..   fun(Host, Port) ->
..       {ok, Server} = gen_tcp:connect(Host, Port, [{packet,4}, binary, {active,false}]),
..       Send = fun(Bts) ->
..                  ok = gen_tcp:send(Server, Bts),
..                  case gen_tcp:recv(Server, 0, 2000) of
..                      {ok, _Bin} -> ok;
..                      {error, _} -> ok
..                  end
..              end,
..       Send(<<"garbage">>),
..       Send(term_to_binary({drop, database, now})),
..       Send(term_to_binary({register})),
..       Send(term_to_binary(self())),
..       Send(term_to_binary({register, attacker})),
..       gen_tcp:close(Server),
..       ok
..   end.
2> RunAttackTests({127,0,0,1}, 5091).

==============================

Part 3: 

---------- Testing Supervision ----------

-- Initial Tests checking that networking works fine with supervision!! 


On Server NODE: 

1. start the supervision tree on the server node:

c(chat), c(client_connection), c(listener_tcp), c(client_sup), c(chat_sup), c(client_tcp).
chat_sup:start_link(8080).
supervisor:which_children(chat_sup).

2. inspect client_sup (both before and after clients connect)

client_sup:count_children().
client_sup:which_children().
client_sup:count_children().
client_sup:which_children().
supervisor:which_children(chat_sup).

3. kill listener_tcp & verify restart udner client_sup:

Ch = supervisor:which_children(chat_sup),
{listener_tcp, LPid, worker, _} = lists:keyfind(listener_tcp, 1, Ch),
exit(LPid, kill),
timer:sleep(200),
supervisor:which_children(chat_sup).

4. Testing (rest_for_one): kill chat and check cascading restarts. 

exit(whereis(chat), kill),
timer:sleep(300),
supervisor:which_children(chat_sup).

Testing simple_one_for_one: kill client_sup. 

D = supervisor:which_children(chat_sup),
{client_sup, Sup1, supervisor, _} = lists:keyfind(client_sup, 1, D),
exit(Sup1, kill),
timer:sleep(1500),
Dx2 = supervisor:which_children(chat_sup),
{client_sup, Sup2, supervisor, _} = lists:keyfind(client_sup, 1, Dx2),
exit(Sup2, kill),
timer:sleep(1500),
supervisor:which_children(chat_sup).

=====CLIENTS CONNECT HERE=====:

On node 1 client 1 (Yoonjung):

c(client_tcp),
client_tcp:start({127,0,0,1}, 8080).
register yoonjung
users
send juan "morning, Kev. How are you?"
broadcast "same old same old, Miri."
broadcast "we are alive after listener crash. Thanks to supervision strategy."
register yoonjung
users
client_tcp:start({127,0,0,1}, 8080).

6. On node 2 (client 2 juan)

c(client_tcp),
client_tcp:start({127,0,0,1}, 8080).
register juan
send yoonjung "beautiful day here in Busan."
users

7. Node 3 (3rd client Miriam)

c(client_tcp),
client_tcp:start({127,0,0,1}, 8080).
register miriam
users
broadcast "Hello folks. How's life in South Korea? Long time."

==============================

Part 3 B: 

--- Structured Supervision Tests -----

%% Test 1: start supervisor tree; expect chat_sup running with 3 children: chat (worker), client_sup (supervisor), listener_tcp (worker)
c(chat), c(client_connection), c(listener_tcp), c(client_sup), c(chat_sup), c(client_tcp).
chat_sup:start_link(8080).
supervisor:which_children(chat_sup).

%% Test 2: client A session (juan); we shall expect register ok and users lists ["juan"]
c(client_tcp).
client_tcp:start({127,0,0,1}, 8080).
register juan
users

%% Test 3: client B session (client: yoonjung); we also expect register ok and users_lists ["juan","yoonjung"]
c(client_tcp).
client_tcp:start({127,0,0,1}, 8080).
register yoonjung
users

%% Test 4: crash client_sup! rest for one strategy kicks in. It restarts client_sup and listener_tcp (with new PIDs), chat, though, doesn't go down.
Dx = supervisor:which_children(chat_sup),
{client_sup, SupPid, supervisor, _} = lists:keyfind(client_sup, 1, Dx),
exit(SupPid, kill),
timer:sleep(300),
supervisor:which_children(chat_sup).

%% Test 5: We now verify that reconnect is indeed needed for client juan; with old socket dead, upon restart re-register works with  users command showing ["juan"]

users
client_tcp:start({127,0,0,1}, 8080).
register juan
users

%%% Test 6: vWe now verify that reconnect is indeed needed for client yoonjung; with old socket dead, upon restart re-register works with  users command showing both of them ["juan", "yoonjung"]
users
client_tcp:start({127,0,0,1}, 8080).
register yoonjung
users


%% Test 7: now we crash client_sup again and we shall expect it to keep restarting within intensity/period limits set with supervision tree remaining healthy

Dx1 = supervisor:which_children(chat_sup),
{client_sup, Sup1, supervisor, _} = lists:keyfind(client_sup, 1, Dx1),
exit(Sup1, kill),
timer:sleep(1500),
Dx2 = supervisor:which_children(chat_sup),
{client_sup, Sup2, supervisor, _} = lists:keyfind(client_sup, 1, Dx2),
exit(Sup2, kill),
timer:sleep(1500),
supervisor:which_children(chat_sup).

==================
Part 4: 

FSM TESTS:

On server:

c(chat), c(client_connection), c(client_sup), c(listener_tcp), c(chat_sup), c(chat_bot),
chat_sup:start_link(8080), chat_bot:start_link().

Yoonjung Remote Client:

c(client_tcp).
client_tcp:start({127,0,0,1}, 8080).
register yoonjung
users 
send chatbot Hi
send chatbot next_state
send chatbot "Tell me a joke"
send chatbot help
send chatbot time


Miriam Remote Client (she attempts to communicate with bot but she shall not succeed because the bot is already engaged with Younjung):

c(client_tcp).
client_tcp:start({127,0,0,1}, 8080).
register miriam
send chatbot Hi 
users


%% Client A (Younjung again)
%% Younjung issues system queries and one unknown text
send chatbot list_states
send chatbot next_state
send chatbot "Life was good pre-bots" %% this is an unknown text
send chatbot Bye

%% Client B (back to Miriam now) as Yoonjung has left, Miriam can now speak to the bot

send chatbot Hi
send chatbot time
send yoonjung hey ya mate
send chatbot help
send chatbot guten morgen %% this shall trigger a transition as it is an unknown message 

================
