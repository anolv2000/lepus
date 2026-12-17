-- =====================================================================
-- LEPUS 2 — Vérification : abattage d'un lot avec le seul nombre de lapins
-- Les lapins sortent du lot, rien ne va au congélateur ; tâche et alerte
-- closes ; lot clôturé s'il est vide ; annulation possible ; les poids
-- restent acceptés (carcasses au congélateur comme avant).
-- Transaction annulée : aucune donnée conservée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/21_abattage_nombre.sql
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


select lepus.controle_quotidien(:'ferme') is not null as ok \gset

-- ---------------------------------------------------------------------
-- 1. Abattage avec le seul nombre
-- ---------------------------------------------------------------------
set local role authenticated;
select pg_temp.qui(:'AN');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_abattage(gen_random_uuid(), %L, '{"lot_id": "%s"}')$$, :'ferme', :'L1'),
  'NOMBRE_INVALIDE', 'Le nombre reste obligatoire');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_abattage(gen_random_uuid(), %L, '{"lot_id": "%s", "nombre": 11}')$$, :'ferme', :'L1'),
  'EFFECTIF_INSUFFISANT', 'Pas plus que l''effectif du lot');
select public.rpc_enregistrer_abattage(gen_random_uuid(), :'ferme', jsonb_build_object('lot_id', :'L1', 'nombre', 4)) as a1 \gset
select (:'a1'::jsonb ->> 'abattage_id') as a1_id \gset
reset role;
select pg_temp.verifier((:'a1'::jsonb ->> 'carcasses')::int = 0 and (:'a1'::jsonb ->> 'poids_carcasses_kg') is null
                        and (:'a1'::jsonb ->> 'reste_lot')::int = 6,
  'Abattage de 4 lapins sans poids : 6 restent dans le lot, aucune carcasse');
select pg_temp.verifier(lepus.effectif('lot', :'L1', null) = 6, 'Effectif du lot 001 : 6');
select pg_temp.verifier((select nombre = 4 and poids_carcasses_kg is null and date_abattage = current_date
                         from public.abattages where id = :'a1_id'),
  'Abattage gardé : 4 lapins, date du jour, sans poids');
select pg_temp.verifier(not exists (select 1 from public.carcasses where abattage_id = :'a1_id'),
  'Rien au congélateur');
select pg_temp.verifier((select abattus = 4 from public.v_effectif_lot where lot_id = :'L1'),
  'v_effectif_lot compte 4 abattus');
select pg_temp.verifier((select en_stock = 0 and poids_carcasses_kg is null and rendement is null
                         from public.v_abattages where abattage_id = :'a1_id'),
  'v_abattages lisible sans poids');

-- Le reste du lot : le lot se clôt, la tâche et l'alerte aussi
set local role authenticated;
select pg_temp.qui(:'AN');
select public.rpc_enregistrer_abattage(gen_random_uuid(), :'ferme', jsonb_build_object('lot_id', :'L1', 'nombre', 6)) as a2 \gset
select (:'a2'::jsonb ->> 'abattage_id') as a2_id \gset
reset role;
select pg_temp.verifier((select statut = 'cloture' from public.lots where id = :'L1'), 'Lot vide : clôturé');
select pg_temp.verifier(not exists (select 1 from public.taches where objet_id = :'L1' and type = 'abattage' and statut = 'a_faire'),
  'Tâche d''abattage close');
select pg_temp.verifier(not exists (select 1 from public.alertes where objet_id = :'L1' and type = 'pret_abattage'
                                    and statut in ('active', 'vue')),
  'Alerte « prêt pour l''abattage » résolue');

-- Annulation d'une erreur de saisie
set local role authenticated;
select pg_temp.qui(:'P');
select public.rpc_annuler_abattage(gen_random_uuid(), :'a2_id', 'Erreur de saisie') is not null as ok \gset
reset role;
select pg_temp.verifier(lepus.effectif('lot', :'L1', null) = 6 and (select statut = 'actif' from public.lots where id = :'L1'),
  'Abattage annulé : les 6 lapins reviennent, le lot rouvre');

-- ---------------------------------------------------------------------
-- 2. Les poids restent possibles (congélateur comme avant)
-- ---------------------------------------------------------------------
set local role authenticated;
select pg_temp.qui(:'AN');
select public.rpc_enregistrer_abattage(gen_random_uuid(), :'ferme',
  jsonb_build_object('lot_id', :'L1', 'nombre', 2, 'poids_carcasses_kg', 2.6)) as a3 \gset
reset role;
select pg_temp.verifier((:'a3'::jsonb ->> 'carcasses')::int = 2
                        and (select count(*) from public.carcasses where abattage_id = (:'a3'::jsonb ->> 'abattage_id')::uuid) = 2,
  'Avec un poids total : 2 carcasses au congélateur');
set local role authenticated;
select pg_temp.qui(:'AN');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_abattage(gen_random_uuid(), %L, '{"lot_id": "%s", "nombre": 2, "poids_carcasses_kg": 0}')$$, :'ferme', :'L1'),
  'POIDS_CARCASSES', 'Poids total nul refusé');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_abattage(gen_random_uuid(), %L, '{"lot_id": "%s", "nombre": 2}')$$, :'ferme', :'L2'),
  'DELAI_ATTENTE', 'Délai d''attente toujours contrôlé');

rollback;
