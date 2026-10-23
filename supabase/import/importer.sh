#!/bin/bash
# =====================================================================
# LEPUS 2 — Reprise de l'historique Google Sheets (phase 2, étape 4)
# Enchaîne : données brutes (10) → décisions (20) → reprise (30) → contrôle (40)
#
# Base locale (essai, base VIDE) :
#   supabase db reset
#   ./supabase/import/importer.sh
#
# Base de PRODUCTION (une seule fois, le jour de la bascule) :
#   ./supabase/import/importer.sh --production "postgresql://postgres.<ref>@<serveur>.pooler.supabase.com:5432/postgres"
#   Chaîne « Session pooler » (Supabase › Connect › Direct) SANS le mot de passe :
#   le script le demande sans l'afficher. Une confirmation est demandée.
# =====================================================================
set -euo pipefail
cd "$(dirname "$0")"

if [ "${1:-}" = "--production" ]; then
  DB="${2:-}"
  if [ -z "$DB" ]; then echo "Indiquez la chaîne de connexion : --production \"postgresql://…\""; exit 1; fi
  case "$DB" in
    *@127.0.0.1:*|*@localhost:*) echo "Ceci est la base locale : lancez le script sans --production."; exit 1 ;;
  esac
  hote=$(printf '%s' "$DB" | sed -E 's#^.*@([^/:@]+).*$#\1#')
  utilisateur=$(printf '%s' "$DB" | sed -E 's#^postgres(ql)?://([^:@]+).*$#\2#')
  case "$DB" in
    *://*:*@*)
      echo "Retirez le mot de passe de la chaîne : postgresql://$utilisateur@$hote:5432/postgres"
      echo "(le script le demande ensuite, sans l'afficher)."
      exit 1 ;;
  esac
  read -r -s -p "Mot de passe de la base (rien ne s'affiche) : " PGPASSWORD; echo
  export PGPASSWORD
  echo "ATTENTION : reprise sur la base EN LIGNE ($hote)."
  echo "Elle ne se fait qu'une fois ; le compte du propriétaire doit déjà exister dans cette base."
  read -r -p "Tapez BASCULE pour continuer : " reponse
  if [ "$reponse" != "BASCULE" ]; then echo "Annulé."; exit 1; fi
  psql "$DB" -q -c "select 1" >/dev/null || { echo "Connexion impossible : vérifiez la chaîne et le mot de passe."; exit 1; }
else
  DB="${1:-postgresql://postgres:postgres@127.0.0.1:54322/postgres}"
  case "$DB" in
    *@127.0.0.1:*|*@localhost:*) ;;
    *) echo "Refus : sans --production, ce script ne s'exécute que sur la base locale (127.0.0.1)."; exit 1 ;;
  esac
fi

if [ ! -f donnees/10_donnees_sheets.sql ]; then
  echo "Fichier manquant : supabase/import/donnees/10_donnees_sheets.sql"
  echo "Générez-le avec : python3 supabase/import/extraire_sheets.py <export.xlsx> supabase/import/donnees/10_donnees_sheets.sql"
  exit 1
fi

PSQL=(psql "$DB" -v ON_ERROR_STOP=1 -q)
echo "1/4 Données brutes de Sheets…";  "${PSQL[@]}" -f donnees/10_donnees_sheets.sql
echo "2/4 Décisions de reprise…";      "${PSQL[@]}" -f 20_decisions.sql
echo "3/4 Reprise…";                   "${PSQL[@]}" -f 30_reprise.sql
echo "4/4 Contrôle…"
"${PSQL[@]}" -f 40_controle_reprise.sql 2>&1 | sed -E 's/^psql:[^ ]+ NOTICE:  //' | tee donnees/rapport_reprise.txt
echo
echo "Rapport enregistré dans supabase/import/donnees/rapport_reprise.txt"
