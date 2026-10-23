-- =====================================================================
-- LEPUS 2 — Vérification santé et stock (phase 3, étape 4)
-- Intervenant par défaut, rappels de soin, investigations de mortalité,
-- actions correctives, et parcours de stock utilisés par les écrans.
-- Ferme fictive, transaction annulée à la fin : aucune donnée conservée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/05_sante_stock.sql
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
grant execute on function lepus.stock_disponible(uuid, uuid) to authenticated;   -- lecture, le temps du test

-- Comptes
insert into auth.users (id) values
  ('50000000-0000-0000-0000-000000000001'), ('50000000-0000-0000-0000-000000000002'),
  ('50000000-0000-0000-0000-000000000003'), ('50000000-0000-0000-0000-000000000004');
insert into public.profils (id, nom, prenom) values
  ('50000000-0000-0000-0000-000000000002', 'Animalier', 'Sans fiche'),
  ('50000000-0000-0000-0000-000000000003', 'Agent', 'Santé'),
  ('50000000-0000-0000-0000-000000000004', 'Lecteur', 'Seul');
\set P    '50000000-0000-0000-0000-000000000001'
\set AN   '50000000-0000-0000-0000-000000000002'
\set AG   '50000000-0000-0000-0000-000000000003'
\set CONS '50000000-0000-0000-0000-000000000004'

set local role authenticated;
select pg_temp.qui(:'P');
select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme santé', 'Tori', 'Aizan', 'Cyran') ->> 'ferme_id' as ferme \gset
-- Nouvelle ferme en attente : validation LEPUS simulée (voir 11_adhesion.sql)
reset role; update public.fermes set statut = 'active' where id = :'ferme'; set local role authenticated;
insert into public.membres_ferme (ferme_id, profil_id, role) values
  (:'ferme', :'AN', 'animalier'), (:'ferme', :'AG', 'agent_sante'), (:'ferme', :'CONS', 'consultation');

-- Personnel : le propriétaire et l'agent ont une fiche reliée ; l'animalier n'en a pas ; un vétérinaire externe
insert into public.personnel (ferme_id, profil_id, nom, prenom, fonction_code, type_contrat_code, date_debut)
values (:'ferme', :'P', 'Aizan', 'Cyran', 'proprietaire', 'autre', current_date - 100)
returning id as pers_p \gset
insert into public.personnel (ferme_id, profil_id, nom, prenom, fonction_code, type_contrat_code, date_debut)
values (:'ferme', :'AG', 'Santé', 'Agent', 'agent_sante', 'salarie', current_date - 100)
returning id as pers_ag \gset
insert into public.personnel (ferme_id, nom, prenom, fonction_code, type_contrat_code, date_debut)
values (:'ferme', 'Véto', 'Docteur', 'prestataire', 'veterinaire_externe', current_date - 100)
returning id as pers_veto \gset

-- Produits (créés par le propriétaire, autorisé par RLS)
insert into public.produits (ferme_id, nom, categorie, unite_stock, seuil_min, suivi_peremption, delai_attente_jours)
values (:'ferme', 'Vaccin test', 'vaccin', 'dose', 5, true, 7) returning id as vaccin \gset
insert into public.produits (ferme_id, nom, categorie, destination, unite_stock, unite_achat, facteur_achat, seuil_min)
values (:'ferme', 'Granulés test', 'aliment', 'engraissement', 'kg', 'sac', 25, 20) returning id as granules \gset

select pg_temp.qui(:'AN');
select pg_temp.doit_echouer(format($$insert into public.produits (ferme_id, nom, categorie, unite_stock)
  values (%L, 'Produit animalier', 'consommable', 'piece')$$, :'ferme'), 'row-level security',
  'Produit : l''animalier ne peut pas créer de produit');

