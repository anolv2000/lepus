-- =====================================================================
-- LEPUS 2 — Vérification des fonctions de saisie (étape 3)
-- Rejoue un cycle complet comme le feront les téléphones : inscription,
-- animaux, saillie → palpation → mise bas → pesées → adoption → décès →
-- sevrage → sélection d'un reproducteur, stocks, soin avec délai d'attente,
-- vente, encaissement, paie. Chaque appel se fait sous l'identité et le
-- rôle de l'utilisateur concerné. Transaction annulée à la fin.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/02_rpc_cycle.sql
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
-- Outils de lecture internes, ouverts le temps du test (annulé à la fin)
grant execute on function lepus.effectif(text, uuid, date), lepus.stock_disponible(uuid, uuid), lepus.cout_moyen(uuid) to authenticated;

-- Comptes (créés par Supabase Auth en réalité)
insert into auth.users (id) values
  ('10000000-0000-0000-0000-000000000001'), ('10000000-0000-0000-0000-000000000003'),
  ('10000000-0000-0000-0000-000000000004'), ('10000000-0000-0000-0000-000000000005');
insert into public.profils (id, nom, prenom) values
  ('10000000-0000-0000-0000-000000000003', 'Animalier', 'Test'),
  ('10000000-0000-0000-0000-000000000004', 'Comptable', 'Test'),
  ('10000000-0000-0000-0000-000000000005', 'Consultation', 'Test');

\set P '10000000-0000-0000-0000-000000000001'
\set AN '10000000-0000-0000-0000-000000000003'
\set CPT '10000000-0000-0000-0000-000000000004'
\set CONS '10000000-0000-0000-0000-000000000005'

set local role authenticated;

-- ---------------------------------------------------------------------
-- Inscription du propriétaire et configuration de la ferme
-- ---------------------------------------------------------------------
select pg_temp.qui(:'P');
select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme Bénin Lapin', 'Tori-Bossito', 'Aizan', 'Cyran') ->> 'ferme_id' as ferme \gset
-- Nouvelle ferme en attente : validation LEPUS simulée (voir 11_adhesion.sql)
reset role; update public.fermes set statut = 'active' where id = :'ferme'; set local role authenticated;
select pg_temp.verifier(lepus.role_dans(:'ferme') = 'proprietaire', 'Inscription : ferme créée, l''inscrit en est propriétaire');

insert into public.membres_ferme (ferme_id, profil_id, role) values
  (:'ferme', :'AN', 'animalier'), (:'ferme', :'CPT', 'comptable'), (:'ferme', :'CONS', 'consultation');
insert into public.couleurs_boucle (ferme_id, nom, couleur_affichage, race_id)
select :'ferme', 'Jaune', '#E8C547', id from public.races where code = 'HYB' and organisation_id is null
returning id as jaune \gset
insert into public.couleurs_boucle (ferme_id, nom, race_id)
select :'ferme', 'Bleu', id from public.races where code = 'NZW' and organisation_id is null
returning id as bleu \gset

select public.rpc_enregistrer_animal(gen_random_uuid(), :'ferme', jsonb_build_object(
  'code', 'J-A016', 'couleur_boucle_id', :'jaune', 'sexe', 'F', 'date_naissance', '2025-09-01',
  'origine', 'achete', 'date_entree', '2025-11-01')) ->> 'animal_id' as f1 \gset
select public.rpc_enregistrer_animal(gen_random_uuid(), :'ferme', jsonb_build_object(
  'code', 'J-A010', 'couleur_boucle_id', :'jaune', 'sexe', 'F', 'date_naissance', '2025-09-02',
  'origine', 'achete', 'date_entree', '2025-11-01')) ->> 'animal_id' as f2 \gset
select public.rpc_enregistrer_animal(gen_random_uuid(), :'ferme', jsonb_build_object(
  'code', 'B-021', 'couleur_boucle_id', :'bleu', 'sexe', 'M', 'date_naissance', '2025-09-16',
  'origine', 'achete', 'date_entree', '2025-11-01')) ->> 'animal_id' as m1 \gset
