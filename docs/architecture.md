# Architecture et décisions

Le premier pair sert uniquement à l'amorçage. Il n'est ni annuaire central ni gestionnaire des autres pairs. Chaque processus `kad_node` conserve son ID, ses buckets, son stockage local et les clés dont il est propriétaire. Il répond aux RPC dans `handle_info/2`. Les opérations longues PUT et GET s'exécutent dans un processus de travail ; le pair peut donc continuer à répondre pendant une recherche.

La distance est `A bxor B`. Le bucket d'un contact est le bit le plus significatif de la distance XOR. Les buckets contiennent au plus `k` contacts, dans l'ordre du moins récemment observé au plus récent. Si un bucket est plein, le pair PING l'entrée la plus ancienne et ne la remplace qu'en cas de timeout.

Une recherche garde un ensemble de candidats connus et interroge jusqu'à `alpha` pairs à la fois. Elle enrichit l'ensemble avec les contacts reçus. Une réponse manquante provoque un timeout, puis le candidat est retiré de la table locale. Cette version pédagogique explore tous les candidats découverts avant de déclarer une absence ; elle peut faire plus de RPC que l'algorithme optimisé du papier.

PUT effectue un FIND_NODE puis envoie STORE aux `k` contacts les plus proches qui répondent. Le pair d'origine conserve aussi une copie propriétaire et la republie toutes les `t` secondes. Un STORE reçu d'un autre pair n'est pas marqué propriétaire : cela évite une cascade de republications. GET vérifie d'abord le stockage local, puis fait un FIND_VALUE distribué.

Les PID sont locaux à une VM. Une extension à plusieurs VM Erlang nécessiterait le transport distribué, l'authentification et une stratégie de découverte. Il n'y a pas de persistance sur disque, de TTL, de traitement de conflits d'écriture ni de garantie transactionnelle. Le benchmark 1 000 pairs est un test de concurrence et d'algorithme sur une machine, pas un déploiement réseau réel.