-- Achat (dépense → entrée en stock avec lot de fabrication)
select pg_temp.qui(:'P');
select public.rpc_enregistrer_depense(gen_random_uuid(), :'ferme', jsonb_build_object('lignes', jsonb_build_array(
  jsonb_build_object('categorie_code', 'sante', 'produit_id', :'vaccin', 'quantite', 20, 'montant', 20000,
                     'numero_lot', 'L1', 'date_peremption', current_date + 60),
  jsonb_build_object('categorie_code', 'aliments', 'produit_id', :'granules', 'quantite', 4, 'unite', 'sac', 'montant', 40000))));
select pg_temp.verifier(lepus.stock_disponible(:'vaccin') = 20 and lepus.stock_disponible(:'granules') = 100,
  'Achat : 20 doses de vaccin et 4 sacs = 100 kg de granulés en stock');

-- Lot de 10 lapins (créé directement, hors sujet de ce test)
reset role;
insert into public.lots (id, ferme_id, code, date_constitution, race_id)
select '50000000-0000-0000-0000-0000000000c1', :'ferme', '001', current_date - 20, id
from public.races where code = 'HYB' and organisation_id is null;
insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, dest_lot_id, motif)
values (:'ferme', current_date - 20, 'reprise_historique', 10, '50000000-0000-0000-0000-0000000000c1', 'Test');
set local role authenticated;
\set LOT '50000000-0000-0000-0000-0000000000c1'

-- ---------------------------------------------------------------------
-- 1. Intervenants
-- ---------------------------------------------------------------------
select pg_temp.qui(:'AN');
select pg_temp.verifier((select count(*) = 3 and not bool_or(moi) from public.rpc_intervenants(:'ferme')),
  'Intervenants : l''animalier voit les 3 fiches actives (sans en être une)');
select pg_temp.qui(:'AG');
select pg_temp.verifier((select moi and personnel_id = :'pers_ag' from public.rpc_intervenants(:'ferme') limit 1),
  'Intervenants : l''agent voit sa propre fiche en premier');
select pg_temp.verifier(not exists (select 1 from information_schema.columns
                                    where table_schema = 'public' and table_name = 'rpc_intervenants'
                                      and column_name = 'salaire_base')
  and (select string_agg(parameter_name, ',' order by ordinal_position) from information_schema.parameters p
       join information_schema.routines r using (specific_schema, specific_name)
       where r.routine_name = 'rpc_intervenants' and p.parameter_mode = 'OUT') = 'personnel_id,nom_complet,fonction_code,moi',
  'Intervenants : aucune colonne de salaire renvoyée');
reset role;
select pg_temp.qui(null::uuid);
set local role anon;
select pg_temp.doit_echouer(format('select * from public.rpc_intervenants(%L)', :'ferme'), 'permission denied',
  'Intervenants : refusé sans connexion');
reset role;
set local role authenticated;

-- ---------------------------------------------------------------------
-- 2. Soins : intervenant par défaut, délai d'attente, rappel
-- ---------------------------------------------------------------------
select pg_temp.qui(:'AN');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_intervention(gen_random_uuid(), %L,
  jsonb_build_object('type_code', 'vaccin', 'lot_id', %L, 'nb_sujets', 10))$$, :'ferme', :'LOT'),
  'INTERVENANT_REQUIS', 'Soin : compte sans fiche du personnel et intervenant non choisi');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_intervention(gen_random_uuid(), %L,
  jsonb_build_object('lot_id', %L, 'intervenant_id', %L))$$, :'ferme', :'LOT', :'pers_ag'),
  'TYPE_REQUIS', 'Soin : type obligatoire');

select public.rpc_enregistrer_intervention(gen_random_uuid(), :'ferme', jsonb_build_object(
  'type_code', 'vaccin', 'lot_id', :'LOT', 'nb_sujets', 10, 'produit_id', :'vaccin', 'quantite_produit', 10,
  'dose', '1 dose par lapin', 'intervenant_id', :'pers_ag', 'date_rappel', current_date + 14)) as soin1 \gset
