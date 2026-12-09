-module(kad_routing).
-export([new/2, add/3, replace/4, remove/2, contacts/1, buckets/1]).

new(Id, K) -> #{id => Id, k => K, buckets => #{}}.

add(R = #{id := Id, k := K, buckets := Bs}, {Id2,Pid}, Now) when is_pid(Pid) ->
    case kad_distance:bucket(Id, Id2) of
        self -> {ok, R};
        I when I < K ->
            Bucket = maps:get(I, Bs, []),
            Entry = {Id2,Pid,Now},
            case lists:keymember(Id2, 1, Bucket) of
                true -> {ok, R#{buckets := Bs#{I => lists:keydelete(Id2,1,Bucket) ++ [Entry]}}};
                false when length(Bucket) < K ->
                    {ok, R#{buckets := Bs#{I => Bucket ++ [Entry]}}};
                false -> {full, hd(Bucket), R}
            end
    end.

replace(R = #{id := Id, buckets := Bs}, OldId, {NewId,Pid}, Now) ->
    I = kad_distance:bucket(Id, NewId),
    Bucket = maps:get(I, Bs, []),
    case lists:keymember(OldId, 1, Bucket) of
        true -> R#{buckets := Bs#{I => lists:keydelete(OldId,1,Bucket) ++ [{NewId,Pid,Now}]}};
        false -> R
    end.

remove(R = #{buckets := Bs}, ContactId) ->
    R#{buckets := maps:map(fun(_, Bucket) -> lists:keydelete(ContactId,1,Bucket) end, Bs)}.

contacts(#{buckets := Bs}) ->
    [{Id,Pid} || Bucket <- maps:values(Bs), {Id,Pid,_} <- Bucket].

buckets(#{buckets := Bs}) -> Bs.

