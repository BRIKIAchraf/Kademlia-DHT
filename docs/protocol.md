# Protocole RPC

Une requête a la forme `{rpc, Nonce, SenderId, SenderNodePid, Payload, ReplyPid}`. `ReplyPid` est le processus de travail qui attend la réponse. Cette séparation permet au `gen_server` du pair de rester disponible pendant une recherche. `Nonce` est un binaire aléatoire de 16 octets.

Les charges utiles sont `{ping, Id}`, `{store, Key, Value}`, `{find_node, TargetId}` et `{find_value, Key}`. Les résultats sont `pong`, `stored`, `{nodes, Contacts}` ou `{value, Value}`. Une réponse a la forme `{rpc_reply, Nonce, ResponderId, ResponderPid, Result}`. Le travailleur associe la réponse au nonce en attente ; les réponses tardives ou inconnues sont ignorées.

JOIN contacte le bootstrap par PING, recherche son propre ID puis apprend les contacts obtenus. Le bootstrap apprend le nouveau pair par les RPC entrants. Les timeouts sont bornés par `rpc_timeout`. La suppression d'un contact en panne est locale au pair qui l'a détectée ; il n'y a pas de service de santé central.
