-module(bench).
-export([run/0, run/2]).

run() -> run([10,50,100,250,500,1000], "results/lookup.csv").

run(Sizes, File) ->
    ok=filelib:ensure_dir(File),
    {ok,F}=file:open(File,[write]),
    io:format(F,"nodes,join_mean_us,lookup_mean_us,lookup_p95_us,successes,trials,memory_bytes~n",[]),
    lists:foreach(fun(N) -> row(N,F) end,Sizes),
    file:close(F), ok.

row(N,F) ->
    Config=#{k=>20,t=>600,alpha=>3,rpc_timeout=>100},
    {Nodes,JoinTimes}=build(N,Config),
    try
        [Origin|_]=Nodes,
        Key=123456,
        {ok,_}=kademlia:put(Origin,Key,benchmark_value),
        Trials=min(20,N),
        Samples=[begin
            Peer=lists:nth(1 + (I*17 rem N),Nodes),
            {Us,Result}=timer:tc(kademlia,get,[Peer,Key]),
            {Us,Result}
        end || I <- lists:seq(0,Trials-1)],
        Times=lists:sort([Us || {Us,_} <- Samples]),
        Success=length([ok || {_,{ok,benchmark_value}} <- Samples]),
        Memory=lists:sum([case process_info(P,memory) of {memory,B} -> B; _ -> 0 end || P <- Nodes]),
        JoinAvg=lists:sum(JoinTimes)/length(JoinTimes),
        LookupAvg=lists:sum(Times)/length(Times),
        P95=lists:nth(max(1,ceil(0.95*length(Times))),Times),
        io:format(F,"~B,~.1f,~.1f,~B,~B,~B,~B~n",[N,JoinAvg,LookupAvg,P95,Success,Trials,Memory]),
        io:format("~B nodes: join ~.1f us, lookup ~.1f us, ~B/~B found~n",[N,JoinAvg,LookupAvg,Success,Trials])
    after lists:foreach(fun(P) -> exit(P,kill) end,Nodes) end.

build(N,Config) ->
    {Us,{ok,First}}=timer:tc(kademlia,join,[Config]),
    build(N-1,Config,[First],[Us]).

build(0,_,Nodes,Times) -> {Nodes,Times};
build(N,Config,Nodes,Times) ->
    Bootstrap=hd(Nodes),
    {Us,{ok,Next}}=timer:tc(kademlia,join,[Config,Bootstrap]),
    build(N-1,Config,[Next|Nodes],[Us|Times]).