select public.rpc_enregistrer_animal(gen_random_uuid(), :'ferme', jsonb_build_object(
  'code', 'A086', 'couleur_boucle_id', :'jaune', 'sexe', 'F', 'date_naissance', '2026-06-01',
  'origine', 'achete', 'date_entree', '2026-08-19')) ->> 'animal_id' as jeune \gset

select pg_temp.verifier((select r.code = 'NZW' from public.animaux a join public.races r on r.id = a.race_id where a.id = :'m1'),
  'Boucle bleue → race Néo-Zélandais pré-remplie');
select pg_temp.verifier((select count(*) = 4 from public.mouvements_effectif where type = 'achat'),
  'Chaque achat crée son entrée dans le registre des effectifs');

-- ---------------------------------------------------------------------
-- Saillie → palpation → mise bas (animalier)
-- ---------------------------------------------------------------------
select pg_temp.qui(:'AN');
select public.rpc_enregistrer_saillie(gen_random_uuid(), :'ferme', :'f1', :'m1', '2026-08-12') as r_saillie \gset
select (:'r_saillie'::jsonb ->> 'saillie_id') as s1 \gset
select pg_temp.verifier((:'r_saillie'::jsonb ->> 'date_palpation_suggeree') = '2026-08-24'
  and exists (select 1 from public.taches where objet_id = :'s1' and type = 'palpation' and echeance = '2026-08-24'),
  'Saillie : palpation suggérée le 24/08 et tâche de rappel créée pour le jour J');

select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_saillie(gen_random_uuid(), %L, %L, %L, '2026-08-20')$$,
  :'ferme', :'f1', :'m1'), 'GESTATION_EN_COURS', 'Deuxième saillie pendant une gestation refusée');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_saillie(gen_random_uuid(), %L, %L, %L, '2026-08-25')$$,
  :'ferme', :'jeune', :'m1'), 'FEMELLE_TROP_JEUNE', 'Femelle de moins de 5 mois refusée (cas A092)');

select public.rpc_enregistrer_palpation(gen_random_uuid(), :'s1', '2026-08-24', 'positive') ->> 'date_mise_bas_suggeree' as mb \gset
select pg_temp.verifier(:'mb' = '2026-09-12'
  and exists (select 1 from public.taches where objet_id = :'s1' and type = 'mise_bas' and statut = 'a_faire')
  and exists (select 1 from public.taches where objet_id = :'s1' and type = 'palpation' and statut = 'faite'),
  'Palpation positive : mise bas suggérée le 12/09, tâche de palpation close');

\set op_mb 'aaaaaaaa-0000-0000-0000-000000000001'
select public.rpc_enregistrer_mise_bas(:'op_mb', :'s1', '2026-09-13', 8, 1) ->> 'portee_id' as p1 \gset
select public.rpc_enregistrer_mise_bas(:'op_mb', :'s1', '2026-09-13', 8, 1) ->> 'portee_id' as p1_rejeu \gset
select pg_temp.verifier(:'p1' = :'p1_rejeu' and (select count(*) = 1 from public.portees),
  'Mise bas renvoyée deux fois (coupure réseau) : une seule portée créée');
select pg_temp.verifier((select count(*) = 4 from public.taches where objet_id = :'p1' and type = 'pesee')
  and exists (select 1 from public.taches where objet_id = :'p1' and type = 'sevrage' and echeance = '2026-10-13'),
  'Mise bas : 4 pesées hebdomadaires et le sevrage (J+30) planifiés');
select pg_temp.verifier(lepus.effectif('portee', :'p1') = 8, 'Portée créée liée à la saillie, 8 lapereaux vivants');

