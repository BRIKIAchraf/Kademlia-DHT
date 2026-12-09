-module(bench_failure).
-export([run/0]).

run() ->
    ok=filelib:ensure_dir("results/failure.csv"),
    {ok,F}=file:open("results/failure.csv",[write]),
    io:format(F,"failed_replicas,replica_target,successes,trials,lookup_mean_us~n",[]),
    lists:foreach(fun(N) -> scenario(F,N) end,[1,2,4]),
    file:close(F),
    restoration().

scenario(F,Failures) ->
    C=#{k=>5,t=>60,alpha=>2,rpc_timeout=>100},
    {ok,A}=kademlia:join(C#{id=>1}),
    Nodes=lists:foldl(fun(Id,Acc) ->
        {ok,N}=kademlia:join(C#{id=>Id},hd(Acc)),[N|Acc]
    end,[A],[3,7,11,15,19]),
    try
        {ok,5}=kademlia:put(A,10,hello),
        Ranked=kad_distance:closest([kademlia:contact(P) || P <- Nodes],10,5),
        ToCrash=lists:sublist(lists:reverse(Ranked),Failures),
        lists:foreach(fun({_,P}) -> exit(P,kill) end,ToCrash),
        Query=hd(Nodes),
        Samples=[timer:tc(kademlia,get,[Query,10]) || _ <- lists:seq(1,10)],
        Success=length([ok || {_,{ok,hello}} <- Samples]),
        Mean=lists:sum([Us || {Us,_} <- Samples])/length(Samples),
        io:format(F,"~B,5,~B,10,~.1f~n",[Failures,Success,Mean]),
        io:format("~B/5 failed: ~B/10 found, ~.1f us~n",[Failures,Success,Mean])
    after lists:foreach(fun(P) -> exit(P,kill) end,Nodes) end.

restoration() ->
    C=#{k=>4,t=>1,alpha=>2,rpc_timeout=>100},
    {ok,A}=kademlia:join(C#{id=>1}),
    {ok,B}=kademlia:join(C#{id=>3},A),
    {ok,D}=kademlia:join(C#{id=>7},B),
    {ok,E}=kademlia:join(C#{id=>11},D),
    try
        {ok,4}=kademlia:put(A,0,restored),
        exit(B,kill),
        {ok,Replacement}=kademlia:join(C#{id=>2},A),
        try
            Start=erlang:monotonic_time(microsecond),
            Status=wait(Replacement,0,restored,40),
            Elapsed=erlang:monotonic_time(microsecond)-Start,
            {ok,F}=file:open("results/republication.csv",[write]),
            io:format(F,"replica_target,failed_replicas,restored,restore_time_us~n4,1,~p,~B~n",[Status,Elapsed]),
            file:close(F),
            io:format("republication restored=~p after ~B us~n",[Status,Elapsed])
        after exit(Replacement,kill) end
    after lists:foreach(fun(P) -> exit(P,kill) end,[A,B,D,E]) end.

wait(_,_,_,0) -> false;
wait(Node,Key,Value,Remaining) ->
    case kademlia:local_value(Node,Key) of
        {ok,Value} -> true;
        _ -> timer:sleep(50), wait(Node,Key,Value,Remaining-1)
    end.
