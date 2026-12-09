-module(kad_distance).
-export([distance/2, bucket/2, closest/3]).

distance(A, B) -> A bxor B.

bucket(A, B) when A =:= B -> self;
bucket(A, B) -> bucket_distance(distance(A, B), 0).

bucket_distance(D, I) when D < 2 -> I;
bucket_distance(D, I) -> bucket_distance(D bsr 1, I + 1).

closest(Contacts, Target, Limit) ->
    lists:sublist(lists:sort(fun({A,_}, {B,_}) ->
        {distance(A,Target),A} < {distance(B,Target),B}
    end, Contacts), Limit).

