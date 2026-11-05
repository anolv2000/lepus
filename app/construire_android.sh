#!/bin/bash
# =====================================================================
# LEPUS 2 — Construire l'application Android (APK) pour la PRODUCTION
# Usage : ./app/construire_android.sh
#   - utilise la même configuration que la version web (config/prod.json,
#     créée par publier_web.sh) ;
#   - 1re fois : crée la clé de signature dans ~/lepus/cles/ (hors Git).
#     SAUVEGARDEZ ce dossier (clé USB, coffre-fort de mots de passe) :
#     sans lui, impossible de mettre l'application à jour sur les téléphones.
# Résultat : app/build/LEPUS.apk, à envoyer au téléphone (WhatsApp, Drive…).
# Pour une nouvelle version : augmentez « version: » dans pubspec.yaml
#   (ex. 1.0.0+1 → 1.0.1+2), sinon le téléphone refusera la mise à jour.
# =====================================================================
set -euo pipefail
cd "$(dirname "$0")"

if [ ! -f config/prod.json ]; then
  echo "config/prod.json absent : lancez d'abord ./publier_web.sh une fois."; exit 1
fi

cles="$(cd .. && pwd)/cles"
jks="$cles/lepus-release.jks"
props=android/key.properties
if [ ! -f "$jks" ]; then
  echo "Création de la clé de signature LEPUS (une seule fois)…"
  mkdir -p "$cles"; chmod 700 "$cles"
  mdp=$(openssl rand -hex 16)
  kt=keytool
  [ -n "${JAVA_HOME:-}" ] && [ -x "$JAVA_HOME/bin/keytool" ] && kt="$JAVA_HOME/bin/keytool"
  "$kt" -genkeypair -v -keystore "$jks" -storetype JKS -alias lepus \
    -keyalg RSA -keysize 2048 -validity 10000 \
    -storepass "$mdp" -keypass "$mdp" \
    -dname "CN=LEPUS, O=LEPUS, L=Cotonou, C=BJ" > /dev/null \
    || { echo "Échec de keytool (Java 17 installé ? ouvrez un nouveau Terminal)."; exit 1; }
  printf 'storeFile=%s\nstorePassword=%s\nkeyAlias=lepus\nkeyPassword=%s\n' "$jks" "$mdp" "$mdp" > "$cles/key.properties"
  chmod 600 "$cles/key.properties" "$jks"
  echo "Clé créée dans $cles — SAUVEGARDEZ ce dossier."
fi
[ -f "$cles/key.properties" ] || { echo "Mot de passe introuvable ($cles/key.properties)."; exit 1; }
cp "$cles/key.properties" "$props"

flutter build apk --release --dart-define-from-file=config/prod.json
cp build/app/outputs/flutter-apk/app-release.apk build/LEPUS.apk
echo
echo "APK prêt : $(pwd)/build/LEPUS.apk ($(du -h build/LEPUS.apk | cut -f1))"
echo "Envoyez-le au téléphone ; à l'ouverture, autorisez « Installer des applications inconnues »."
open -R build/LEPUS.apk 2>/dev/null || true
