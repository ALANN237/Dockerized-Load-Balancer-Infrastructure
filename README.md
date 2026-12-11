# Dockerized Load Balancer Infrastructure

Infrastructure conteneurisée **Nginx reverse proxy + load balancer** devant deux
backends web, le tout orchestré avec **Docker Compose**. Objectif : démontrer la
haute disponibilité basique d'une application web via une répartition
round-robin du trafic, sans exposer les backends sur l'hôte.

## Sommaire

- [Architecture](#architecture)
- [Prérequis](#prérequis)
- [Structure du repo](#structure-du-repo)
- [Démarrage rapide](#démarrage-rapide)
- [Preuve de fonctionnement (PoC)](#preuve-de-fonctionnement-poc)
- [Captures du PoC](#captures-du-poc)
- [Commandes utiles](#commandes-utiles)
- [Scalabilité](#scalabilité)
- [Observabilité](#observabilité)
- [Sécurité](#sécurité)
- [CI/CD](#cicd)
- [Troubleshooting](#troubleshooting)
- [Critères d'acceptation](#critères-dacceptation)
- [Licence](#licence)

## Architecture

```mermaid
flowchart LR
  User([Utilisateur]) -->|HTTP :8080| Proxy["proxy\nNginx reverse proxy\n:80"]
  subgraph app-network[Docker network app-network]
    Proxy -->|round-robin| Web1["web1\nnginx:alpine :80"]
    Proxy -->|round-robin| Web2["web2\nnginx:alpine :80"]
  end
```

- Seul le service `proxy` est publié sur l'hôte (port **8080**).
- `web1` et `web2` **n'exposent aucun port** : ils ne sont joignables que depuis
  `app-network`, par leur nom de service.
- Nginx effectue un **round-robin** par défaut sur l'`upstream backend`.

## Prérequis

- [Docker](https://docs.docker.com/get-docker/) ≥ 20.10
- [Docker Compose v2](https://docs.docker.com/compose/) (commande `docker compose`)
- `curl` et `bash` pour le script de test (Git Bash, WSL, Linux, macOS)

Vérification :

```bash
docker --version
docker compose version
```

## Structure du repo

```
.
├─ docker-compose.yml        # Orchestration (commenté)
├─ configs/
│  └─ nginx.conf             # Reverse proxy + upstream round-robin (commenté)
├─ web/
│  ├─ server1/index.html     # "Hello from Server 1"
│  └─ server2/index.html     # "Hello from Server 2"
├─ test.sh                   # Script de vérification du PoC
├─ docs/screenshots/         # Captures d'écran du PoC (README)
├─ LICENSE                   # Licence MIT
├─ .github/workflows/ci.yml  # Pipeline CI (validation + PoC)
├─ .gitignore
└─ README.md
```

## Démarrage rapide

```bash
git clone <url-du-repo>
cd "Dockerized Load Balancer Infrastructure"
docker compose up -d
```

Vérifier que les trois conteneurs tournent :

```bash
docker compose ps
# ou : docker ps
```

Ouvrir ensuite <http://localhost:8080> dans un navigateur (rafraîchir plusieurs
fois pour voir l'alternance « Server 1 » / « Server 2 »).

Arrêt :

```bash
docker compose down
```

## Preuve de fonctionnement (PoC)

### 1. Alternance round-robin

```bash
for i in $(seq 1 6); do
  curl -s http://localhost:8080 | grep -o "Hello from Server [12]"
done
```

Sortie attendue (l'ordre des serveurs peut varier, l'alternance doit être visible) :

```
Hello from Server 1
Hello from Server 2
Hello from Server 1
Hello from Server 2
Hello from Server 1
Hello from Server 2
```

### 2. Script automatisé

```bash
bash test.sh
```

Le script vérifie la disponibilité du proxy, l'alternance web1/web2 et
l'absence d'exposition des backends sur le port 80. Il se termine par
`SUCCÈS : toutes les vérifications du PoC sont passées.`

### 3. Conteneurs actifs

```bash
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
```

Attendu :

```
NAMES   STATUS                    PORTS
proxy   Up ... (healthy)          0.0.0.0:8080->80/tcp
web1    Up ... (healthy)          80/tcp
web2    Up ... (healthy)          80/tcp
```

> Les backends affichent `80/tcp` sans mappage hôte : le port n'est **pas**
> publié, il n'est visible que dans le réseau Docker.

### 4. Backends non exposés

```bash
curl -s http://localhost:80 | grep "Hello from Server"
```

Aucune sortie attendue (et/ou connexion refusée) : les pages des backends ne
sont pas servies directement sur le port 80 de l'hôte.

> 📸 **Captures d'écran** : voir la section [Captures du PoC](#captures-du-poc)
> ci-dessous.

## Captures du PoC

Pages réellement servies via le proxy `http://localhost:8080` (round-robin) :

| web1 — Server 1 | web2 — Server 2 |
| :---: | :---: |
| ![Hello from Server 1](docs/screenshots/server1.png) | ![Hello from Server 2](docs/screenshots/server2.png) |

Sortie du script `test.sh` (alternance + backends non exposés) :

![Sortie de test.sh](docs/screenshots/test-sh.png)

État des conteneurs (`docker ps` filtré) :

![docker ps](docs/screenshots/docker-ps.png)

## Commandes utiles

| Action                          | Commande                              |
| ------------------------------- | ------------------------------------- |
| Démarrer                        | `docker compose up -d`                |
| Reconstruire                    | `docker compose up -d --build`        |
| Voir l'état                     | `docker compose ps`                   |
| Logs du proxy                   | `docker compose logs -f proxy`        |
| Logs de tous les services       | `docker compose logs -f`              |
| Tester la config Nginx          | `docker compose exec proxy nginx -t`  |
| Redémarrer le proxy             | `docker compose restart proxy`        |
| Arrêter                         | `docker compose down`                 |
| Arrêter + supprimer le réseau   | `docker compose down -v`              |

## Scalabilité

Le pool de backends est défini dans `configs/nginx.conf` (`upstream backend`).
Pour ajouter un backend :

1. Dupliquer le service `web2` dans `docker-compose.yml` en `web3` (volume
   `./web/server3` + `container_name: web3`).
2. Ajouter le contenu dans `web/server3/index.html`.
3. Ajouter `server web3:80;` dans l'`upstream backend`.
4. `docker compose up -d` puis `docker compose restart proxy`.

> ⚠️ `docker compose up --scale` n'est **pas** compatible avec `container_name`
> ici. Le script `test.sh` et l'alternance web1/web2 supposent des services
> distincts. Pour un vrai scale horizontal (`--scale web=3`), il faudrait un
> service unique `web` sans `container_name` et un upstream par nom de service ;
> les backends serviraient alors le même contenu, ce qui masque l'alternance.

## Observabilité

- Nginx écrit **access/error logs sur stdout/stderr** (voir `configs/nginx.conf`)
  → collectés nativement par Docker : `docker compose logs -f proxy`.
- Healthchecks : `web1`, `web2` (via `wget --spider`) et `proxy` (`/healthz`).
- `proxy` ne démarre qu'une fois les backends `healthy` (`depends_on.condition`).

## Sécurité

- **Aucun port backend** publié sur l'hôte : seul `proxy` expose `8080`.
- Volumes de contenu **montés en lecture seule** (`:ro`).
- Aucun secret dans le repo (`.gitignore` couvre `.env`, clés, etc.).
- Hardening Nginx : `server_tokens off`, `client_max_body_size 1m`,
  timeouts bornés, images officielles légères `nginx:alpine`.

## CI/CD

Le workflow `.github/workflows/ci.yml` s'exécute sur `push`/`pull_request` vers
`main` et :

1. valide `docker-compose.yml` (`docker compose config -q`) ;
2. vérifie la syntaxe Nginx (`nginx -t`) ;
3. démarre la stack (`docker compose up -d --wait`) ;
4. exécute `test.sh` (PoC round-robin) ;
5. publie les logs en cas d'échec puis nettoie (`docker compose down -v`).

Aucun déploiement en production : ce projet portfolio produit uniquement des
artefacts et des logs de PoC.

## Troubleshooting

**Le proxy renvoie `502 Bad Gateway`**
- Vérifier que les backends sont `healthy` : `docker compose ps`.
- Logs : `docker compose logs proxy` / `docker compose logs web1`.
- Tester la config : `docker compose exec proxy nginx -t`.
- Noms de services exacts (`web1`, `web2`) dans l'`upstream`.

**`curl` renvoie toujours le même serveur**
- Le round-robin Nginx est **propre à chaque worker**. `configs/nginx.conf` fixe
  `worker_processes 1;` pour rendre l'alternance déterministe et visible. Avec
  `worker_processes auto;`, un client séquentiel peut être accepté toujours par
  le même worker et voir le même backend.
- Ne pas activer de `keepalive` sur l'`upstream` (volontairement absent ici).
- Vérifier les entrées de l'`upstream backend` (`server web1:80; server web2:80;`).
- Après modification de `nginx.conf`, **redémarrer** le proxy (le fichier monté
  n'est relu qu'au démarrage) : `docker compose restart proxy`.

**Backends accessibles directement**
- Vérifier qu'aucune section `ports:` n'existe pour `web1`/`web2`.
- `docker ps` : seul `proxy` doit afficher un mappage de port.

**Le proxy ne résout pas les noms de services**
- Vérifier le réseau : `docker network inspect $(basename "$PWD")_app-network`.
- Les trois services doivent être attachés à `app-network`.

**Healthcheck qui échoue**
- Ajuster `interval` / `timeout` / `retries` si l'hôte est lent.
- `nginx:alpine` n'a pas `curl` : utiliser `wget` (déjà fait ici).

## Critères d'acceptation

- [x] `docker compose up -d` démarre `proxy`, `web1`, `web2` sans erreur.
- [x] `curl http://localhost:8080` alterne entre les deux backends.
- [x] `web1`/`web2` ne sont pas accessibles via `http://localhost:80`.
- [x] `docker-compose.yml` et `configs/nginx.conf` commentés.
- [x] README avec schéma Mermaid, instructions et PoC.
- [x] `test.sh` fourni.
- [x] Healthchecks configurés.
- [x] Aucun port backend mappé sur l'hôte.

## Licence

MIT — voir le fichier `LICENSE` si ajouté. Projet à but pédagogique / portfolio.
