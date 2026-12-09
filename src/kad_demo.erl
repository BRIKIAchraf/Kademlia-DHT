-module(kad_demo).
-export([start/0, start/1]).

%% A loopback-only demonstration server. The DHT remains independent of HTTP.
start() -> start(8787).

start(Port) when is_integer(Port), Port > 0, Port < 65536 ->
    {ok,_} = application:ensure_all_started(crypto),
    Manager = spawn(fun() -> manager(sample()) end),
    register(kad_demo_manager, Manager),
    {ok,Listen} = gen_tcp:listen(Port,[binary,{packet,http},{active,false},
                                        {reuseaddr,true},{ip,{127,0,0,1}}]),
    io:format("Kademlia demo: http://127.0.0.1:~B/~n",[Port]),
    accept_loop(Listen).

accept_loop(Listen) ->
    case gen_tcp:accept(Listen) of
        {ok,Socket} ->
            Handler = spawn(fun() -> receive {socket,S} -> handle(S) end end),
            ok = gen_tcp:controlling_process(Socket,Handler),
            Handler ! {socket,Socket},
            accept_loop(Listen);
        {error,closed} -> ok;
        {error,_} -> accept_loop(Listen)
    end.

handle(Socket) ->
    try
        case gen_tcp:recv(Socket,0,5000) of
            {ok,{http_request,Method,{abs_path,Path},_}} ->
                ok = inet:setopts(Socket,[{packet,httph}]),
                Length = headers(Socket,0),
                ok = inet:setopts(Socket,[{packet,raw}]),
                Body = case Length of 0 -> <<>>; _ -> {ok,B} = gen_tcp:recv(Socket,Length,5000), B end,
                route(Socket,Method,Path,Body);
            _ -> reply(Socket,400,"text/plain; charset=utf-8",<<"Bad request">>)
        end
    catch Class:Reason:Stack ->
        io:format("HTTP error ~p:~p ~p~n",[Class,Reason,Stack]),
        reply(Socket,500,"text/plain; charset=utf-8",<<"Server error">>)
    after gen_tcp:close(Socket) end.

headers(Socket,Length) ->
    case gen_tcp:recv(Socket,0,5000) of
        {ok,http_eoh} -> Length;
        {ok,{http_header,_,Name,_,Value}} ->
            Lower = string:lowercase(to_list(Name)),
            Next = case Lower of "content-length" -> list_to_integer(to_list(Value)); _ -> Length end,
            headers(Socket,Next);
        _ -> Length
    end.

to_list(A) when is_atom(A) -> atom_to_list(A);
to_list(B) when is_binary(B) -> binary_to_list(B);
to_list(L) when is_list(L) -> L.

