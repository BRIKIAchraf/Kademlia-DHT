-module(kademlia).
-export([join/1, join/2, put/3, get/2, routing_table/1, crash/1, contact/1, local_value/2]).

join(Config) -> join(Config, undefined).

join(UserConfig, Bootstrap) ->
    case kad_config:normalize(UserConfig) of
        {error,_}=E -> E;
        {ok,Config} ->
            case Bootstrap of
                undefined -> kad_node:start_link(Config,maps:get(id,Config,kad_config:id(Config)));
                _ when is_pid(Bootstrap) -> join_bootstrap(Config,Bootstrap);
                _ -> {error,bad_bootstrap}
            end
    end.

join_bootstrap(Config,Bootstrap) ->
    try kad_node:contact(Bootstrap) of
        BootContact ->
            Id = maps:get(id,Config,unique_id(Config,BootContact,5)),
            {ok,Node} = kad_node:start_link(Config,Id),
            case kad_rpc:request(BootContact,Id,Node,{ping,Id},maps:get(rpc_timeout,Config)) of
                {ok,_,pong} ->
                    gen_server:cast(Node,{learn,BootContact}),
                    {ok,Contacts} = kad_lookup:nodes(Node,Id,Id,[BootContact],Config),
                    lists:foreach(fun(C) -> gen_server:cast(Node,{learn,C}) end,Contacts),
                    {ok,Node};
                _ -> exit(Node,kill), {error,bootstrap_unavailable}
            end
    catch exit:_ -> {error,bootstrap_unavailable} end.

unique_id(Config,_Boot,0) -> kad_config:id(Config);
unique_id(Config,Boot,Tries) ->
    Id = kad_config:id(Config),
    Contacts = [Boot|kad_node:seeds(element(2,Boot))],
    case lists:keymember(Id,1,Contacts) of
        true -> unique_id(Config,Boot,Tries-1);
        false -> Id
    end.

put(Node,Key,Value) when is_pid(Node) ->
    try
        {_,_} = kad_node:contact(Node),
        Config = gen_server:call(Node, config),
        case kad_config:valid_key(Key,Config) of
            true -> gen_server:call(Node,{put,Key,Value},infinity);
            false -> {error,bad_key}
        end
    catch exit:_ -> {error,node_unavailable} end.

get(Node,Key) when is_pid(Node) ->
    try
        Config = gen_server:call(Node,config),
        case kad_config:valid_key(Key,Config) of
            true -> gen_server:call(Node,{get,Key},infinity);
            false -> {error,bad_key}
        end
    catch exit:_ -> {error,node_unavailable} end.

routing_table(Node) -> gen_server:call(Node,routing_table).
contact(Node) -> kad_node:contact(Node).
local_value(Node,Key) -> kad_node:local_value(Node,Key).
crash(Node) -> exit(Node,kill), ok.
