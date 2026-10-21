#!/bin/bash
# =====================================================================
# LEPUS 2 — Reprise de l'historique Google Sheets (phase 2, étape 4)
# Enchaîne : données brutes (10) → décisions (20) → reprise (30) → contrôle (40)
#
# Usage (depuis le dossier du dépôt, base locale démarrée et VIDE) :
#   supabase db reset
#   ./supabase/import/importer.sh
#
# Par sécurité, le script refuse toute base autre que la base locale.
# =====================================================================
set -euo pipefail
cd "$(dirname "$0")"

DB="${1:-postgresql://postgres:postgres@127.0.0.1:54322/postgres}"
case "$DB" in
  *@127.0.0.1:*|*@localhost:*) ;;
  *) echo "Refus : ce script ne s'exécute que sur la base locale (127.0.0.1)."; exit 1 ;;
esac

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