select public.rpc_enregistrer_saillie(gen_random_uuid(), :'ferme', :'f2', :'m1', '2026-08-12') ->> 'saillie_id' as s2 \gset
select public.rpc_enregistrer_palpation(gen_random_uuid(), :'s2', '2026-08-24', 'positive');
select public.rpc_enregistrer_mise_bas(gen_random_uuid(), :'s2', '2026-09-13', 4, 0) ->> 'portee_id' as p2 \gset

-- ---------------------------------------------------------------------
-- Pesée hebdomadaire, adoption, décès, comptage
-- ---------------------------------------------------------------------
select public.rpc_controler_portee(gen_random_uuid(), :'p1', '2026-09-20', 8, 1250, 'g') as ctrl \gset
select pg_temp.verifier((:'ctrl'::jsonb -> 'pesee' ->> 'poids_total_kg')::numeric = 1.25
  and (select statut = 'faite' from public.taches where objet_id = :'p1' and type = 'pesee' order by echeance limit 1),
  'Pesée saisie en grammes (1 250 g) enregistrée en kg (1,25), tâche J+7 close');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_pesee(gen_random_uuid(), %L, 'portee', %L, '2026-09-27', 6, 344, 'kg')$$,
  :'ferme', :'p1'), 'POIDS_INVRAISEMBLABLE', 'Pesée de 344 kg pour 6 lapereaux refusée');

select public.rpc_transferer(gen_random_uuid(), :'ferme', 'adoption', :'p1', :'p2', 2, '2026-09-15', 'portee_nombreuse');
select pg_temp.verifier(lepus.effectif('portee', :'p1') = 6 and lepus.effectif('portee', :'p2') = 6,
  'Adoption : 2 lapereaux confiés à J-A010 → 6 et 6');

select public.rpc_enregistrer_mortalite(gen_random_uuid(), :'ferme', 'portee', :'p1', '2026-09-22', 1, 'maladie');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_mortalite(gen_random_uuid(), %L, 'portee', %L, '2026-09-23', 10, 'maladie')$$,
  :'ferme', :'p1'), 'EFFECTIF_INSUFFISANT', 'Décès de 10 lapereaux dans une portée qui en compte 5 refusé');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_mortalite(gen_random_uuid(), %L, 'portee', %L, '2026-09-01', 1, 'maladie')$$,
  :'ferme', :'p1'), 'DATE_AVANT_GROUPE', 'Décès daté avant la naissance de la portée refusé (incident « lot 004 »)');

select public.rpc_controler_portee(gen_random_uuid(), :'p1', '2026-09-27', 4) ->> 'ecart' as ecart \gset
select pg_temp.verifier(:'ecart'::int = -1
  and exists (select 1 from public.alertes where objet_id = :'p1' and type = 'ecart_comptage' and statut = 'active'),
  'Comptage de 4 pour 5 attendus : alerte « écart de comptage », effectif non modifié en silence');

-- ---------------------------------------------------------------------
-- Sevrage vers un lot, sélection d'un futur reproducteur
-- ---------------------------------------------------------------------
select public.rpc_sevrer_portee(gen_random_uuid(), :'p1', '2026-10-13',
  '[{"nouveau_lot_code": "04", "quantite": 5}]') -> 'lots' -> 0 ->> 'lot_id' as lot04 \gset
select public.rpc_sevrer_portee(gen_random_uuid(), :'p2', '2026-10-13',
  jsonb_build_array(jsonb_build_object('lot_id', :'lot04', 'quantite', 6)));
select pg_temp.verifier(lepus.effectif('lot', :'lot04') = 11
  and (select statut = 'sevree' and date_sevrage = '2026-10-13' from public.portees where id = :'p1')
  and (select count(*) = 0 from public.taches where objet_id = :'p1' and statut = 'a_faire'),
  'Sevrage : lot 04 constitué de 2 portées (11 lapins), portées sevrées, tâches restantes closes');

select public.rpc_enregistrer_animal(gen_random_uuid(), :'ferme', jsonb_build_object(
  'code', 'J-A101', 'couleur_boucle_id', :'jaune', 'sexe', 'F', 'source_lot_id', :'lot04',
  'date_naissance', '2026-09-13', 'date_entree', '2026-10-19')) ->> 'animal_id' as selection \gset
