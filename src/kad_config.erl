-module(kad_config).
-export([normalize/1, id/1, valid_key/2]).

normalize(User) when is_map(User) ->
    C = maps:merge(#{k => 16, t => 60, alpha => 3, rpc_timeout => 500}, User),
    #{k := K, t := T, alpha := A, rpc_timeout := Timeout} = C,
    case is_integer(K) andalso K >= 2 andalso K =< 64 andalso
         is_integer(T) andalso T > 0 andalso
         is_integer(A) andalso A > 0 andalso
         is_integer(Timeout) andalso Timeout > 0 of
        true ->
            case maps:find(id,C) of
                error -> {ok,C};
                {ok,Id} when is_integer(Id), Id >= 0, Id < (1 bsl K) -> {ok,C};
                _ -> {error,bad_config}
            end;
        false -> {error, bad_config}
    end;
normalize(_) -> {error, bad_config}.

id(#{k := K}) ->
    Bytes = (K + 7) div 8,
    binary:decode_unsigned(crypto:strong_rand_bytes(Bytes)) band ((1 bsl K) - 1).

valid_key(Key, #{k := K}) ->
    is_integer(Key) andalso Key >= 0 andalso Key < (1 bsl K).

