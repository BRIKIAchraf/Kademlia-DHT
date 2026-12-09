-module(kad_rpc).
-export([request/5, send/5, collect/2]).

send({_,Peer}, SelfId, SelfNode, Payload, ReplyPid) ->
    Nonce = crypto:strong_rand_bytes(16),
    Peer ! {rpc,Nonce,SelfId,SelfNode,Payload,ReplyPid},
    Nonce.

request(Contact, SelfId, SelfNode, Payload, Timeout) ->
    Nonce = send(Contact, SelfId, SelfNode, Payload, self()),
    receive
        {rpc_reply,Nonce,ResponderId,ResponderPid,Result} ->
            {ok,{ResponderId,ResponderPid},Result}
    after Timeout -> {error,timeout}
    end.

collect(Pending, Timeout) ->
    Deadline = erlang:monotonic_time(millisecond) + Timeout,
    collect_until(Pending, Deadline, []).

collect_until(Pending, _, Acc) when map_size(Pending) =:= 0 -> lists:reverse(Acc);
collect_until(Pending, Deadline, Acc) ->
    Left = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {rpc_reply,Nonce,Id,Pid,Result} ->
            case maps:take(Nonce, Pending) of
                {Contact,Rest} -> collect_until(Rest, Deadline, [{Contact,{ok,{Id,Pid},Result}}|Acc]);
                error -> collect_until(Pending, Deadline, Acc)
            end
    after Left ->
        lists:reverse(Acc) ++ [{Contact,{error,timeout}} || Contact <- maps:values(Pending)]
    end.

