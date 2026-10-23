-- =====================================================================
-- LEPUS 2 — Vérification des séries des graphiques (rpc_series)
-- Ferme fictive datée par rapport à aujourd'hui. Transaction annulée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/09_series.sql
-- =====================================================================
\set QUIET on
begin;

create or replace function pg_temp.verifier(p_ok boolean, p_libelle text) returns void
language plpgsql as $$
begin
  if not coalesce(p_ok, false) then raise exception 'ÉCHEC : %', p_libelle; end if;
  raise notice 'OK  %', p_libelle;
end $$;

create or replace function pg_temp.doit_echouer(p_sql text, p_code text, p_libelle text) returns void
language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if position(p_code in sqlerrm) > 0 then
      raise notice 'OK  % (refusé : %)', p_libelle, left(sqlerrm, 110);
      return;
    end if;
    raise exception 'ÉCHEC : % — erreur inattendue : %', p_libelle, sqlerrm;
  end;
  raise exception 'ÉCHEC : % — aurait dû être refusé', p_libelle;
end $$;

create or replace function pg_temp.qui(p_profil uuid) returns void
language sql as $$ select set_config('request.jwt.claim.sub', p_profil::text, true) $$;

grant execute on all functions in schema pg_temp to authenticated;

insert into auth.users (id, email) values
  ('90000000-0000-0000-0000-000000000001', 'p@exemple.bj'), ('90000000-0000-0000-0000-000000000002', 'an@exemple.bj');
insert into public.profils (id, nom, prenom) values ('90000000-0000-0000-0000-000000000002', 'Animalier', 'Test');
\set P  '90000000-0000-0000-0000-000000000001'
\set AN '90000000-0000-0000-0000-000000000002'

set local role authenticated;
select pg_temp.qui(:'P');
select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme graphiques', 'Tori', 'Aizan', 'Cyran') ->> 'ferme_id' as ferme \gset
-- Nouvelle ferme en attente : validation LEPUS simulée (voir 11_adhesion.sql)
reset role; update public.fermes set statut = 'active' where id = :'ferme'; set local role authenticated;
insert into public.membres_ferme (ferme_id, profil_id, role) values (:'ferme', :'AN', 'animalier');

-- Historique : lot de 10 lapins il y a 20 jours, 2 morts il y a 3 jours, 3 vendus hier
reset role;
insert into public.lots (id, ferme_id, code, date_constitution, race_id)
select '90000000-0000-0000-0000-0000000000c1', :'ferme', '001', current_date - 20, id
from public.races where code = 'HYB' and organisation_id is null;
insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, dest_lot_id, motif)
values (:'ferme', current_date - 20, 'reprise_historique', 10, '90000000-0000-0000-0000-0000000000c1', 'Test');
set local role authenticated;
\set LOT '90000000-0000-0000-0000-0000000000c1'
select public.rpc_enregistrer_mortalite(gen_random_uuid(), :'ferme', 'lot', :'LOT', current_date - 3, 2, 'maladie');
select public.rpc_enregistrer_vente(gen_random_uuid(), :'ferme', jsonb_build_object('date_vente', current_date - 1,
  'lignes', jsonb_build_array(jsonb_build_object('type_produit', 'lapin_vif', 'lot_id', :'LOT', 'quantite', 3, 'montant', 15000))));

select public.rpc_series(:'ferme', current_date - 27, current_date) as s \gset
select pg_temp.verifier(:'s'::jsonb ->> 'pas' = 'semaine' and jsonb_array_length(:'s'::jsonb -> 'points') between 4 and 5
  and (:'s'::jsonb -> 'points' -> 0 ->> 'debut')::date = current_date - 27
  and (:'s'::jsonb -> 'points' -> -1 ->> 'fin')::date = current_date,
  'Séries sur 4 semaines : pas hebdomadaire, première période commence au début demandé, dernière finit aujourd''hui');
select pg_temp.verifier((:'s'::jsonb -> 'points' -> 0 ->> 'engraissement')::int = 0
  and (:'s'::jsonb -> 'points' -> -1 ->> 'engraissement')::int = 5
  and (select sum((x ->> 'morts_engraissement')::int) from jsonb_array_elements(:'s'::jsonb -> 'points') x) = 2
  and (select sum((x ->> 'entrees_jeunes')::int) from jsonb_array_elements(:'s'::jsonb -> 'points') x) = 10
  and (select sum((x ->> 'lapins_vendus')::int) from jsonb_array_elements(:'s'::jsonb -> 'points') x) = 3
  and (select sum((x ->> 'ventes')::numeric) from jsonb_array_elements(:'s'::jsonb -> 'points') x) = 15000,
  'Séries : effectif 0 → 5 (10 entrés, 2 morts, 3 vendus), ventes 15 000');
select pg_temp.verifier(public.rpc_series(:'ferme', current_date - 365, current_date) ->> 'pas' = 'mois'
  and jsonb_array_length(public.rpc_series(:'ferme', current_date - 365, current_date) -> 'points') = 13,
  'Séries sur un an : pas mensuel, 13 mois entamés');

select pg_temp.qui(:'AN');
select pg_temp.verifier(not (public.rpc_series(:'ferme', current_date - 27, current_date) -> 'points' -> 0 ? 'ventes')
  and (public.rpc_series(:'ferme', current_date - 27, current_date) ->> 'finances')::boolean = false
  and public.rpc_series(:'ferme', current_date - 27, current_date) -> 'points' -> 0 ? 'morts_engraissement',
  'Séries : l''animalier voit l''élevage, pas les ventes ni les charges');
select pg_temp.doit_echouer(format($$select public.rpc_series(%L, current_date, current_date - 1)$$, :'ferme'),
  'PERIODE_INVALIDE', 'Séries : période inversée refusée');
select pg_temp.doit_echouer(format($$select public.rpc_series(%L, current_date - 2000, current_date, 'semaine')$$, :'ferme'),
  'PERIODE_TROP_LONGUE', 'Séries : trop de points refusé');
select pg_temp.doit_echouer(format($$select public.rpc_series(%L, current_date - 10, current_date, 'jour')$$, :'ferme'),
  'PAS_INVALIDE', 'Séries : pas inconnu refusé');

rollback;
\echo 'Vérification des séries terminée : transaction annulée, aucune donnée conservée.'