select (:'soin1'::jsonb ->> 'intervention_id') as soin1_id \gset
select pg_temp.verifier(
  (select intervenant_id = :'pers_ag' and fin_delai_attente = current_date + 7 and cout = 10000
   from public.interventions_sanitaires where id = :'soin1_id')
  and lepus.stock_disponible(:'vaccin') = 10,
  'Soin par l''animalier pour l''agent : 10 doses sorties (10 000 FCFA), vente interdite 7 jours');
select pg_temp.verifier(
  exists (select 1 from public.alertes where ferme_id = :'ferme' and type = 'delai_attente' and objet_id = :'LOT')
  and exists (select 1 from public.taches where objet_id = :'soin1_id' and type = 'soin' and statut = 'a_faire'
              and echeance = current_date + 14),
  'Soin : alerte de délai d''attente et tâche de rappel à J+14');

select pg_temp.qui(:'AG');
select public.rpc_enregistrer_intervention(gen_random_uuid(), :'ferme', jsonb_build_object(
  'type_code', 'curatif', 'lot_id', :'LOT', 'nb_sujets', 2, 'symptomes', 'diarrhée')) ->> 'intervention_id' as soin2 \gset
select pg_temp.verifier((select intervenant_id = :'pers_ag' from public.interventions_sanitaires where id = :'soin2'),
  'Soin sans intervenant choisi : la fiche du compte connecté est retenue');

select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_intervention(gen_random_uuid(), %L,
  jsonb_build_object('type_code', 'vaccin', 'rappel_de', gen_random_uuid()))$$, :'ferme'),
  'SOIN_INTROUVABLE', 'Rappel : soin d''origine inconnu');

select public.rpc_enregistrer_intervention(gen_random_uuid(), :'ferme', jsonb_build_object(
  'type_code', 'vaccin', 'lot_id', :'LOT', 'nb_sujets', 10, 'produit_id', :'vaccin', 'quantite_produit', 10,
  'rappel_de', :'soin1_id'));
select pg_temp.verifier(
  (select rappel_fait from public.interventions_sanitaires where id = :'soin1_id')
  and (select statut = 'faite' from public.taches where objet_id = :'soin1_id' and type = 'soin'),
  'Rappel réalisé : soin d''origine marqué « rappel fait », tâche close');
select pg_temp.verifier(lepus.stock_disponible(:'vaccin') = 0
  and exists (select 1 from public.alertes where ferme_id = :'ferme' and type = 'stock_bas'
              and objet_id = :'vaccin' and statut = 'active'),
  'Rappel : stock de vaccin épuisé, alerte de stock bas');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_intervention(gen_random_uuid(), %L,
  jsonb_build_object('type_code', 'vaccin', 'lot_id', %L, 'produit_id', %L, 'quantite_produit', 1))$$,
  :'ferme', :'LOT', :'vaccin'), 'STOCK_INSUFFISANT', 'Soin : refusé quand le produit manque');

-- ---------------------------------------------------------------------
-- 3. Investigations de mortalité
-- ---------------------------------------------------------------------
select pg_temp.qui(:'AN');
select public.rpc_enregistrer_mortalite(gen_random_uuid(), :'ferme', 'lot', :'LOT', current_date, 3, 'maladie');
select id as alerte_mort from public.alertes
where ferme_id = :'ferme' and type = 'mortalite_anormale' and objet_id = :'LOT' and statut = 'active' limit 1 \gset
select pg_temp.verifier(:'alerte_mort' is not null, 'Mortalité : 3 décès le même jour → alerte critique');

select pg_temp.doit_echouer(format($$select public.rpc_ouvrir_investigation(gen_random_uuid(), %L,
  jsonb_build_object('perimetre', 'lot', 'lot_id', %L))$$, :'ferme', :'LOT'),
  'ACCES_REFUSE', 'Investigation : l''animalier ne peut pas en ouvrir');

select pg_temp.qui(:'AG');
select pg_temp.doit_echouer(format($$select public.rpc_ouvrir_investigation(gen_random_uuid(), %L,
  jsonb_build_object('perimetre', 'cage'))$$, :'ferme'), 'PERIMETRE_INVALIDE', 'Investigation : périmètre inconnu');
