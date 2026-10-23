-- =====================================================================
-- LEPUS 2 — Vérification ventes et dépenses (phase 3, étape 5a)
-- Vente en une saisie (tout ou rien), numérotation, délai d'attente,
-- encaissements, annulation, clients/fournisseurs, dépenses à régler,
-- vues lues par les écrans. Transaction annulée : aucune donnée conservée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/06_ventes_depenses.sql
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
  ('60000000-0000-0000-0000-000000000001'), ('60000000-0000-0000-0000-000000000002'),
  ('60000000-0000-0000-0000-000000000003'), ('60000000-0000-0000-0000-000000000004'),
  ('60000000-0000-0000-0000-000000000005');
insert into public.profils (id, nom, prenom) values
  ('60000000-0000-0000-0000-000000000002', 'Responsable', 'Élevage'),
  ('60000000-0000-0000-0000-000000000003', 'Comptable', 'Test'),
  ('60000000-0000-0000-0000-000000000004', 'Animalier', 'Test'),
  ('60000000-0000-0000-0000-000000000005', 'Lecteur', 'Seul');
\set P    '60000000-0000-0000-0000-000000000001'
\set RE   '60000000-0000-0000-0000-000000000002'
\set CPT  '60000000-0000-0000-0000-000000000003'
\set AN   '60000000-0000-0000-0000-000000000004'
\set CONS '60000000-0000-0000-0000-000000000005'

set local role authenticated;
select pg_temp.qui(:'P');
select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme ventes', 'Tori', 'Aizan', 'Cyran') ->> 'ferme_id' as ferme \gset
-- Nouvelle ferme en attente : validation LEPUS simulée (voir 11_adhesion.sql)
reset role; update public.fermes set statut = 'active' where id = :'ferme'; set local role authenticated;
insert into public.membres_ferme (ferme_id, profil_id, role) values
  (:'ferme', :'RE', 'responsable_elevage'), (:'ferme', :'CPT', 'comptable'),
  (:'ferme', :'AN', 'animalier'), (:'ferme', :'CONS', 'consultation');
insert into public.personnel (ferme_id, profil_id, nom, prenom, fonction_code, type_contrat_code, date_debut)
values (:'ferme', :'P', 'Aizan', 'Cyran', 'proprietaire', 'autre', current_date - 100) returning id as pers \gset

-- Lot de 10 lapins (créé directement)
reset role;
insert into public.lots (id, ferme_id, code, date_constitution, race_id)
select '60000000-0000-0000-0000-0000000000c1', :'ferme', '001', current_date - 60, id
from public.races where code = 'HYB' and organisation_id is null;
insert into public.lots (id, ferme_id, code, date_constitution, race_id)
select '60000000-0000-0000-0000-0000000000c2', :'ferme', '002', current_date - 60, id
from public.races where code = 'HYB' and organisation_id is null;
insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, dest_lot_id, motif) values
  (:'ferme', current_date - 60, 'reprise_historique', 10, '60000000-0000-0000-0000-0000000000c1', 'Test'),
  (:'ferme', current_date - 60, 'reprise_historique', 4, '60000000-0000-0000-0000-0000000000c2', 'Test');
set local role authenticated;
\set L1 '60000000-0000-0000-0000-0000000000c1'
\set L2 '60000000-0000-0000-0000-0000000000c2'

-- ---------------------------------------------------------------------
-- 1. Clients et fournisseurs
-- ---------------------------------------------------------------------
select pg_temp.qui(:'CPT');
select public.rpc_tiers(:'ferme', 'Maman Sika', '97000000', true, false) as sika \gset
select public.rpc_tiers(:'ferme', '  maman SIKA ', null, false, true) as sika2 \gset
select pg_temp.verifier(:'sika2' = :'sika'
  and (select est_client and est_fournisseur and telephone = '97000000' from public.tiers where id = :'sika'),
  'Tiers : même nom (casse, espaces) → même fiche, devient aussi fournisseur, téléphone conservé');
