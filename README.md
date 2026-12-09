# Kademlia DHT en Erlang

Implémentation pédagogique d'une DHT Kademlia dans une seule VM Erlang. Chaque pair est un processus `gen_server` indépendant. Les messages circulent directement entre PID ; aucun service externe n'est requis.

## Prérequis et exécution

Erlang/OTP 27 ou plus récent et Rebar3.

```sh
rebar3 compile
rebar3 eunit
rebar3 ct
rebar3 shell
```

Dans le shell Erlang :

```erlang
C = #{k => 16, t => 60, alpha => 3, rpc_timeout => 500}.
{ok, A} = kademlia:join(C).
{ok, B} = kademlia:join(C, A).
{ok, D} = kademlia:join(C, B).
{ok, N} = kademlia:put(A, 120, "Hello ADCC").
{ok, "Hello ADCC"} = kademlia:get(D, 120).
kademlia:routing_table(B).
kademlia:crash(A).
kademlia:get(D, 120).
```

`put/3` renvoie `{ok, N}`, le nombre de confirmations, qui peut être inférieur à `k` si le réseau est plus petit ou si des pairs tombent en panne. Les clés sont des entiers compris entre `0` et `2^k-1`. Les valeurs sont des termes Erlang. `get/2` renvoie `{error, not_found}` si aucun pair joignable ne possède la clé.

## Interface visuelle locale

Depuis la racine du projet, lancez :

```sh
rebar3 compile
erl -noshell -pa _build/default/lib/kademlia/ebin -s kad_demo start
```

Ouvrez ensuite **http://127.0.0.1:8787/** dans votre navigateur. L'interface affiche six pairs de démonstration, cinq réplicas pour la clé 10, les buckets, et des boutons pour ajouter un pair, enregistrer une valeur, effectuer FIND_VALUE et arrêter un pair. Le serveur HTTP écoute uniquement sur l'ordinateur local.

Sous Windows, vous pouvez aussi double-cliquer sur `start-demo.cmd` : il compile le projet et ouvre cette adresse dans le navigateur.

Pour relancer tous les tests sous Windows, exécutez `run-tests.cmd` depuis PowerShell ou double-cliquez sur le fichier.

## Publication sur GitHub

Le dépôt distant cible est [BRIKIAchraf/Kademlia-DHT](https://github.com/BRIKIAchraf/Kademlia-DHT). Depuis PowerShell, exécutez :

```powershell
cd D:\kademlia-dht
.\push-github.cmd
```

Le script ajoute `origin` seulement s'il manque, vérifie que la branche est `main` et que le répertoire est propre, puis lance `git push -u origin main`. Il refuse de remplacer un autre remote. Git peut demander une authentification GitHub lors du premier push.

Pour vérifier la configuration sans publier : `.\push-github.cmd --check`.

Commandes équivalentes à exécuter manuellement si `origin` n'existe pas :

```powershell
cd D:\kademlia-dht
git remote add origin https://github.com/BRIKIAchraf/Kademlia-DHT.git
git remote -v
git push -u origin main
```

Pour les changements suivants, examinez `git status`, sélectionnez les fichiers voulus avec `git add`, créez un commit avec `git commit -m "Description du changement"`, puis exécutez `git push`.

## Configuration

`k` désigne à la fois le nombre de bits des ID, la capacité d'un bucket et le nombre cible de réplicas, conformément à la simplification du sujet. `t` est en secondes ; `rpc_timeout` en millisecondes. `alpha` est le nombre maximum de RPC simultanés pendant une recherche. Un `id` explicite peut être fourni dans la carte de configuration pour les tests. Les ID aléatoires utilisent `crypto:strong_rand_bytes/1` ; la détection de collision est locale et un petit espace d'ID peut encore produire un doublon.

## Benchmarks

```sh
rebar3 compile
erlc -o _build/default/lib/kademlia/ebin benchmark/bench.erl
erl -noshell -pa _build/default/lib/kademlia/ebin -eval 'bench:run().' -s init stop
erlc -o _build/default/lib/kademlia/ebin benchmark/bench_failure.erl
erl -noshell -pa _build/default/lib/kademlia/ebin -eval 'bench_failure:run().' -s init stop
```

Le CSV `results/lookup.csv` est régénéré. Le benchmark crée successivement 10, 50, 100, 250, 500 et 1 000 pairs, mesure la durée moyenne des JOIN et de 10 ou 20 GET, le P95, le taux de succès et la mémoire des processus. Les temps incluent l'ordonnancement Erlang sur une seule machine ; ils ne représentent pas une latence réseau réelle.

`bench_failure` mesure des recherches après 1, 2 et `k-1` pannes, ainsi que le délai de restauration d'un réplica par republication. Les résultats se trouvent dans `results/failure.csv` et `results/republication.csv`.

## Organisation

- `src/kad_node.erl` : acteur, stockage local, RPC, maintenance.
- `src/kad_routing.erl` : buckets LRU, remplacement après PING.
- `src/kad_lookup.erl` : exploration itérative, lots de `alpha` RPC.
- `src/kad_rpc.erl` : nonce et attente bornée des réponses.
- `test/` : EUnit et Common Test.
- `benchmark/` : expériences reproductibles.
- `docs/` : architecture, protocole et rapport.

Voir [l'architecture](docs/architecture.md) et [le protocole](docs/protocol.md) pour les décisions et limites.