select pg_temp.verifier(lepus.effectif('lot', :'lot04') = 10
  and (select categorie = 'futur_reproducteur' and origine = 'ne_ferme' from public.animaux where id = :'selection'),
  'Sélection : J-A101 sort du lot 04 (10 restants) et devient futur reproducteur');

select public.rpc_enregistrer_mortalite(gen_random_uuid(), :'ferme', 'lot', :'lot04', '2026-10-19', 3, 'maladie') ->> 'mortalite_id' as mort_lot \gset
select pg_temp.verifier(exists (select 1 from public.alertes where objet_id = :'lot04' and type = 'mortalite_anormale'
                                and gravite = 'critique'),
  '3 décès le même jour dans le lot 04 : alerte critique de mortalité anormale');

select public.rpc_annuler_operation(gen_random_uuid(), 'mortalite', :'mort_lot', 'Erreur de saisie : 3 lapins retrouvés');
reset role;   -- le journal n'est lisible que du propriétaire et de l'administrateur
select pg_temp.verifier(lepus.effectif('lot', :'lot04') = 10
  and (select count(*) = 1 from public.journal_audit where table_nom = 'mortalites' and action = 'annulation'),
  'L''auteur annule sa saisie dans les 24 h : effectif rétabli, annulation journalisée');
set local role authenticated;

-- ---------------------------------------------------------------------
-- Rôles
-- ---------------------------------------------------------------------
select pg_temp.qui(:'CONS');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_saillie(gen_random_uuid(), %L, %L, %L, '2026-10-19')$$,
  :'ferme', :'f1', :'m1'), 'ACCES_REFUSE', 'Consultation : aucune saisie possible');
select pg_temp.qui(:'AN');
select pg_temp.doit_echouer(format($$select public.rpc_encaisser(gen_random_uuid(), %L, 1000, 'especes')$$, :'ferme'),
  'ACCES_REFUSE', 'Animalier : pas d''encaissement');

-- ---------------------------------------------------------------------
-- Stocks : achat en sacs, ration du jour, médicament avec lot et péremption
-- ---------------------------------------------------------------------
select pg_temp.qui(:'P');
insert into public.produits (ferme_id, nom, categorie, destination, unite_stock, unite_achat, facteur_achat, seuil_min)
values (:'ferme', 'Granulés engraissement', 'aliment', 'engraissement', 'kg', 'sac', 25, 20) returning id as granules \gset
insert into public.produits (ferme_id, nom, categorie, unite_stock, unite_achat, facteur_achat, delai_attente_jours)
values (:'ferme', 'Oxytétracycline', 'medicament', 'ml', 'flacon', 100, 7) returning id as oxy \gset
insert into public.personnel (ferme_id, nom, prenom, fonction_code, type_contrat_code, date_debut, salaire_base, profil_id)
values (:'ferme', 'Saffo', 'Olivier', 'animalier', 'salarie', '2026-01-01', 85000, :'AN') returning id as olivier \gset

select pg_temp.qui(:'CPT');
select public.rpc_enregistrer_depense(gen_random_uuid(), :'ferme', jsonb_build_object(
  'date_depense', current_date - 5, 'mode_paiement_code', 'especes', 'lignes', jsonb_build_array(
    jsonb_build_object('categorie_code', 'aliments', 'produit_id', :'granules', 'quantite', 4, 'unite', 'sac', 'montant', 26000),
    jsonb_build_object('categorie_code', 'sante', 'produit_id', :'oxy', 'quantite', 1, 'unite', 'flacon', 'montant', 5000,
                       'numero_lot', 'L2026-07', 'date_peremption', '2027-01-31'))));