select pg_temp.doit_echouer(format($$select public.rpc_tiers(%L, 'X', null, false, false)$$, :'ferme'),
  'TYPE_TIERS_REQUIS', 'Tiers : client ou fournisseur obligatoire');
select pg_temp.qui(:'AN');
select pg_temp.doit_echouer(format($$select public.rpc_tiers(%L, 'Client animalier', null, true, false)$$, :'ferme'),
  'ACCES_REFUSE', 'Tiers : l''animalier ne crée pas de client');

-- ---------------------------------------------------------------------
-- 2. Vente en une saisie
-- ---------------------------------------------------------------------
select pg_temp.qui(:'CPT');
select public.rpc_enregistrer_vente(gen_random_uuid(), :'ferme', jsonb_build_object(
  'client_nom', 'Restaurant Le Lapin d''Or', 'client_telephone', '96000000',
  'lignes', jsonb_build_array(
    jsonb_build_object('type_produit', 'lapin_vif', 'lot_id', :'L1', 'quantite', 3, 'poids_total_kg', 7.5, 'prix_unitaire', 5000),
    jsonb_build_object('type_produit', 'fumier', 'quantite', 2, 'prix_unitaire', 1500)),
  'encaissement', jsonb_build_object('montant', 10000, 'mode_paiement_code', 'mobile_money'))) as v1 \gset
select (:'v1'::jsonb ->> 'vente_id') as v1_id \gset
select pg_temp.verifier(:'v1'::jsonb ->> 'code' = 'V-' || to_char(current_date, 'YYYY') || '-0001'
  and (:'v1'::jsonb ->> 'montant')::numeric = 18000 and (:'v1'::jsonb ->> 'lapins_sortis')::int = 3
  and (:'v1'::jsonb ->> 'reste_du')::numeric = 8000,
  'Vente : numéro V-AAAA-0001, 3 lapins + 2 sacs de fumier = 18 000 FCFA, 10 000 reçus, reste 8 000');
select pg_temp.verifier(lepus.effectif('lot', :'L1', null) = 7
  and (select statut = 'validee' and client_nom = 'Restaurant Le Lapin d''Or' and encaisse = 10000 and reste_du = 8000
       and lapins = 3 from public.v_ventes where vente_id = :'v1_id'),
  'Vente validée : lot 001 passe à 7 lapins ; nouveau client créé ; vue v_ventes à jour');

select gen_random_uuid() as op_v2 \gset
select public.rpc_enregistrer_vente(:'op_v2', :'ferme', jsonb_build_object(
  'client_id', :'sika',
  'lignes', jsonb_build_array(jsonb_build_object('type_produit', 'lapin_vif', 'lot_id', :'L2', 'quantite', 4, 'montant', 18000)),
  'encaissement', jsonb_build_object('montant', 18000))) as v2 \gset
select pg_temp.verifier(:'v2'::jsonb ->> 'code' like '%-0002' and (:'v2'::jsonb ->> 'reste_du')::numeric = 0
  and (select statut = 'cloture' from public.lots where id = :'L2'),
  'Deuxième vente : numéro suivant, payée comptant, lot 002 vidé et clôturé');
select pg_temp.verifier(public.rpc_enregistrer_vente(:'op_v2', :'ferme', '{}') ->> 'code' = :'v2'::jsonb ->> 'code'
  and (select count(*) = 2 from public.ventes where ferme_id = :'ferme'),
  'Vente : rejouer la même opération ne crée pas de doublon');

select count(*) as nb_ventes from public.ventes where ferme_id = :'ferme' \gset
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_vente(gen_random_uuid(), %L, jsonb_build_object(
  'lignes', jsonb_build_array(jsonb_build_object('type_produit', 'lapin_vif', 'lot_id', %L, 'quantite', 50, 'montant', 1))))$$,
  :'ferme', :'L1'), 'EFFECTIF_INSUFFISANT', 'Vente : plus de lapins que le lot n''en compte');
