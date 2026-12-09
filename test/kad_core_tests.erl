-module(kad_core_tests).
-include_lib("eunit/include/eunit.hrl").

distance_test() ->
    ?assertEqual(3,kad_distance:distance(10,9)),
    ?assertEqual(self,kad_distance:bucket(10,10)),
    ?assertEqual(0,kad_distance:bucket(10,11)),
    ?assertEqual(3,kad_distance:bucket(10,2)).

bucket_lru_test() ->
    R0 = kad_routing:new(0,3),
    {ok,R1} = kad_routing:add(R0,{4,self()},1),
    {ok,R2} = kad_routing:add(R1,{5,self()},2),
    {ok,R3} = kad_routing:add(R2,{6,self()},3),
    {full,{4,_,_},_} = kad_routing:add(R3,{7,self()},4),
    {ok,R4} = kad_routing:add(R3,{4,self()},5),
    ?assertEqual([5,6,4],[Id || {Id,_,_} <- maps:get(2,kad_routing:buckets(R4))]),
    R5 = kad_routing:replace(R4,5,{7,self()},6),
    ?assertEqual([6,4,7],[Id || {Id,_,_} <- maps:get(2,kad_routing:buckets(R5))]).

nonce_test() ->
    Parent=self(),
    Pid=spawn(fun() ->
        receive {rpc,N,_,_,_,Reply} -> Parent ! {seen,N}, Reply ! {rpc_reply,N,5,self(),pong} end
    end),
    ?assertMatch({ok,{5,_},pong},kad_rpc:request({5,Pid},2,self(),{ping,2},100)),
    receive {seen,N} -> ?assertEqual(16,byte_size(N)) after 100 -> ?assert(false) end.

join_put_get_failure_test() ->
    C=#{k=>5,t=>1,alpha=>2,rpc_timeout=>100},
    {ok,A}=kademlia:join(C#{id=>1}),
    Nodes=lists:foldl(fun(Id,Acc) ->
        {ok,N}=kademlia:join(C#{id=>Id},hd(Acc)), [N|Acc]
    end,[A],[3,7,11,15,19]),
    try
        ?assertEqual({ok,5},kademlia:put(A,10,hello)),
        Query=hd(Nodes),
        ?assertEqual({ok,hello},kademlia:get(Query,10)),
        Ranked=kad_distance:closest([kademlia:contact(N) || N <- Nodes],10,5),
        [Survivor|Failed]=Ranked,
        lists:foreach(fun({_,N}) -> kademlia:crash(N) end,Failed),
        ?assertEqual({ok,hello},kademlia:get(Query,10)),
        ?assertMatch({ok,hello},kademlia:local_value(element(2,Survivor),10))
    after
        lists:foreach(fun(P) -> kademlia:crash(P) end,Nodes)
    end.