select pg_temp.verifier(lepus.stock_disponible(:'granules') = 100 and lepus.stock_disponible(:'oxy') = 100
  and round(lepus.cout_moyen(:'granules')) = 260,
  'Achat de 4 sacs de 25 kg : 100 kg en stock à 260 FCFA/kg ; flacon de médicament : 100 ml avec son lot');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_depense(gen_random_uuid(), %L,
  '{"lignes":[{"categorie_code":"personnel","description":"Salaire","montant":85000}]}')$$, :'ferme'),
  'CATEGORIE_RESERVEE', 'Salaire saisi comme dépense refusé (passe par la paie)');

select pg_temp.qui(:'AN');
select public.rpc_mouvement_stock(gen_random_uuid(), :'ferme', 'ration', jsonb_build_object(
  'date', current_date - 1, 'moment', 'matin', 'cible', 'lot', 'lot_id', :'lot04',
  'lignes', jsonb_build_array(jsonb_build_object('produit_id', :'granules', 'quantite', 12))));
select pg_temp.verifier(lepus.stock_disponible(:'granules') = 88, 'Ration du matin de 12 kg au lot 04 : stock 88 kg');
select pg_temp.doit_echouer(format($$select public.rpc_mouvement_stock(gen_random_uuid(), %L, 'ration',
  jsonb_build_object('cible', 'engraissement', 'lignes', jsonb_build_array(jsonb_build_object('produit_id', %L, 'quantite', 120))))$$,
  :'ferme', :'granules'), 'STOCK_INSUFFISANT', 'Distribution de 120 kg avec 88 kg en stock refusée');

select public.rpc_enregistrer_intervention(gen_random_uuid(), :'ferme', jsonb_build_object(
  'date_intervention', current_date, 'type_code', 'curatif', 'lot_id', :'lot04', 'nb_sujets', 10,
  'produit_id', :'oxy', 'quantite_produit', 20, 'dose', '1 ml/L d''eau, 5 jours',
  'intervenant_id', :'olivier')) as soin \gset
select pg_temp.verifier((:'soin'::jsonb ->> 'fin_delai_attente')::date = current_date + 7
  and lepus.stock_disponible(:'oxy') = 80
  and (select cout = 1000 from public.interventions_sanitaires where id = (:'soin'::jsonb ->> 'intervention_id')::uuid),
  'Soin du lot 04 : 20 ml sortis du lot de fabrication, coût 1 000 FCFA affecté, délai d''attente de 7 jours');

-- ---------------------------------------------------------------------
-- Vente bloquée par le délai d'attente, encaissement partiel
-- ---------------------------------------------------------------------
select pg_temp.qui(:'CPT');
insert into public.ventes (ferme_id, code, date_vente) values (:'ferme', 'V-2026-0001', current_date) returning id as vente \gset
insert into public.vente_lignes (ferme_id, vente_id, type_produit, lot_id, quantite, prix_unitaire, montant)
values (:'ferme', :'vente', 'lapin_vif', :'lot04', 2, 10000, 20000);
select pg_temp.doit_echouer(format($$select public.rpc_valider_vente(gen_random_uuid(), %L)$$, :'vente'),
  'DELAI_ATTENTE', 'Vente de lapins traités pendant le délai d''attente refusée');
select public.rpc_valider_vente(gen_random_uuid(), :'vente', 'Vente pour élevage, pas pour la consommation');
select pg_temp.verifier(lepus.effectif('lot', :'lot04') = 8
  and (select statut = 'validee' from public.ventes where id = :'vente'),
  'Vente validée avec dérogation motivée : 1 vente, 2 sorties, lot 04 à 8');
select public.rpc_encaisser(gen_random_uuid(), :'ferme', 10000, 'mobile_money', current_date, :'vente') ->> 'reste_du' as reste \gset
select pg_temp.verifier(:'reste'::numeric = 10000, 'Encaissement partiel de 10 000 FCFA : reste dû 10 000 FCFA');
select pg_temp.doit_echouer(format($$select public.rpc_encaisser(gen_random_uuid(), %L, 15000, 'especes', current_date, %L)$$,
  :'ferme', :'vente'), 'MONTANT_SUPERIEUR_AU_DU', 'Encaissement supérieur au reste dû refusé');

