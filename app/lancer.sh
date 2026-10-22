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
    demarre() { xcrun simctl list devices booted | grep -Eo '\(([0-9A-F-]{36})\)' | head -1 | tr -d '()' || true; }
    id=$(demarre)
    if [ -z "$id" ]; then
      # Aucun iPhone simulé allumé : on démarre le premier iPhone installé
      dispo=$(xcrun simctl list devices available | grep -E '^[[:space:]]+iPhone' | head -1 | grep -Eo '\(([0-9A-F-]{36})\)' | tr -d '()' || true)
      if [ -z "$dispo" ]; then
        echo "Aucun iPhone simulé installé : Xcode > Réglages > Components > iOS, puis relancez."; exit 1
      fi
      echo "Démarrage de l'iPhone simulé…"
      xcrun simctl boot "$dispo" || true
    fi
    # Ouvre l'app Simulator (livrée dans Xcode)
    open -a Simulator 2>/dev/null \
      || open "$(xcode-select -p)/Applications/Simulator.app" 2>/dev/null \
      || echo "(App Simulator introuvable : l'iPhone tourne quand même en arrière-plan)"
    for i in $(seq 1 30); do
      id=$(demarre)
      [ -n "$id" ] && break
      sleep 2
    done
    [ -z "${id:-}" ] && { echo "L'iPhone simulé ne démarre pas : ouvrez Simulator et choisissez un iPhone."; exit 1; }
    flutter run -d "$id" --dart-define-from-file=config/local.json ;;
  *)
    echo "Usage : ./app/lancer.sh web | ios"; exit 1 ;;
esac