select pg_temp.doit_echouer(format($$select public.rpc_ouvrir_investigation(gen_random_uuid(), %L,
  jsonb_build_object('perimetre', 'lot', 'lot_id', gen_random_uuid()))$$, :'ferme'),
  'SUJET_INTROUVABLE', 'Investigation : lot d''une autre ferme ou inexistant');

select gen_random_uuid() as op_inv \gset
select public.rpc_ouvrir_investigation(:'op_inv', :'ferme', jsonb_build_object(
  'perimetre', 'lot', 'lot_id', :'LOT', 'alerte_id', :'alerte_mort', 'hypotheses', 'Coccidiose ?')) as inv \gset
select (:'inv'::jsonb ->> 'investigation_id') as inv_id \gset
select pg_temp.verifier(:'inv'::jsonb ->> 'code' = 'INV-' || to_char(current_date, 'YYYY') || '-001'
  and (:'inv'::jsonb ->> 'mortalites_rattachees')::int = 1
  and (select declencheur = 'alerte' and responsable_id = :'pers_ag' and statut = 'ouverte'
       from public.investigations_mortalite where id = :'inv_id'),
  'Investigation ouverte depuis l''alerte : code INV-AAAA-001, décès du lot rattaché, agent responsable');
select pg_temp.verifier(public.rpc_ouvrir_investigation(:'op_inv', :'ferme', '{}') ->> 'investigation_id' = :'inv_id',
  'Investigation : le rejeu de la même opération renvoie le même résultat');
select pg_temp.doit_echouer(format($$select public.rpc_ouvrir_investigation(gen_random_uuid(), %L,
  jsonb_build_object('perimetre', 'lot', 'lot_id', %L))$$, :'ferme', :'LOT'),
  'INVESTIGATION_EN_COURS', 'Investigation : pas deux investigations ouvertes sur le même lot');

select pg_temp.qui(:'P');
select public.rpc_ouvrir_investigation(gen_random_uuid(), :'ferme', jsonb_build_object('perimetre', 'ferme')) as inv2 \gset
select pg_temp.verifier(:'inv2'::jsonb ->> 'code' = 'INV-' || to_char(current_date, 'YYYY') || '-002'
  and (:'inv2'::jsonb ->> 'mortalites_rattachees')::int = 0,
  'Investigation ferme : code suivant, décès déjà rattachés non repris');

select pg_temp.qui(:'AG');
select public.rpc_suivre_investigation(gen_random_uuid(), :'ferme', :'inv_id', 'Coccidiose', 'Coproscopie envoyée');
select pg_temp.verifier((select statut = 'en_cours' and examens = 'Coproscopie envoyée'
                         from public.investigations_mortalite where id = :'inv_id'),
  'Investigation suivie : hypothèses et examens enregistrés, statut « en cours »');

-- Actions correctives
select pg_temp.doit_echouer(format($$select public.rpc_ajouter_action_corrective(gen_random_uuid(), %L,
  jsonb_build_object('investigation_id', %L, 'echeance', current_date))$$, :'ferme', :'inv_id'),
  'DESCRIPTION_REQUISE', 'Action corrective : description obligatoire');
select public.rpc_ajouter_action_corrective(gen_random_uuid(), :'ferme', jsonb_build_object(
  'investigation_id', :'inv_id', 'description', 'Désinfecter les cages', 'echeance', current_date - 1)) ->> 'action_id' as act1 \gset
select public.rpc_ajouter_action_corrective(gen_random_uuid(), :'ferme', jsonb_build_object(
  'investigation_id', :'inv_id', 'description', 'Changer de fournisseur', 'echeance', current_date + 10,
  'responsable_id', :'pers_veto')) ->> 'action_id' as act2 \gset
select public.rpc_actualiser_alertes(:'ferme');
select pg_temp.verifier(exists (select 1 from public.alertes where type = 'action_corrective_retard'
                                and objet_id = :'act1' and statut = 'active'),
  'Action corrective échue hier : alerte de retard au contrôle quotidien');
