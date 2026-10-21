#!/bin/bash
# =====================================================================
# LEPUS 2 — Lancer l'application sur le Supabase local
# Usage : ./app/lancer.sh web    (Chrome)
#         ./app/lancer.sh ios    (simulateur d'iPhone)
# Prérequis : supabase start (Docker ouvert).
# =====================================================================
set -euo pipefail
cible="${1:-web}"
cd "$(dirname "$0")"

# Adresse et clé publique du Supabase local → config/local.json (exclu de Git)
etat=$(cd .. && supabase status -o env 2>/dev/null) || { echo "Supabase local arrêté : lancez « supabase start »."; exit 1; }
valeur() { printf '%s\n' "$etat" | grep "^$1=" | head -1 | cut -d= -f2- | tr -d '"'; }
url=$(valeur API_URL)
cle=$(valeur PUBLISHABLE_KEY)
[ -z "$cle" ] && cle=$(valeur ANON_KEY)
if [ -z "$url" ] || [ -z "$cle" ]; then echo "Adresse ou clé introuvable dans « supabase status »."; exit 1; fi
mkdir -p config
printf '{\n  "SUPABASE_URL": "%s",\n  "SUPABASE_PUBLISHABLE_KEY": "%s"\n}\n' "$url" "$cle" > config/local.json

case "$cible" in
  web)
    flutter run -d chrome --web-port 8080 --dart-define-from-file=config/local.json ;;
  ios)
    open -a Simulator
    echo "Attente du simulateur…"
    for i in $(seq 1 30); do
      id=$(xcrun simctl list devices booted | grep -Eo '\(([0-9A-F-]{36})\)' | head -1 | tr -d '()') || true
      [ -n "$id" ] && break
      sleep 2
    done
    [ -z "${id:-}" ] && { echo "Aucun iPhone simulé démarré : ouvrez Simulator et choisissez un iPhone."; exit 1; }
    flutter run -d "$id" --dart-define-from-file=config/local.json ;;
  *)
    echo "Usage : ./app/lancer.sh web | ios"; exit 1 ;;
esac