select pg_temp.verifier((select count(*) from public.ventes where ferme_id = :'ferme') = :nb_ventes,
  'Vente refusée : rien n''est enregistré (ni vente, ni ligne, ni numéro consommé)');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_vente(gen_random_uuid(), %L, jsonb_build_object(
  'lignes', jsonb_build_array(jsonb_build_object('type_produit', 'lapin_vif', 'lot_id', %L, 'quantite', 1))))$$,
  :'ferme', :'L1'), 'MONTANT_REQUIS', 'Vente : prix ou montant obligatoire');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_vente(gen_random_uuid(), %L, jsonb_build_object(
  'lignes', jsonb_build_array(jsonb_build_object('type_produit', 'lapin_vif', 'quantite', 1, 'montant', 5000))))$$,
  :'ferme'), 'vente_lignes', 'Vente : un lapin vendu doit venir d''un lot, d''une portée ou d''un animal');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_vente(gen_random_uuid(), %L, jsonb_build_object(
  'lignes', jsonb_build_array(jsonb_build_object('type_produit', 'fumier', 'quantite', 1, 'montant', 1500)),
  'encaissement', jsonb_build_object('montant', 2000)))$$, :'ferme'),
  'MONTANT_SUPERIEUR_AU_DU', 'Vente : paiement reçu supérieur au total refusé');

-- Délai d'attente : refus, dérogation réservée au propriétaire / administrateur / comptable
select pg_temp.qui(:'P');
select public.rpc_enregistrer_intervention(gen_random_uuid(), :'ferme', jsonb_build_object(
  'type_code', 'curatif', 'lot_id', :'L1', 'nb_sujets', 7, 'diagnostic', 'test'));
reset role;
update public.interventions_sanitaires set fin_delai_attente = current_date + 5 where lot_id = :'L1';
set local role authenticated;
select pg_temp.qui(:'RE');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_vente(gen_random_uuid(), %L, jsonb_build_object(
  'lignes', jsonb_build_array(jsonb_build_object('type_produit', 'lapin_vif', 'lot_id', %L, 'quantite', 1, 'montant', 5000))))$$,
  :'ferme', :'L1'), 'DELAI_ATTENTE', 'Vente : lot sous délai d''attente refusé');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_vente(gen_random_uuid(), %L, jsonb_build_object(
  'motif_derogation', 'client informé',
  'lignes', jsonb_build_array(jsonb_build_object('type_produit', 'lapin_vif', 'lot_id', %L, 'quantite', 1, 'montant', 5000))))$$,
  :'ferme', :'L1'), 'ACCES_REFUSE', 'Dérogation : refusée au responsable d''élevage');
select pg_temp.verifier(public.rpc_enregistrer_vente(gen_random_uuid(), :'ferme', jsonb_build_object(
  'lignes', jsonb_build_array(jsonb_build_object('type_produit', 'reproducteur', 'lot_id', :'L1', 'quantite', 1, 'montant', 15000))))
  ->> 'statut' = 'validee', 'Délai d''attente : la vente comme reproducteur reste permise');

select pg_temp.qui(:'AN');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_vente(gen_random_uuid(), %L, jsonb_build_object(
  'lignes', jsonb_build_array(jsonb_build_object('type_produit', 'fumier', 'quantite', 1, 'montant', 1500))))$$, :'ferme'),
  'ACCES_REFUSE', 'Vente : l''animalier ne vend pas');
select pg_temp.verifier((select count(*) = 0 from public.v_ventes where ferme_id = :'ferme'),
  'Vue v_ventes : l''animalier ne voit pas les ventes');
select pg_temp.qui(:'CONS');
select pg_temp.verifier((select count(*) = 3 from public.v_ventes where ferme_id = :'ferme'),
  'Vue v_ventes : la consultation voit les 3 ventes');

-- Encaissement du reste, annulation
select pg_temp.qui(:'CPT');
select pg_temp.doit_echouer(format($$select public.rpc_encaisser(gen_random_uuid(), %L, 9000, 'especes', current_date, %L)$$,
  :'ferme', :'v1_id'), 'MONTANT_SUPERIEUR_AU_DU', 'Encaissement : pas plus que le reste dû');
