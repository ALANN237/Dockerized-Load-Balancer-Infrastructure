#!/usr/bin/env bash
# =============================================================================
# test.sh - Preuve de fonctionnement (PoC) du load balancer
# Vérifie :
#   1. que le proxy répond sur http://localhost:8080
#   2. que le trafic alterne bien entre web1 et web2 (round-robin)
#   3. que les backends ne sont PAS exposés sur le port 80 de l'hôte
#
# Usage : ./test.sh
# Prérequis : curl, bash (Git Bash / WSL / Linux / macOS)
# =============================================================================
set -euo pipefail

URL="http://localhost:8080"
REQUESTS="${REQUESTS:-6}"

fail() { echo "ÉCHEC : $*" >&2; exit 1; }

echo "== 1. Disponibilité du proxy =="
if ! curl -fsS -o /dev/null "$URL"; then
  fail "le proxy ne répond pas sur $URL (lancez: docker compose up -d)"
fi
echo "OK : $URL répond."
echo

echo "== 2. Round-robin ($REQUESTS requêtes) =="
count1=0
count2=0
for i in $(seq 1 "$REQUESTS"); do
  body="$(curl -fsS "$URL")"
  if grep -q "Hello from Server 1" <<<"$body"; then
    count1=$((count1 + 1))
    echo "  requête $i -> web1 (Server 1)"
  elif grep -q "Hello from Server 2" <<<"$body"; then
    count2=$((count2 + 1))
    echo "  requête $i -> web2 (Server 2)"
  else
    fail "réponse inattendue à la requête $i"
  fi
done
echo
echo "Répartition : web1=$count1  web2=$count2"

[ "$count1" -gt 0 ] || fail "web1 n'a jamais répondu"
[ "$count2" -gt 0 ] || fail "web2 n'a jamais répondu, le round-robin ne fonctionne pas"
echo "OK : le trafic est réparti entre les deux backends."
echo

echo "== 3. Les backends ne sont pas exposés sur le port 80 =="
host80="$(curl -sS --max-time 3 "http://localhost:80" || true)"
if grep -q "Hello from Server" <<<"$host80"; then
  fail "un backend est accessible directement sur http://localhost:80 !"
fi
echo "OK : aucun backend servi directement sur le port 80."
echo

echo "SUCCÈS : toutes les vérifications du PoC sont passées."
