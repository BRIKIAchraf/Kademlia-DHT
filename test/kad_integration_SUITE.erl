-module(kad_integration_SUITE).
-include_lib("common_test/include/ct.hrl").
-export([all/0, init_per_testcase/2, end_per_testcase/2,
         join_and_lookup/1, republish_after_failure/1]).

all() -> [join_and_lookup, republish_after_failure].
init_per_testcase(_, Config) -> Config.
end_per_testcase(_, Config) -> Config.

join_and_lookup(_) ->
    C=#{k=>5,t=>30,alpha=>2,rpc_timeout=>100},
    {ok,A}=kademlia:join(C#{id=>1}),
    {ok,B}=kademlia:join(C#{id=>3},A),
    {ok,D}=kademlia:join(C#{id=>7},B),
    try
        {ok,3}=kademlia:put(A,4,distributed),
        {ok,distributed}=kademlia:get(D,4),
        {error,not_found}=kademlia:get(B,9)
    after lists:foreach(fun(P) -> exit(P,kill) end,[A,B,D]) end.

republish_after_failure(_) ->
    C=#{k=>4,t=>1,alpha=>2,rpc_timeout=>100},
    {ok,A}=kademlia:join(C#{id=>1}),
    {ok,B}=kademlia:join(C#{id=>3},A),
    {ok,D}=kademlia:join(C#{id=>7},B),
    {ok,F}=kademlia:join(C#{id=>11},D),
    {ok,E}=kademlia:join(C#{id=>15},F),
    try
        {ok,4}=kademlia:put(A,0,restored),
        kademlia:crash(B),
        {ok,Replacement}=kademlia:join(C#{id=>2},A),
        try
            wait_value(Replacement,0,restored,25),
            {ok,restored}=kademlia:get(E,0)
        after exit(Replacement,kill) end
    after lists:foreach(fun(P) -> exit(P,kill) end,[A,B,D,E,F]) end.

wait_value(_,_,_,0) -> ct:fail(republication_timeout);
wait_value(Node,Key,Value,Remaining) ->
    case kademlia:local_value(Node,Key) of
        {ok,Value} -> ok;
        _ -> timer:sleep(100), wait_value(Node,Key,Value,Remaining-1)
    end.