select public.rpc_encaisser(gen_random_uuid(), :'ferme', 8000, 'especes', current_date, :'v1_id');
select pg_temp.verifier((select reste_du = 0 and encaisse = 18000 from public.v_ventes where vente_id = :'v1_id'),
  'Encaissement du reste : vente soldée');
select pg_temp.qui(:'RE');
select pg_temp.doit_echouer(format($$select public.rpc_annuler_vente(gen_random_uuid(), %L, 'erreur')$$, :'v1_id'),
  'ACCES_REFUSE', 'Annulation d''une vente : refusée au responsable d''élevage');
select pg_temp.qui(:'CPT');
select pg_temp.doit_echouer(format($$select public.rpc_annuler_vente(gen_random_uuid(), %L, ' ')$$, :'v1_id'),
  'MOTIF_REQUIS', 'Annulation d''une vente : motif obligatoire');
select public.rpc_annuler_vente(gen_random_uuid(), :'v1_id', 'Client a rendu les lapins') as annul \gset
select pg_temp.verifier((:'annul'::jsonb ->> 'montant_encaisse_a_rembourser')::numeric = 18000
  and lepus.effectif('lot', :'L1', null) = 9
  and (select statut = 'annulee' and reste_du = 0 from public.v_ventes where vente_id = :'v1_id'),
  'Vente annulée : les 3 lapins reviennent dans le lot (9), 18 000 FCFA à rembourser signalés, vente gardée « annulée »');

-- ---------------------------------------------------------------------
-- 3. Dépenses : fournisseur, à payer puis réglée, vue des lignes
-- ---------------------------------------------------------------------
select public.rpc_tiers(:'ferme', 'Quincaillerie Tori', null, false, true) as quinc \gset
select public.rpc_enregistrer_depense(gen_random_uuid(), :'ferme', jsonb_build_object(
  'fournisseur_id', :'quinc', 'statut_paiement', 'a_payer', 'mode_paiement_code', 'autre', 'reference_facture', 'F-12',
  'lignes', jsonb_build_array(
    jsonb_build_object('categorie_code', 'materiel', 'description', 'Abreuvoirs', 'quantite', 10, 'prix_unitaire', 1500, 'montant', 15000),
    jsonb_build_object('categorie_code', 'transport', 'description', 'Livraison', 'montant', 2000)))) ->> 'depense_id' as dep \gset
select pg_temp.verifier((select count(*) = 2 and sum(montant) = 17000 and bool_and(fournisseur_nom = 'Quincaillerie Tori')
                                and bool_and(statut_paiement = 'a_payer')
                         from public.v_depense_lignes where depense_id = :'dep'),
  'Dépense à payer : 2 lignes, 17 000 FCFA, fournisseur lu dans la vue v_depense_lignes');
select pg_temp.doit_echouer(format($$select public.rpc_regler_depense(gen_random_uuid(), %L, %L, 'bitcoin')$$, :'ferme', :'dep'),
  'MODE_PAIEMENT_INVALIDE', 'Règlement : mode de paiement inconnu refusé');
select public.rpc_regler_depense(gen_random_uuid(), :'ferme', :'dep', 'especes');
select pg_temp.verifier((select statut_paiement = 'payee' and mode_paiement_code = 'especes' from public.depenses where id = :'dep'),
  'Dépense réglée : statut « payée », mode enregistré');
select pg_temp.doit_echouer(format($$select public.rpc_regler_depense(gen_random_uuid(), %L, %L, 'especes')$$, :'ferme', :'dep'),
  'DEPENSE_DEJA_PAYEE', 'Règlement : impossible deux fois');
select pg_temp.qui(:'AN');
select pg_temp.verifier((select count(*) = 0 from public.v_depense_lignes where ferme_id = :'ferme'),
  'Vue v_depense_lignes : l''animalier ne voit pas les dépenses');
select pg_temp.doit_echouer(format($$select public.rpc_regler_depense(gen_random_uuid(), %L, %L, 'especes')$$, :'ferme', :'dep'),
  'ACCES_REFUSE', 'Règlement : refusé à l''animalier');

rollback;
\echo 'Vérification ventes et dépenses terminée : transaction annulée, aucune donnée conservée.'
