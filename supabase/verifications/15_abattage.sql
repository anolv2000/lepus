-- =====================================================================
-- LEPUS 2 — Vérification de l'abattage et du congélateur
-- Lot prêt (alerte, tâche), abattage (sortie du lot, carcasses, dépense,
-- rendement), délai d'attente, vente de viande au kg (ordre des dates
-- limites), annulation de vente, pertes, annulation d'abattage, droits.
-- Transaction annulée : aucune donnée conservée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/15_abattage.sql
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

-- ---------------------------------------------------------------------
-- 1. Lot prêt pour l'abattage
-- ---------------------------------------------------------------------
select pg_temp.verifier((select pret and poids_moyen_kg = 2.6 and poids_abattage = 2.5 from public.v_lots_abattage where lot_id = :'L1'),
  'Lot 001 prêt : dernière pesée 2,6 kg ≥ 2,5 kg (paramètre standard)');
select lepus.controle_quotidien(:'ferme') is not null as ok \gset
select pg_temp.verifier(exists (select 1 from public.alertes where ferme_id = :'ferme' and type = 'pret_abattage'
                                and objet_id = :'L1' and statut = 'active' and message like 'Lot 001 : 2.6 kg%'),
  'Alerte « prêt pour l''abattage » créée');
select pg_temp.verifier(exists (select 1 from public.taches where ferme_id = :'ferme' and type = 'abattage'
                                and objet_id = :'L1' and statut = 'a_faire' and titre = 'Abattage du lot 001'),
  'Tâche « Abattage du lot 001 » créée');
select lepus.controle_quotidien(:'ferme') is not null as ok \gset
select pg_temp.verifier((select count(*) from public.taches where objet_id = :'L1' and type = 'abattage') = 1,
  'Pas de tâche en double au contrôle suivant');

-- ---------------------------------------------------------------------
-- 2. Droits et contrôles
-- ---------------------------------------------------------------------
set local role authenticated;
select pg_temp.qui(:'CPT');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_abattage(gen_random_uuid(), %L,
  '{"lot_id": "%s", "nombre": 2, "poids_carcasses_kg": 2.6}')$$, :'ferme', :'L1'), 'ACCES_REFUSE', 'Un comptable n''abat pas');
select pg_temp.qui(:'AN');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_abattage(gen_random_uuid(), %L,
  '{"lot_id": "%s", "nombre": 11, "poids_carcasses_kg": 14}')$$, :'ferme', :'L1'), 'EFFECTIF_INSUFFISANT', 'Pas plus que l''effectif du lot');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_abattage(gen_random_uuid(), %L,
  '{"lot_id": "%s", "nombre": 2, "poids_carcasses": [1.3]}')$$, :'ferme', :'L1'), 'POIDS_CARCASSES', 'Un poids par carcasse');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_abattage(gen_random_uuid(), %L,
  '{"lot_id": "%s", "nombre": 2, "poids_carcasses_kg": 2.6, "poids_vif_kg": 2}')$$, :'ferme', :'L1'), 'POIDS_INCOHERENT',
  'Le poids vif dépasse le poids des carcasses');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_abattage(gen_random_uuid(), %L,
  '{"lot_id": "%s", "nombre": 2, "poids_carcasses_kg": 2.6}')$$, :'ferme', :'L2'), 'DELAI_ATTENTE',
  'Lot sous délai d''attente : abattage refusé');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_abattage(gen_random_uuid(), %L,
  '{"lot_id": "%s", "nombre": 2, "poids_carcasses_kg": 2.6, "motif_derogation": "test"}')$$, :'ferme', :'L2'), 'ACCES_REFUSE',
  'Dérogation au délai d''attente : pas pour l''animalier');

-- ---------------------------------------------------------------------
-- 3. Abattage : 6 lapins du lot 001, poids de chaque carcasse, coût
-- ---------------------------------------------------------------------
select public.rpc_enregistrer_abattage(gen_random_uuid(), :'ferme', jsonb_build_object(
  'lot_id', :'L1', 'nombre', 6, 'date_abattage', current_date - 1, 'poids_vif_kg', 15.6,
  'poids_carcasses', jsonb_build_array(1.30, 1.25, 1.40, 1.35, 1.30, 1.20), 'cout', 3000)) as a1 \gset
