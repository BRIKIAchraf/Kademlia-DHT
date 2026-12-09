-module(kad_node).
-behaviour(gen_server).
-export([start_link/2, contact/1, seeds/1, local_value/2, owned_keys/1]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

start_link(Config, Id) -> gen_server:start(?MODULE, {Config,Id}, []).
contact(Pid) -> gen_server:call(Pid, contact).
seeds(Pid) -> gen_server:call(Pid, seeds).
local_value(Pid, Key) -> gen_server:call(Pid, {local_value,Key}).
owned_keys(Pid) -> gen_server:call(Pid, owned_keys).

init({Config,Id}) ->
    erlang:send_after(maps:get(t,Config)*1000, self(), republish),
    {ok,#{id => Id, config => Config, routing => kad_routing:new(Id,maps:get(k,Config)),
          storage => #{}, owned => #{}}}.

handle_call(contact, _, S) -> {reply,{maps:get(id,S),self()},S};
handle_call(config, _, S) -> {reply,maps:get(config,S),S};
handle_call(seeds, _, S) -> {reply,kad_routing:contacts(maps:get(routing,S)),S};
handle_call(routing_table, _, S) -> {reply,kad_routing:buckets(maps:get(routing,S)),S};
handle_call({local_value,Key}, _, S) ->
    {reply,maps:find(Key,maps:get(storage,S)),S};
handle_call(owned_keys, _, S) -> {reply,maps:keys(maps:get(owned,S)),S};
handle_call({put,Key,Value}, From, S) ->
    S1 = S#{storage := (maps:get(storage,S))#{Key => Value},
            owned := (maps:get(owned,S))#{Key => Value}},
    worker(From, S1, fun(Id,Node,Seeds,Config) ->
        replicate(Id,Node,Seeds,Config,Key,Value)
    end),
    {noreply,S1};
handle_call({get,Key}, From, S) ->
    case maps:find(Key,maps:get(storage,S)) of
        {ok,Value} -> {reply,{ok,Value},S};
        error ->
            worker(From, S, fun(Id,Node,Seeds,Config) ->
                kad_lookup:value(Node,Id,Key,Seeds,Config)
            end),
            {noreply,S}
    end;
handle_call(_, _, S) -> {reply,{error,bad_request},S}.

worker(From, S, Fun) ->
    Node = self(), Id = maps:get(id,S),
    Seeds = kad_routing:contacts(maps:get(routing,S)),
    Config = maps:get(config,S),
    spawn(fun() -> gen_server:reply(From, Fun(Id,Node,Seeds,Config)) end).

handle_cast({learn,Contact}, S) -> {noreply,learn(Contact,S)};
handle_cast({forget,Id}, S) ->
    {noreply,S#{routing := kad_routing:remove(maps:get(routing,S),Id)}};
handle_cast(_, S) -> {noreply,S}.

handle_info({rpc,Nonce,SenderId,SenderPid,Payload,ReplyPid}, S) ->
    S1 = learn({SenderId,SenderPid},S),
    Id = maps:get(id,S1),
    {Result,S2} = case Payload of
        {ping,_} -> {pong,S1};
        {find_node,Target} ->
            Contacts = [{Id,self()}|kad_routing:contacts(maps:get(routing,S1))],
            {{nodes,kad_distance:closest(Contacts,Target,maps:get(k,maps:get(config,S1)))},S1};
        {find_value,Key} ->
            case maps:find(Key,maps:get(storage,S1)) of
                {ok,Value} -> {{value,Value},S1};
                error ->
                    Contacts = [{Id,self()}|kad_routing:contacts(maps:get(routing,S1))],
                    {{nodes,kad_distance:closest(Contacts,Key,maps:get(k,maps:get(config,S1)))},S1}
            end;
        {store,Key,Value} ->
            case kad_config:valid_key(Key,maps:get(config,S1)) of
                true -> {stored,S1#{storage := (maps:get(storage,S1))#{Key => Value}}};
                false -> {{error,bad_key},S1}
            end;
        _ -> {{error,bad_rpc},S1}
    end,
    ReplyPid ! {rpc_reply,Nonce,Id,self(),Result},
    {noreply,S2};
handle_info({bucket_probe,_,_,alive}, S) ->
    {noreply,S};
handle_info({bucket_probe,OldId,New,dead}, S) ->
    R = kad_routing:replace(maps:get(routing,S),OldId,New,erlang:monotonic_time(millisecond)),
    {noreply,S#{routing := R}};
handle_info(republish, S) ->
    Node=self(), Id=maps:get(id,S), Config=maps:get(config,S),
    Seeds=kad_routing:contacts(maps:get(routing,S)),
    Owned=maps:to_list(maps:get(owned,S)),
    spawn(fun() -> lists:foreach(fun({K,V}) -> replicate(Id,Node,Seeds,Config,K,V) end, Owned) end),
    erlang:send_after(maps:get(t,Config)*1000, self(), republish),
    {noreply,S};
handle_info(_, S) -> {noreply,S}.

learn({Id,Pid}, S = #{id := Own, routing := R, config := Config}) when
        is_integer(Id), is_pid(Pid), Id =/= Own ->
    Now = erlang:monotonic_time(millisecond),
    case kad_routing:add(R,{Id,Pid},Now) of
        {ok,R1} -> S#{routing := R1};
        {full,{OldId,OldPid,_},_} ->
            Parent=self(),
            spawn(fun() ->
                Reply = kad_rpc:request({OldId,OldPid},Own,Parent,{ping,Own},maps:get(rpc_timeout,Config)),
                Status = case Reply of {ok,_,pong} -> alive; _ -> dead end,
                Parent ! {bucket_probe,OldId,{Id,Pid},Status}
            end),
            S
    end;
learn(_, S) -> S.

replicate(Id,Node,Seeds,Config,Key,Value) ->
    {ok,Contacts} = kad_lookup:nodes(Node,Id,Key,Seeds,Config),
    Needed=maps:get(k,Config),
    Sorted=kad_distance:closest(Contacts,Key,length(Contacts)),
    replicate_contacts(Sorted,Id,Node,Key,Value,Needed,0,Config).

replicate_contacts(_,_,_,_,_,Needed,Acks,_) when Acks >= Needed -> {ok,Acks};
replicate_contacts([],_,_,_,_,_,Acks,_) -> {ok,Acks};
replicate_contacts([{Id,Node}|Rest],Id,Node,Key,Value,Needed,Acks,Config) ->
    replicate_contacts(Rest,Id,Node,Key,Value,Needed,Acks+1,Config);
replicate_contacts([Contact|Rest],Id,Node,Key,Value,Needed,Acks,Config) ->
    R = kad_rpc:request(Contact,Id,Node,{store,Key,Value},maps:get(rpc_timeout,Config)),
    case R of
        {ok,_,stored} -> replicate_contacts(Rest,Id,Node,Key,Value,Needed,Acks+1,Config);
        _ ->
            gen_server:cast(Node,{forget,element(1,Contact)}),
            replicate_contacts(Rest,Id,Node,Key,Value,Needed,Acks,Config)
    end.

terminate(_,_) -> ok.
code_change(_,S,_) -> {ok,S}.

