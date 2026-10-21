#!/bin/bash
# =====================================================================
# LEPUS 2 — Essai local des fonctions serveur (étape 6)
#
# Prérequis : supabase start, reprise faite (./supabase/import/importer.sh),
# et dans une AUTRE fenêtre du Terminal :
#   supabase functions serve --env-file supabase/functions/.env
#
# Usage : ./supabase/functions/essai_local.sh
#   1. crée supabase/functions/.env (clé d'envoi + mode simulation) s'il n'existe pas ;
#   2. range l'adresse et la clé d'envoi dans le coffre (Vault) de la base locale ;
#   3. crée un compte d'essai propriétaire avec un « téléphone » fictif,
#      déclenche une alerte critique et vérifie que la notification part ;
#   4. génère le PDF du bulletin PAIE-002 et l'enregistre dans supabase/import/donnees/.
# Base locale uniquement.
# =====================================================================
set -euo pipefail
cd "$(dirname "$0")/../.."

DB="postgresql://postgres:postgres@127.0.0.1:54322/postgres"
API="http://127.0.0.1:54321"
PSQL=(psql "$DB" -v ON_ERROR_STOP=1 -q -At)

# 1. Secrets locaux des fonctions
if [ ! -f supabase/functions/.env ]; then
  cle=$(openssl rand -hex 32)
  printf 'LEPUS_CLE_ENVOI=%s\nLEPUS_NOTIFICATIONS_SIMULATION=1\n' "$cle" > supabase/functions/.env
  echo "supabase/functions/.env créé (mode simulation). Relancez « supabase functions serve --env-file supabase/functions/.env »,"
  echo "puis relancez ce script."
  exit 0
fi
cle=$(grep '^LEPUS_CLE_ENVOI=' supabase/functions/.env | cut -d= -f2-)

# 2. Coffre de la base : la base appelle les fonctions via Docker (host.docker.internal)
"${PSQL[@]}" -v url="http://host.docker.internal:54321" -v cle="$cle" <<'SQL'
select set_config('lepus.url', :'url', false) as u, set_config('lepus.cle', :'cle', false) as c \gset ignore_
do $$
declare v_id uuid;
begin
  select id into v_id from vault.secrets where name = 'lepus_url_projet';
  if v_id is null then perform vault.create_secret(current_setting('lepus.url'), 'lepus_url_projet');
  else perform vault.update_secret(v_id, current_setting('lepus.url')); end if;
  select id into v_id from vault.secrets where name = 'lepus_cle_envoi';
  if v_id is null then perform vault.create_secret(current_setting('lepus.cle'), 'lepus_cle_envoi');
  else perform vault.update_secret(v_id, current_setting('lepus.cle')); end if;
end $$;
SQL
echo "1/3 Coffre configuré (lepus_url_projet, lepus_cle_envoi)."

# 3. Notification de bout en bout : base → pg_net → fonction → base
"${PSQL[@]}" <<'SQL'
insert into auth.users (id, email) values ('e55a1000-0000-4000-8000-000000000001', 'essai@lepus.local')
on conflict (id) do nothing;
insert into public.profils (id, nom, prenom, email) values ('e55a1000-0000-4000-8000-000000000001', 'Essai', 'Compte', 'essai@lepus.local')
on conflict (id) do nothing;
insert into public.membres_ferme (ferme_id, profil_id, role)
select id, 'e55a1000-0000-4000-8000-000000000001', 'proprietaire' from public.fermes
on conflict (ferme_id, profil_id) do nothing;
insert into public.appareils (profil_id, jeton_push, plateforme)
values ('e55a1000-0000-4000-8000-000000000001', 'jeton-essai-local', 'android')
on conflict (jeton_push) do nothing;
insert into public.alertes (ferme_id, type, gravite, objet_type, objet_id, message)
select id, 'mortalite_anormale', 'critique', 'essai', gen_random_uuid(), 'ESSAI : alerte critique de test (à ignorer)'
from public.fermes limit 1;
select lepus.declencher_envoi() as envoi \gset ignore_
SQL
echo "2/3 Alerte d'essai créée, envoi déclenché. Attente de la fonction…"
for i in $(seq 1 15); do
  statut=$("${PSQL[@]}" -c "select statut from public.notifications where titre like 'Alerte critique%' and corps like 'ESSAI%' order by cree_le desc limit 1")
  [ "$statut" = "envoyee" ] && break
  sleep 2
done
"${PSQL[@]}" -F ' | ' -c "select statut, coalesce(erreur, ''), corps from public.notifications where corps like 'ESSAI%' order by cree_le desc limit 1"
[ "$statut" = "envoyee" ] && echo "    OK : notification envoyée (simulation)." || echo "    ÉCHEC : statut « $statut » (voir la fenêtre « functions serve »)."

# 4. Bulletin PDF (clé serveur locale : réservée aux essais sur cette machine)
cle_service=$(supabase status -o env 2>/dev/null | grep '^SERVICE_ROLE_KEY=' | cut -d= -f2- | tr -d '"')
bulletin=$("${PSQL[@]}" -c "select id from public.bulletins_paie where code = 'PAIE-002' limit 1")
if [ -z "$bulletin" ]; then echo "3/3 Pas de bulletin PAIE-002 (lancez d'abord la reprise)."; exit 1; fi
reponse=$(curl -s -X POST "$API/functions/v1/bulletin-pdf" -H "Authorization: Bearer $cle_service" \
  -H "apikey: $cle_service" -H "Content-Type: application/json" -d "{\"bulletin_id\":\"$bulletin\"}")
lien=$(printf '%s' "$reponse" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("url",""))' 2>/dev/null || true)
if [ -n "$lien" ]; then
  mkdir -p supabase/import/donnees
  curl -s -o supabase/import/donnees/PAIE-002.pdf "$lien"
  echo "3/3 OK : bulletin enregistré dans supabase/import/donnees/PAIE-002.pdf"
  open supabase/import/donnees/PAIE-002.pdf 2>/dev/null || true
else
  echo "3/3 ÉCHEC : $reponse"
fi
