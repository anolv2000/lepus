#!/bin/bash
# =====================================================================
# LEPUS 2 — Tout recompiler : vérification, tests, web (Netlify), Android (APK)
# Usage : ./app/tout_recompiler.sh   (ou ./tout_recompiler.sh depuis app/)
# Le journal complet est gardé dans app/build/recompilation.log.
# =====================================================================
set -uo pipefail
cd "$(dirname "$0")"
mkdir -p build
journal=build/recompilation.log
: > "$journal"
etape() { echo; echo "== $1 =="; echo "== $1 ==" >> "$journal"; }
echec() { echo; echo "ÉCHEC : $1 (détails dans app/$journal)"; exit 1; }

etape "1/5 Dépendances"
flutter pub get >> "$journal" 2>&1 || echec "flutter pub get"

etape "2/5 Vérification du code (flutter analyze)"
flutter analyze 2>&1 | tee -a "$journal" | tail -15
[ "${PIPESTATUS[0]}" -eq 0 ] || echec "le code contient des erreurs"

etape "3/5 Tests (flutter test)"
flutter test 2>&1 | tee -a "$journal" | tail -5
[ "${PIPESTATUS[0]}" -eq 0 ] || echec "un test ne passe pas"

etape "4/5 Version web de production"
./publier_web.sh >> "$journal" 2>&1 || echec "compilation web"
echo "Prête : app/build/web (à glisser sur la page Deploys de Netlify)"

etape "5/5 Application Android (APK)"
./construire_android.sh >> "$journal" 2>&1 || echec "compilation Android"
echo "Prête : app/build/LEPUS.apk ($(du -h build/LEPUS.apk | cut -f1))"

echo
echo "Tout est recompilé. Reste la base de production :"
echo "  cd ~/lepus && supabase db push"
