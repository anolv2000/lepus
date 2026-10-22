#!/bin/bash
# =====================================================================
# LEPUS 2 — Lancer l'application sur le Supabase local
# Usage : ./app/lancer.sh web     (Chrome)
#         ./app/lancer.sh ios     (simulateur d'iPhone)
#         ./app/lancer.sh iphone  (vrai iPhone branché au Mac, même Wi-Fi)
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
# Vrai iPhone : 127.0.0.1 serait le téléphone lui-même → adresse Wi-Fi du Mac
if [ "$cible" = "iphone" ]; then
  ip=$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || true)
  if [ -z "$ip" ]; then echo "Adresse Wi-Fi du Mac introuvable : le Mac est-il connecté au Wi-Fi ?"; exit 1; fi
  url=$(printf '%s' "$url" | sed -E "s#//(127\.0\.0\.1|localhost)#//$ip#")
  echo "Serveur pour l'iPhone : $url (iPhone et Mac sur le même Wi-Fi)"
fi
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
    open -b com.apple.iphonesimulator 2>/dev/null \
      || open -a Simulator 2>/dev/null \
      || open "$(xcode-select -p)/Applications/Simulator.app" 2>/dev/null \
      || echo "(App Simulator introuvable : l'iPhone tourne quand même en arrière-plan)"
    for i in $(seq 1 30); do
      id=$(demarre)
      [ -n "$id" ] && break
      sleep 2
    done
    [ -z "${id:-}" ] && { echo "L'iPhone simulé ne démarre pas : ouvrez Simulator et choisissez un iPhone."; exit 1; }
    flutter run -d "$id" --dart-define-from-file=config/local.json ;;
  iphone)
    # iOS demande l'accès au réseau local : phrase affichée à l'utilisateur
    plutil -replace NSLocalNetworkUsageDescription -string "LEPUS se connecte au serveur de la ferme sur le réseau local." ios/Runner/Info.plist
    id=$(flutter devices --machine 2>/dev/null | python3 -c 'import json,sys
for d in json.load(sys.stdin):
    if d.get("targetPlatform","").startswith("ios") and not d.get("emulator"):
        print(d["id"]); break' || true)
    if [ -z "$id" ]; then
      echo "Aucun iPhone détecté : branchez-le en USB, déverrouillez-le, acceptez « Faire confiance à cet ordinateur »,"
      echo "et activez Réglages > Confidentialité et sécurité > Mode développeur."; exit 1
    fi
    flutter run -d "$id" --dart-define-from-file=config/local.json ;;
  *)
    echo "Usage : ./app/lancer.sh web | ios | iphone"; exit 1 ;;
esac
