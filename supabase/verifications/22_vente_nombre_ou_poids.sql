-- =====================================================================
-- LEPUS 2 — Vérification : vente au nombre de sujets ou au poids
-- Lapins abattus vendus au poids seul ou au nombre seul (sans effet sur le
-- lot ni le congélateur) ; lapins vivants au poids (le nombre reste requis).
-- Transaction annulée : aucune donnée conservée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/22_vente_nombre_ou_poids.sql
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
grant execute on function lepus.effectif(text, uuid, date) to authenticated;   -- lecture, le temps du test

insert into auth.users (id) values
  ('70000000-0000-0000-0000-000000000001'), ('70000000-0000-0000-0000-000000000002'),
  ('70000000-0000-0000-0000-000000000003'), ('70000000-0000-0000-0000-000000000004');
insert into public.profils (id, nom, prenom) values
  ('70000000-0000-0000-0000-000000000002', 'Animalier', 'Test'),
  ('70000000-0000-0000-0000-000000000003', 'Comptable', 'Test'),
  ('70000000-0000-0000-0000-000000000004', 'Lecteur', 'Seul');
\set P    '70000000-0000-0000-0000-000000000001'
\set AN   '70000000-0000-0000-0000-000000000002'
\set CPT  '70000000-0000-0000-0000-000000000003'
\set CONS '70000000-0000-0000-0000-000000000004'

set local role authenticated;
select pg_temp.qui(:'P');
select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme abattage', 'Tori', 'Aizan', 'Cyran') ->> 'ferme_id' as ferme \gset
reset role; update public.fermes set statut = 'active' where id = :'ferme';
insert into public.membres_ferme (ferme_id, profil_id, role) values
  (:'ferme', :'AN', 'animalier'), (:'ferme', :'CPT', 'comptable'), (:'ferme', :'CONS', 'consultation');
insert into public.personnel (ferme_id, profil_id, nom, prenom, fonction_code, type_contrat_code, date_debut)
values (:'ferme', :'P', 'Aizan', 'Cyran', 'proprietaire', 'autre', current_date - 100) returning id as pers \gset

-- Lot 001 (10 lapins), lot 002 (4 lapins, traité)
insert into public.lots (id, ferme_id, code, date_constitution, race_id)
select '70000000-0000-0000-0000-0000000000c1', :'ferme', '001', current_date - 80, id
from public.races where code = 'HYB' and organisation_id is null;
insert into public.lots (id, ferme_id, code, date_constitution, race_id)
select '70000000-0000-0000-0000-0000000000c2', :'ferme', '002', current_date - 80, id
from public.races where code = 'HYB' and organisation_id is null;
insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, dest_lot_id, motif) values
  (:'ferme', current_date - 80, 'reprise_historique', 10, '70000000-0000-0000-0000-0000000000c1', 'Test'),
  (:'ferme', current_date - 80, 'reprise_historique', 4, '70000000-0000-0000-0000-0000000000c2', 'Test');
\set L1 '70000000-0000-0000-0000-0000000000c1'
\set L2 '70000000-0000-0000-0000-0000000000c2'
insert into public.pesees (ferme_id, lot_id, date_pesee, nb_individus, poids_total_kg) values
  (:'ferme', :'L1', current_date - 10, 10, 22),     -- 2,2 kg : pas encore prêt
  (:'ferme', :'L1', current_date - 1, 10, 26),      -- 2,6 kg : prêt
  (:'ferme', :'L2', current_date - 1, 4, 11);
insert into public.interventions_sanitaires (ferme_id, date_intervention, type_code, nb_sujets, intervenant_id, lot_id,
                                             fin_delai_attente)
values (:'ferme', current_date - 2, 'curatif', 4, :'pers', :'L2', current_date + 5);


set local role authenticated;
select pg_temp.qui(:'CPT');

-- 1. Lapins abattus au poids seul
select public.rpc_enregistrer_vente(gen_random_uuid(), :'ferme', jsonb_build_object(
  'client_nom', 'Maquis du coin',
  'lignes', jsonb_build_array(jsonb_build_object('type_produit', 'lapin_abattu', 'poids_total_kg', 3.5,
                                                 'prix_unitaire', 3000, 'prix_au_kg', true, 'montant', 10500)))) as v1 \gset