route(Socket,'GET',"/",_) -> html(Socket);
route(Socket,'GET',"/index.html",_) -> html(Socket);
route(Socket,'GET',"/api",_) -> json_reply(Socket,command(#{<<"action">> => <<"state">>}));
route(Socket,'POST',"/api",Body) ->
    try json_reply(Socket,command(json:decode(Body)))
    catch _:_ -> json_reply(Socket,#{error => utf8("Requête JSON invalide")}) end;
route(Socket,_,_,_) -> reply(Socket,404,"text/plain; charset=utf-8",<<"Not found">>).

html(Socket) ->
    Path = filename:join(code:priv_dir(kademlia),"index.html"),
    case file:read_file(Path) of
        {ok,Content} -> reply(Socket,200,"text/html; charset=utf-8",Content);
        _ -> reply(Socket,500,"text/plain; charset=utf-8",<<"Interface missing">>)
    end.

json_reply(Socket,Data) ->
    reply(Socket,200,"application/json; charset=utf-8",iolist_to_binary(json:encode(Data))).

reply(Socket,Code,Type,Body) ->
    Status = case Code of 200 -> "OK"; 400 -> "Bad Request"; 404 -> "Not Found";
                          _ -> "Internal Server Error" end,
    gen_tcp:send(Socket,["HTTP/1.1 ",integer_to_list(Code)," ",Status,"\r\n",
                         "Content-Type: ",Type,"\r\n",
                         "Content-Length: ",integer_to_list(byte_size(Body)),"\r\n",
                         "Cache-Control: no-store\r\nConnection: close\r\n\r\n",Body]).

command(Request) ->
    Ref = make_ref(),
    kad_demo_manager ! {command,self(),Ref,Request},
    receive {Ref,Result} -> Result after 10000 -> #{error => utf8("Délai dépassé")} end.

manager(State) ->
    receive
        {command,From,Ref,Req} ->
            {Next,Result} = action(Req,State),
            From ! {Ref,Result},
            manager(Next)
    end.

sample() ->
    C = #{k => 5,t => 3,alpha => 2,rpc_timeout => 250},
    {ok,First} = kademlia:join(C#{id => 1}),
    Nodes = lists:foldl(fun(Id,Acc) ->
        {ok,N} = kademlia:join(C#{id => Id},element(2,lists:last(Acc))),
        Acc ++ [{Id,N}]
    end,[{1,First}],[3,7,11,15,19]),
    {ok,5} = kademlia:put(First,10,<<"Hello ADCC">>),
    #{config => C,nodes => Nodes,key => 10,
      notice => utf8("Réseau prêt : 6 nœuds, 5 réplicas de la clé 10."),
      result => <<"Hello ADCC">>}.

action(Req,S) when is_map(Req) ->
    case maps:get(<<"action">>,Req,<<"state">>) of
        <<"state">> -> {S,snapshot(S)};
        <<"reset">> ->
            lists:foreach(fun({_,Pid}) -> exit(Pid,kill) end,maps:get(nodes,S)),
            Next=sample(), {Next,snapshot(Next)};
        <<"join">> ->
            C=maps:get(config,S),
            Live=alive(maps:get(nodes,S)),
            Used=maps:get(nodes,S),
            Free=[I || I <- lists:seq(0,(1 bsl maps:get(k,C))-1),
                       not lists:keymember(I,1,Used)],
            Result=case {Free,Live} of
                {[],_} -> {error,id_space_full};
                {[NewId|_],[]} -> kademlia:join(C#{id => NewId});
                {[NewId|_],_} -> kademlia:join(C#{id => NewId},element(2,lists:last(Live)))
            end,
            case Result of
                {ok,Pid} ->
                    {Id,_}=kademlia:contact(Pid),
                    Next=S#{nodes := maps:get(nodes,S)++[{Id,Pid}],
                            notice := fmt("Nœud ~B ajouté au réseau.",[Id])},
                    {Next,snapshot(Next)};
                Error -> {S,snapshot(S#{notice := fmt("JOIN : ~p",[Error])})}
            end;
        <<"put">> ->
            Key=maps:get(<<"key">>,Req,-1),
            Value=maps:get(<<"value">>,Req,<<>>),
            case {valid_key(Key,S),is_binary(Value),alive(maps:get(nodes,S))} of
                {true,true,[{_,Pid}|_]} ->
                    Res=kademlia:put(Pid,Key,Value),
                    Next=S#{key := Key,notice := fmt("STORE clé ~B : ~p confirmations.",[Key,Res]),
                            result := Value},
                    {Next,snapshot(Next)};
                _ -> {S,snapshot(S#{notice := utf8("Clé, valeur ou réseau invalide.")})}
            end;
        <<"get">> ->
            Key=maps:get(<<"key">>,Req,-1),
            Id=maps:get(<<"id">>,Req,-1),
            case {valid_key(Key,S),lists:keyfind(Id,1,alive(maps:get(nodes,S)))} of
                {true,{Id,Pid}} ->
                    Res=kademlia:get(Pid,Key),
                    Notice=case Res of
                        {ok,V} -> fmt("FIND_VALUE depuis ~B : ~ts",[Id,V]);
                        _ -> fmt("FIND_VALUE depuis ~B : ~p",[Id,Res])
                    end,
                    Next=S#{key := Key,notice := Notice,
                            result := case Res of {ok,V2} -> V2; _ -> <<>> end},
                    {Next,snapshot(Next)};
                _ -> {S,snapshot(S#{notice := utf8("Choisissez un nœud actif et une clé valide.")})}
            end;
        <<"crash">> ->
            Id=maps:get(<<"id">>,Req,-1),
            case lists:keyfind(Id,1,alive(maps:get(nodes,S))) of
                {Id,Pid} ->
                    kademlia:crash(Pid),
                    Next=S#{notice := fmt("Nœud ~B arrêté brutalement.",[Id])},
                    {Next,snapshot(Next)};
                false -> {S,snapshot(S#{notice := utf8("Nœud déjà arrêté ou inconnu.")})}
            end;
        _ -> {S,snapshot(S#{notice := <<"Action inconnue.">>})}
    end;
action(_,S) -> {S,snapshot(S#{notice := utf8("Requête invalide.")})}.

valid_key(K,S) -> kad_config:valid_key(K,maps:get(config,S)).
alive(Nodes) -> [{Id,Pid} || {Id,Pid} <- Nodes, is_process_alive(Pid)].
fmt(Format,Args) -> unicode:characters_to_binary(io_lib:format(Format,Args)).
utf8(Text) -> unicode:characters_to_binary(Text).

snapshot(S) ->
    Key=maps:get(key,S),
    Rows=[node_row(Id,Pid,Key) || {Id,Pid} <- maps:get(nodes,S)],
    #{config => maps:get(config,S),key => Key,notice => maps:get(notice,S),
      result => maps:get(result,S),nodes => Rows,
      alive => length([ok || #{alive := true} <- Rows]),
      replicas => length([ok || #{replica := true} <- Rows])}.

node_row(Id,Pid,Key) ->
    case is_process_alive(Pid) of
        true ->
            Table=kademlia:routing_table(Pid),
            Buckets=[#{bucket => Index,contacts => [ContactId || {ContactId,_,_} <- Entries]}
                     || {Index,Entries} <- lists:sort(maps:to_list(Table))],
            #{id => Id,alive => true,
              replica => case kademlia:local_value(Pid,Key) of {ok,_} -> true; _ -> false end,
              contacts => lists:sum([length(maps:get(contacts,B)) || B <- Buckets]),
              buckets => Buckets};
        false -> #{id => Id,alive => false,replica => false,contacts => 0,buckets => []}
    end.
