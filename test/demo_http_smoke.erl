-module(demo_http_smoke).
-export([run/0]).

%% Run manually when loopback networking is permitted:
%% erlc -o _build/default/lib/kademlia/ebin test/demo_http_smoke.erl
%% erl -noshell -pa _build/default/lib/kademlia/ebin -s demo_http_smoke run -s init stop
run() ->
    {ok,_}=application:ensure_all_started(inets),
    spawn(fun() -> kad_demo:start(8791) end),
    timer:sleep(500),
    Url="http://127.0.0.1:8791/api",
    Initial=get_json(Url),
    6=maps:get(<<"alive">>,Initial),
    5=maps:get(<<"replicas">>,Initial),
    First=post(Url,#{action => <<"get">>,id => 19,key => 10}),
    <<"Hello ADCC">>=maps:get(<<"result">>,First),
    Crashed=post(Url,#{action => <<"crash">>,id => 7}),
    5=maps:get(<<"alive">>,Crashed),
    AfterCrash=post(Url,#{action => <<"get">>,id => 19,key => 10}),
    <<"Hello ADCC">>=maps:get(<<"result">>,AfterCrash),
    Joined=post(Url,#{action => <<"join">>}),
    6=maps:get(<<"alive">>,Joined),
    Stored=post(Url,#{action => <<"put">>,key => 12,value => <<"Test interface">>}),
    12=maps:get(<<"key">>,Stored),
    Found=post(Url,#{action => <<"get">>,id => 19,key => 12}),
    <<"Test interface">>=maps:get(<<"result">>,Found),
    Reset=post(Url,#{action => <<"reset">>}),
    6=maps:get(<<"alive">>,Reset),
    5=maps:get(<<"replicas">>,Reset),
    io:format("HTTP interface: GET, FIND_VALUE, crash, JOIN, STORE, reset OK~n"),
    ok.

get_json(Url) ->
    {ok,{{_,200,_},_,Body}}=httpc:request(Url),
    json:decode(list_to_binary(Body)).

post(Url,Map) ->
    Payload=iolist_to_binary(json:encode(Map)),
    {ok,{{_,200,_},_,Body}}=httpc:request(post,{Url,[],"application/json",Payload},[],[]),
    json:decode(list_to_binary(Body)).
