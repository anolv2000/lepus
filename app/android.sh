#!/bin/bash
# =====================================================================
# LEPUS 2 — Préparer Android (à lancer une seule fois)
# Prérequis : Android Studio installé et ouvert une fois (il télécharge le SDK).
# Usage : ./app/android.sh
# Ensuite : ./app/lancer.sh android    (émulateur)
#           ./app/lancer.sh telephone  (vrai téléphone Android en USB, même Wi-Fi)
# =====================================================================
set -euo pipefail
cd "$(dirname "$0")"

echo "1/5 Activation d'Android dans Flutter…"
flutter config --enable-android > /dev/null

echo "2/5 Fichiers Android du projet (lib/ et test/ ne sont pas touchés)…"
if [ ! -d android ]; then
  flutter create --org bj.lepus --project-name lepus --platforms android --no-pub . > /dev/null
else
  echo "    (déjà présents)"
fi

echo "3/5 Nom affiché sous l'icône : LEPUS…"
sed -i '' 's/android:label="lepus"/android:label="LEPUS"/' android/app/src/main/AndroidManifest.xml || true

echo "4/5 Version de développement : accès au Supabase local en http…"
# Uniquement pour la version de développement (debug) : la version publiée passera par https.
debug=android/app/src/debug/AndroidManifest.xml
if ! grep -q usesCleartextTraffic "$debug"; then
  perl -0pi -e 's#</manifest>#    <application android:usesCleartextTraffic="true" />\n</manifest>#' "$debug"
fi

echo "5/5 Vérification de l'installation Android…"
flutter pub get > /dev/null
flutter doctor --android-licenses < /dev/null > /dev/null 2>&1 || true
flutter doctor | sed -n '1,20p'
echo
echo "Si « Android toolchain » est coché ✓ : ./app/lancer.sh android"
echo "Sinon : ouvrez Android Studio > More Actions > SDK Manager, installez « Android SDK Command-line Tools »,"
echo "puis lancez « flutter doctor --android-licenses » et acceptez (y)."