select (:'a1'::jsonb ->> 'abattage_id') as a1_id \gset
select pg_temp.verifier(:'a1'::jsonb ->> 'code' = 'AB-' || to_char(current_date - 1, 'YYYY') || '-001'
  and (:'a1'::jsonb ->> 'poids_carcasses_kg')::numeric = 7.8 and (:'a1'::jsonb ->> 'rendement')::numeric = 0.5
  and (:'a1'::jsonb ->> 'reste_lot')::int = 4,
  'Abattage AB-AAAA-001 : 6 carcasses, 7,8 kg, rendement 50 %, 4 lapins restent dans le lot');
select pg_temp.verifier(lepus.effectif('lot', :'L1', null) = 4
  and (select abattus = 6 and effectif = 4 from public.v_effectif_lot where lot_id = :'L1'),
  'Les lapins abattus sortent du lot (colonne « abattus »)');
select pg_temp.verifier((select count(*) = 6 and min(poids_kg) = 1.20 and max(poids_kg) = 1.40
                                and bool_and(date_limite = current_date - 1 + 180)
                         from public.carcasses where abattage_id = :'a1_id' and statut = 'stock'),
  'Six carcasses au congélateur, chacune avec son poids, date limite à 180 jours');
reset role;
select pg_temp.verifier((select dl.categorie_code = 'abattage' and dl.montant = 3000 and d.statut_paiement = 'payee'
                         from public.abattages a join public.depenses d on d.id = a.depense_id
                         join public.depense_lignes dl on dl.depense_id = d.id where a.id = :'a1_id'),
  'Le coût de l''abattage est une dépense payée « Abattage et conditionnement »');
select pg_temp.verifier((select statut from public.taches where objet_id = :'L1' and type = 'abattage') = 'faite',
  'La tâche d''abattage est faite');

-- Deuxième abattage (4 derniers lapins, poids total réparti, date limite plus proche)
set local role authenticated;
select pg_temp.qui(:'P');
select public.rpc_enregistrer_abattage(gen_random_uuid(), :'ferme', jsonb_build_object(
  'lot_id', :'L1', 'nombre', 4, 'poids_carcasses_kg', 5, 'date_limite', current_date + 20)) as a2 \gset
select (:'a2'::jsonb ->> 'abattage_id') as a2_id \gset
reset role;
select pg_temp.verifier((select statut = 'cloture' from public.lots where id = :'L1'), 'Lot vide : clôturé');
select pg_temp.verifier((select sum(poids_kg) = 5 and count(*) = 4 from public.carcasses where abattage_id = :'a2_id'),
  'Poids total réparti entre les 4 carcasses (somme exacte)');
select lepus.controle_quotidien(:'ferme') is not null as ok \gset
select pg_temp.verifier(exists (select 1 from public.alertes where type = 'peremption_carcasses' and objet_id = :'a2_id'
                                and statut = 'active' and gravite = 'attention'),
  'Alerte : carcasses à vendre avant leur date limite (sous 30 jours)');
select pg_temp.verifier(exists (select 1 from public.alertes where type = 'pret_abattage' and objet_id = :'L1' and statut = 'resolue'),
  'Alerte « prêt pour l''abattage » résolue (lot vide)');

-- ---------------------------------------------------------------------
-- 4. Vente de viande au kg : les carcasses les plus proches de leur date limite d'abord
-- ---------------------------------------------------------------------
set local role authenticated;
select pg_temp.qui(:'CPT');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_vente(gen_random_uuid(), %L, jsonb_build_object(
  'lignes', jsonb_build_array(jsonb_build_object('type_produit', 'viande', 'quantite', 11, 'prix_unitaire', 4000, 'montant', 0,
  'prix_au_kg', true))))$$, :'ferme'), 'STOCK_CARCASSES', 'Pas plus de carcasses que le congélateur n''en contient');
select public.rpc_enregistrer_vente(gen_random_uuid(), :'ferme', jsonb_build_object(
  'client_nom', 'Restaurant Lapin d''Or',
  'lignes', jsonb_build_array(jsonb_build_object('type_produit', 'viande', 'quantite', 5, 'prix_unitaire', 4000,
                                                 'montant', 0, 'prix_au_kg', true)),
  'encaissement', jsonb_build_object('montant', 10000))) as v1 \gset
