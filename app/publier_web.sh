#!/bin/bash
# =====================================================================
# LEPUS 2 — Compiler la version web pour la PRODUCTION (Netlify)
# Usage : ./app/publier_web.sh
#   1re fois : demande l'adresse du projet lepus-prod et sa clé publique
#   (Supabase › Project Settings › API Keys › « Publishable key »), puis
#   les garde dans app/config/prod.json (exclu de Git).
# Ensuite : glisser le dossier app/build/web sur https://app.netlify.com/drop
# (ou sur la page « Deploys » du site pour une mise à jour).
# =====================================================================
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p config
if [ ! -f config/prod.json ]; then
  read -r -p "Adresse du projet lepus-prod (https://xxxx.supabase.co) : " url
  read -r -p "Clé publique (Publishable key, sb_publishable_…) : " cle
  case "$url" in https://*.supabase.co) ;; *) echo "Adresse inattendue : $url"; exit 1 ;; esac
  case "$cle" in sb_secret_*|*service_role*) echo "Refus : c'est une clé SECRÈTE. Il faut la clé publique."; exit 1 ;; esac
  printf '{\n  "SUPABASE_URL": "%s",\n  "SUPABASE_PUBLISHABLE_KEY": "%s"\n}\n' "$url" "$cle" > config/prod.json
  echo "Configuration enregistrée dans app/config/prod.json"
fi
flutter build web --release --dart-define-from-file=config/prod.json
echo
echo "Version web prête : $(pwd)/build/web"
echo "Glissez ce dossier sur https://app.netlify.com/drop (1re fois) ou sur la page Deploys du site."
open build/web 2>/dev/null || true