select public.rpc_suivre_action_corrective(gen_random_uuid(), :'ferme', :'act1', 'faite', 'Cages désinfectées');
select public.rpc_actualiser_alertes(:'ferme');
select pg_temp.verifier((select statut = 'faite' and faite_le = current_date from public.actions_correctives where id = :'act1')
  and not exists (select 1 from public.alertes where type = 'action_corrective_retard'
                  and objet_id = :'act1' and statut <> 'resolue'),
  'Action faite : date enregistrée, alerte de retard résolue');
select pg_temp.doit_echouer(format($$select public.rpc_suivre_action_corrective(gen_random_uuid(), %L, %L, 'abandonnee')$$,
  :'ferme', :'act2'), 'MOTIF_REQUIS', 'Action abandonnée : explication obligatoire');
select pg_temp.doit_echouer(format($$select public.rpc_suivre_action_corrective(gen_random_uuid(), %L, %L, 'en_cours')$$,
  :'ferme', :'act1'), 'ACTION_TERMINEE', 'Action déjà faite : plus modifiable');

-- Clôture
select pg_temp.doit_echouer(format($$select public.rpc_cloturer_investigation(gen_random_uuid(), %L, %L, 'maladie', ' ')$$,
  :'ferme', :'inv_id'), 'CONCLUSION_REQUISE', 'Clôture : conclusion obligatoire');
select pg_temp.doit_echouer(format($$select public.rpc_cloturer_investigation(gen_random_uuid(), %L, %L, 'virus_x', 'ok')$$,
  :'ferme', :'inv_id'), 'CAUSE_INVALIDE', 'Clôture : cause hors liste refusée');
select public.rpc_cloturer_investigation(gen_random_uuid(), :'ferme', :'inv_id', 'maladie',
  'Coccidiose confirmée, traitement du lot') as clos \gset
select pg_temp.verifier((:'clos'::jsonb ->> 'alertes_resolues')::int = 1
  and (:'clos'::jsonb ->> 'actions_ouvertes')::int = 1
  and (select statut from public.alertes where id = :'alerte_mort') = 'resolue'
  and (select statut = 'close' and close_le = current_date from public.investigations_mortalite where id = :'inv_id'),
  'Clôture : alerte de mortalité résolue, 1 action encore ouverte signalée');
select pg_temp.doit_echouer(format($$select public.rpc_cloturer_investigation(gen_random_uuid(), %L, %L, 'maladie', 'bis')$$,
  :'ferme', :'inv_id'), 'INVESTIGATION_CLOSE', 'Clôture : impossible deux fois');
select pg_temp.doit_echouer(format($$select public.rpc_suivre_investigation(gen_random_uuid(), %L, %L, 'x', 'y')$$,
  :'ferme', :'inv_id'), 'INVESTIGATION_CLOSE', 'Investigation close : plus modifiable');
select public.rpc_suivre_action_corrective(gen_random_uuid(), :'ferme', :'act2', 'abandonnee', 'Fournisseur unique dans la zone');
select pg_temp.verifier((select statut = 'abandonnee' and faite_le is null from public.actions_correctives where id = :'act2'),
  'Action abandonnée avec explication après la clôture');

select pg_temp.qui(:'CONS');
select pg_temp.verifier((select count(*) = 2 from public.investigations_mortalite where ferme_id = :'ferme')
  and (select count(*) = 2 from public.actions_correctives where ferme_id = :'ferme'),
  'Consultation : lit les investigations et les actions');
select pg_temp.doit_echouer(format($$select public.rpc_ajouter_action_corrective(gen_random_uuid(), %L,
  jsonb_build_object('investigation_id', %L, 'description', 'x', 'echeance', current_date))$$, :'ferme', :'inv_id'),
  'ACCES_REFUSE', 'Consultation : ne peut rien saisir');