select (:'v1'::jsonb ->> 'vente_id') as v1_id \gset
select pg_temp.verifier((:'v1'::jsonb ->> 'montant')::numeric = 25200 and (:'v1'::jsonb ->> 'reste_du')::numeric = 15200,
  'Vente au kg : 4 carcasses du 2e abattage (5 kg) + 1 du 1er (1,30 kg) = 6,3 kg × 4 000 = 25 200 FCFA');
reset role;
select pg_temp.verifier((select count(*) filter (where abattage_id = :'a2_id') = 4 and count(*) = 5
                         from public.carcasses where statut = 'vendue'),
  'Les 4 carcasses à date limite la plus proche sortent en premier');
select pg_temp.verifier((select poids_total_kg = 6.3 from public.vente_lignes where vente_id = :'v1_id'),
  'Poids réel des carcasses enregistré sur la ligne');
select pg_temp.verifier((select en_stock = 5 and vendues = 1 from public.v_abattages where abattage_id = :'a1_id'),
  'Congélateur : 5 carcasses restent du 1er abattage');

-- Annulation de la vente : retour au congélateur
set local role authenticated;
select pg_temp.qui(:'P');
select public.rpc_annuler_vente(gen_random_uuid(), :'v1_id', 'Erreur de saisie') is not null as ok \gset
reset role;
select pg_temp.verifier((select count(*) from public.carcasses where statut = 'stock' and annule_le is null) = 10,
  'Vente annulée : les 5 carcasses reviennent au congélateur');

-- ---------------------------------------------------------------------
-- 5. Pertes et annulation d'abattage
-- ---------------------------------------------------------------------
set local role authenticated;
select pg_temp.qui(:'AN');
select pg_temp.doit_echouer(format($$select public.rpc_perte_carcasses(gen_random_uuid(), %L, 2, '  ')$$, :'a2_id'),
  'MOTIF_REQUIS', 'Perte : motif obligatoire');
select public.rpc_perte_carcasses(gen_random_uuid(), :'a2_id', 1, 'Coupure de courant') ->> 'reste' as reste \gset
select pg_temp.verifier(:'reste'::int = 3, 'Perte d''une carcasse : 3 restent de cet abattage');
select pg_temp.qui(:'P');
select pg_temp.doit_echouer(format($$select public.rpc_annuler_abattage(gen_random_uuid(), %L, 'erreur')$$, :'a2_id'),
  'CARCASSES_SORTIES', 'Abattage avec une carcasse sortie : pas d''annulation');
select public.rpc_annuler_abattage(gen_random_uuid(), :'a1_id', 'Saisi deux fois') is not null as ok \gset
reset role;
select pg_temp.verifier(lepus.effectif('lot', :'L1', null) = 6 and (select statut = 'actif' from public.lots where id = :'L1'),
  'Abattage annulé : les 6 lapins reviennent, le lot rouvre');
select pg_temp.verifier((select annule_le is not null from public.depenses
                         where id = (select depense_id from public.abattages where id = :'a1_id')),
  'Sa dépense est annulée aussi');
select pg_temp.verifier(not exists (select 1 from public.v_carcasses_stock where abattage_id = :'a1_id'),
  'Ses carcasses ne sont plus au congélateur');

-- Lecture : tous les membres voient le congélateur, personne n'écrit directement
set local role authenticated;
select pg_temp.qui(:'CONS');
select pg_temp.verifier((select count(*) from public.v_carcasses_stock) = 3, 'Consultation : lit le congélateur');
select pg_temp.doit_echouer(format($$update public.carcasses set poids_kg = 9 where abattage_id = %L$$, :'a2_id'),
  'permission denied', 'Pas de modification directe des carcasses');

-- Paramètre en kg
select pg_temp.qui(:'P');
select pg_temp.doit_echouer(format($$select public.rpc_modifier_parametre(%L, 'poids_abattage', 0)$$, :'ferme'),
  'VALEUR_INVALIDE', 'Poids d''abattage : supérieur à 0');
select public.rpc_modifier_parametre(:'ferme', 'poids_abattage', 2.8) ->> 'valeur' as v \gset
select pg_temp.verifier(:'v'::numeric = 2.8, 'Poids d''abattage modifié pour la ferme (2,8 kg)');

rollback;