-- ---------------------------------------------------------------------
-- Paie : avance, bulletin, validation, paiements partiels
-- ---------------------------------------------------------------------
insert into public.avances_personnel (ferme_id, personnel_id, date_avance, montant, mode_paiement_code)
values (:'ferme', :'olivier', '2026-10-05', 20000, 'especes') returning id as avance \gset
select public.rpc_calculer_bulletin(gen_random_uuid(), :'ferme', :'olivier', '2026-10-01', '2026-10-31',
  '[{"type": "prime", "libelle": "Prime de rendement", "montant": 10000}]',
  jsonb_build_array(jsonb_build_object('avance_id', :'avance', 'montant', 20000))) as bull \gset
select (:'bull'::jsonb ->> 'bulletin_id') as bulletin \gset
select pg_temp.verifier((:'bull'::jsonb ->> 'net_a_payer')::numeric = 75000,
  'Bulletin : 85 000 + prime 10 000 − avance 20 000 = 75 000 FCFA net');
select public.rpc_valider_bulletin(gen_random_uuid(), :'bulletin');
select pg_temp.doit_echouer(format($$select public.rpc_calculer_bulletin(gen_random_uuid(), %L, %L, '2026-10-01', '2026-10-31')$$,
  :'ferme', :'olivier'), 'BULLETIN_VERROUILLE', 'Bulletin validé : recalcul refusé');
select public.rpc_payer_bulletin(gen_random_uuid(), :'bulletin', 50000, 'mobile_money');
select pg_temp.doit_echouer(format($$select public.rpc_payer_bulletin(gen_random_uuid(), %L, 30000, 'especes')$$, :'bulletin'),
  'MONTANT_SUPERIEUR_AU_DU', 'Paiement au-delà du net refusé (reste 25 000)');
select public.rpc_payer_bulletin(gen_random_uuid(), :'bulletin', 25000, 'especes');
select pg_temp.verifier((select statut = 'paye' from public.bulletins_paie where id = :'bulletin')
  and (select count(*) = 2 and sum(montant) = 75000 from public.depense_lignes where categorie_code = 'personnel'),
  'Bulletin payé en 2 fois : 2 dépenses « personnel » créées automatiquement, total 75 000 FCFA');

select pg_temp.qui(:'AN');
select pg_temp.doit_echouer(format($$select public.rpc_calculer_bulletin(gen_random_uuid(), %L, %L, '2026-11-01', '2026-11-30')$$,
  :'ferme', :'olivier'), 'ACCES_REFUSE', 'Animalier : aucun accès à la paie');

-- ---------------------------------------------------------------------
-- Inventaire et tableau des effectifs
-- ---------------------------------------------------------------------
select pg_temp.qui(:'P');
select public.rpc_mouvement_stock(gen_random_uuid(), :'ferme', 'inventaire', jsonb_build_object(
  'date', current_date, 'lignes', jsonb_build_array(jsonb_build_object('produit_id', :'granules', 'quantite_comptee', 80))));
select pg_temp.verifier(lepus.stock_disponible(:'granules') = 80
  and exists (select 1 from public.mouvements_stock where produit_id = :'granules' and type = 'ajustement_moins' and quantite = 8),
  'Inventaire : 80 kg comptés pour 88 attendus → ajustement de −8 kg motivé');

select pg_temp.verifier(
  (select lapins_engraissement = 8 and lapereaux_sous_mere = 0 and femelles_reproductrices = 3
          and males_reproducteurs = 1 and futurs_reproducteurs = 1
   from public.v_effectifs_ferme where ferme_id = :'ferme'),
  'Tableau des effectifs final cohérent (8 en engraissement, 1 futur reproducteur)');
reset role;   -- registre interne, illisible par l'application
select pg_temp.verifier(
  (select count(*) from public.operations_traitees) > 20,
  'Chaque saisie est enregistrée dans le registre anti-doublon');

rollback;