-- ---------------------------------------------------------------------
-- 4. Stock : ration en sacs, perte, inventaire
-- ---------------------------------------------------------------------
select pg_temp.qui(:'AN');
select public.rpc_mouvement_stock(gen_random_uuid(), :'ferme', 'ration', jsonb_build_object(
  'moment', 'matin', 'cible', 'lot', 'lot_id', :'LOT',
  'lignes', jsonb_build_array(jsonb_build_object('produit_id', :'granules', 'quantite', 1, 'unite', 'sac'))));
select pg_temp.verifier(lepus.stock_disponible(:'granules') = 75, 'Ration : 1 sac distribué au lot = 25 kg sortis');
select pg_temp.doit_echouer(format($$select public.rpc_mouvement_stock(gen_random_uuid(), %L, 'perte',
  jsonb_build_object('produit_id', %L, 'quantite', 2))$$, :'ferme', :'granules'), 'MOTIF_REQUIS', 'Perte : motif obligatoire');
select public.rpc_mouvement_stock(gen_random_uuid(), :'ferme', 'perte',
  jsonb_build_object('produit_id', :'granules', 'quantite', 2, 'motif', 'Sac mouillé'));
select pg_temp.doit_echouer(format($$select public.rpc_mouvement_stock(gen_random_uuid(), %L, 'inventaire',
  jsonb_build_object('lignes', jsonb_build_array(jsonb_build_object('produit_id', %L, 'quantite_comptee', 70))))$$,
  :'ferme', :'granules'), 'ACCES_REFUSE', 'Inventaire : réservé au responsable');
select pg_temp.qui(:'P');
select public.rpc_mouvement_stock(gen_random_uuid(), :'ferme', 'inventaire', jsonb_build_object(
  'lignes', jsonb_build_array(jsonb_build_object('produit_id', :'granules', 'quantite_comptee', 70))));
select pg_temp.verifier(lepus.stock_disponible(:'granules') = 70
  and exists (select 1 from public.mouvements_stock where produit_id = :'granules' and type = 'ajustement_moins'
              and quantite = 3),
  'Inventaire : 73 kg attendus, 70 comptés → ajustement de −3 kg');
select pg_temp.verifier((select quantite = 70 and sous_seuil = false from public.v_stock where produit_id = :'granules')
  and (select quantite = 0 and sous_seuil from public.v_stock where produit_id = :'vaccin'),
  'Vue du stock lue par l''écran : quantités et seuils à jour');

-- Aliment servi par erreur : annulation par son auteur (stock rétabli), refusée à un autre membre
select pg_temp.qui(:'AN');
select public.rpc_mouvement_stock(gen_random_uuid(), :'ferme', 'ration', jsonb_build_object(
  'moment', 'soir', 'cible', 'engraissement',
  'lignes', jsonb_build_array(jsonb_build_object('produit_id', :'granules', 'quantite', 1, 'unite', 'sac'))));
select id as servi from public.mouvements_stock
where produit_id = :'granules' and type = 'distribution' and moment = 'soir' and annule_le is null \gset
select pg_temp.verifier(lepus.stock_disponible(:'granules') = 45, 'Aliments servis : 1 sac le soir → 45 kg en stock');
select pg_temp.qui(:'CONS');
select pg_temp.doit_echouer(format($$select public.rpc_annuler_operation(gen_random_uuid(), 'mouvement_stock', %L, 'erreur')$$,
  :'servi'), 'ACCES_REFUSE', 'Aliments servis : un autre membre ne peut pas annuler la saisie');
select pg_temp.qui(:'AN');
select public.rpc_annuler_operation(gen_random_uuid(), 'mouvement_stock', :'servi', 'Saisi deux fois');
select pg_temp.verifier(lepus.stock_disponible(:'granules') = 70
  and (select annule_le is not null and motif_annulation = 'Saisi deux fois' from public.mouvements_stock where id = :'servi'),
  'Aliments servis : annulé par son auteur, stock rétabli, ligne conservée avec le motif');

rollback;
\echo 'Vérification santé et stock terminée : transaction annulée, aucune donnée conservée.'