reset role;
select pg_temp.verifier((:'v1'::jsonb ->> 'montant')::numeric = 10500 and (:'v1'::jsonb ->> 'lapins_sortis')::int = 0,
  'Lapins abattus au poids : 3,5 kg × 3 000 = 10 500 FCFA, aucun lapin sorti d''un lot');
select pg_temp.verifier((select quantite is null and poids_total_kg = 3.5 from public.vente_lignes
                         where vente_id = (:'v1'::jsonb ->> 'vente_id')::uuid),
  'Ligne enregistrée sans nombre, avec le poids');
select pg_temp.verifier(lepus.effectif('lot', :'L1', null) = 10, 'L''effectif du lot ne bouge pas');

-- 2. Lapins abattus au nombre seul
set local role authenticated;
select pg_temp.qui(:'CPT');
select public.rpc_enregistrer_vente(gen_random_uuid(), :'ferme', jsonb_build_object(
  'lignes', jsonb_build_array(jsonb_build_object('type_produit', 'lapin_abattu', 'quantite', 3,
                                                 'prix_unitaire', 4000, 'montant', 12000)))) as v2 \gset
reset role;
select pg_temp.verifier((:'v2'::jsonb ->> 'montant')::numeric = 12000, 'Lapins abattus au nombre : 3 × 4 000 = 12 000 FCFA');
select pg_temp.verifier(not exists (select 1 from public.carcasses where statut = 'vendue'), 'Le congélateur n''est pas touché');

-- 3. Contrôles
set local role authenticated;
select pg_temp.qui(:'CPT');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_vente(gen_random_uuid(), %L, jsonb_build_object(
  'lignes', jsonb_build_array(jsonb_build_object('type_produit', 'lapin_abattu', 'prix_unitaire', 4000, 'montant', 0))))$$, :'ferme'),
  'vente_lignes_quantite_ou_poids_ck', 'Lapins abattus : le nombre ou le poids est requis');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_vente(gen_random_uuid(), %L, jsonb_build_object(
  'lignes', jsonb_build_array(jsonb_build_object('type_produit', 'lapin_abattu', 'quantite', 1.5, 'prix_unitaire', 4000, 'montant', 6000))))$$, :'ferme'),
  'vente_lignes_lapin_abattu_ck', 'Lapins abattus : nombre entier');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_vente(gen_random_uuid(), %L, jsonb_build_object(
  'lignes', jsonb_build_array(jsonb_build_object('type_produit', 'lapin_vif', 'lot_id', %L, 'poids_total_kg', 5,
  'prix_unitaire', 2000, 'prix_au_kg', true, 'montant', 10000))))$$, :'ferme', :'L1'),
  'vente_lignes_quantite_ou_poids_ck', 'Lapins vivants : le nombre reste obligatoire');

-- 4. Lapins vivants au poids : 2 lapins, 5 kg à 2 000 le kg
select public.rpc_enregistrer_vente(gen_random_uuid(), :'ferme', jsonb_build_object(
  'lignes', jsonb_build_array(jsonb_build_object('type_produit', 'lapin_vif', 'lot_id', :'L1', 'quantite', 2,
                                                 'poids_total_kg', 5, 'prix_unitaire', 5000, 'prix_au_kg', true,
                                                 'montant', 10000)))) as v3 \gset
reset role;
select pg_temp.verifier((:'v3'::jsonb ->> 'montant')::numeric = 10000 and (:'v3'::jsonb ->> 'lapins_sortis')::int = 2
                        and lepus.effectif('lot', :'L1', null) = 8,
  'Lapins vivants au poids : 10 000 FCFA, 2 lapins sortent du lot (8 restent)');
select pg_temp.verifier((select count(*) = 2 from public.v_export_ventes where ferme_id = :'ferme' and "Produit" = 'Lapins abattus'),
  'Export des ventes : produit « Lapins abattus »');

rollback;
