-module(kad_lookup).
-export([nodes/5, value/5]).

nodes(Node, Id, Target, Seeds, Config) ->
    run(node, Node, Id, Target, Seeds, Config).

value(Node, Id, Key, Seeds, Config) ->
    run(value, Node, Id, Key, Seeds, Config).

run(Mode, Node, Id, Target, Seeds, Config) ->
    Initial = merge_contacts([{Id,Node}|Seeds], []),
    walk(Mode, Node, Id, Target, Initial, #{}, Config).

walk(Mode, Node, Id, Target, Known, Queried, Config) ->
    Sorted = kad_distance:closest(Known, Target, length(Known)),
    Unqueried = [C || C = {Cid,_} <- Sorted, Cid =/= Id,
                       not maps:is_key(Cid, Queried)],
    case Unqueried of
        [] when Mode =:= node -> {ok, kad_distance:closest(Known, Target, maps:get(k,Config))};
        [] -> {error,not_found};
        _ ->
            Batch = lists:sublist(Unqueried, maps:get(alpha,Config)),
            Payload = case Mode of node -> {find_node,Target}; value -> {find_value,Target} end,
            Pending = maps:from_list([{kad_rpc:send(C,Id,Node,Payload,self()), C} || C <- Batch]),
            Replies = kad_rpc:collect(Pending, maps:get(rpc_timeout,Config)),
            NextQueried = lists:foldl(fun({{Cid,_},_},A) -> A#{Cid => true} end, Queried, Replies),
            handle_replies(Mode, Node, Id, Target, Known, NextQueried, Replies, Config)
    end.

handle_replies(Mode, Node, Id, Target, Known, Queried, Replies, Config) ->
    Found = [{C,V} || {C,{ok,_,{value,V}}} <- Replies],
    case {Mode, Found} of
        {value,[{_,V}|_]} -> {ok,V};
        _ ->
            New = lists:append([Contacts || {_,{ok,_,{nodes,Contacts}}} <- Replies]),
            Responders = [C || {_,{ok,C,_}} <- Replies],
            Failed = [Cid || {{Cid,_},{error,timeout}} <- Replies],
            lists:foreach(fun(Cid) -> gen_server:cast(Node,{forget,Cid}) end, Failed),
            Discovered = merge_contacts(New ++ Responders, Known),
            lists:foreach(fun(C) -> gen_server:cast(Node,{learn,C}) end, New ++ Responders),
            walk(Mode, Node, Id, Target, Discovered, Queried, Config)
    end.

merge_contacts(New, Old) ->
    Map = maps:from_list([{Id,{Id,Pid}} || {Id,Pid} <- Old ++ New,
                                           is_integer(Id), is_pid(Pid)]),
    maps:values(Map).

