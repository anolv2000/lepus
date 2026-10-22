#!/bin/bash
# =====================================================================
# LEPUS 2 — Installation du projet Flutter (à lancer une seule fois)
# Complète le dossier app/ avec les fichiers iOS et Web générés par Flutter
# (le code de lib/ et test/ n'est pas écrasé), ajoute les bibliothèques,
# autorise l'iPhone simulé à joindre le Supabase local, puis vérifie le code.
# Usage : ./app/installer.sh
# =====================================================================
set -euo pipefail
cd "$(dirname "$0")"

echo "1/4 Fichiers iOS, Web et Android…"
flutter create --org bj.lepus --project-name lepus --platforms ios,web,android --no-pub . > /dev/null

echo "2/4 Bibliothèques…"
flutter pub add flutter_riverpod go_router supabase_flutter intl uuid url_launcher fl_chart
flutter pub add flutter_localizations --sdk=flutter

echo "3/4 iOS : accès au serveur local (http://127.0.0.1) depuis le simulateur…"
plutil -replace NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' ios/Runner/Info.plist

echo "4/4 Vérification du code et tests…"
flutter analyze --no-fatal-infos
flutter test
echo
echo "Installation terminée. Lancez l'application avec : ./app/lancer.sh web   (ou ios)"
