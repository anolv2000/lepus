-- =====================================================================
-- LEPUS 2 — Test de fumée du schéma (étape 1)
-- Rejoue le cycle de production sur une ferme fictive et vérifie que
-- les contraintes refusent les erreurs relevées lors de l'audit.
-- Tout se passe dans une transaction annulée à la fin : aucune trace.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/00_schema_smoke.sql
-- =====================================================================
begin;

create or replace function pg_temp.verifier(p_ok boolean, p_libelle text) returns void
language plpgsql as $$
begin
  if not p_ok then raise exception 'ÉCHEC : %', p_libelle; end if;
  raise notice 'OK  %', p_libelle;
end $$;

-- Doit échouer avec le code d'erreur attendu (dans le message)
create or replace function pg_temp.doit_echouer(p_sql text, p_code text, p_libelle text) returns void
language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if position(p_code in sqlerrm) > 0 or sqlstate = p_code then
      raise notice 'OK  % (refusé : %)', p_libelle, left(sqlerrm, 90);
      return;
    end if;
    raise exception 'ÉCHEC : % — erreur inattendue : % (%)', p_libelle, sqlerrm, sqlstate;
  end;
  raise exception 'ÉCHEC : % — aurait dû être refusé', p_libelle;
end $$;

-- ---------------------------------------------------------------------
-- Ferme fictive
-- ---------------------------------------------------------------------
insert into public.organisations (id, nom) values ('00000000-0000-0000-0000-0000000000a1', 'Org test');
insert into public.fermes (id, organisation_id, nom) values
  ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000a1', 'Ferme A'),
  ('00000000-0000-0000-0000-0000000000f2', '00000000-0000-0000-0000-0000000000a1', 'Ferme B');

insert into public.couleurs_boucle (id, ferme_id, nom, race_id)
select '00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000f1', 'Jaune', id
from public.races where code = 'HYB' and organisation_id is null;

insert into public.animaux (id, ferme_id, code, couleur_boucle_id, sexe, race_id, date_naissance, origine, date_entree, categorie)
select v.id::uuid, '00000000-0000-0000-0000-0000000000f1', v.code, '00000000-0000-0000-0000-0000000000c1',
       v.sexe, r.id, '2025-09-01', 'achete', '2025-11-01', 'reproducteur'
from (values ('00000000-0000-0000-0000-00000000aa01','J-A016','F'),
             ('00000000-0000-0000-0000-00000000aa02','J-A010','F'),
             ('00000000-0000-0000-0000-00000000aa03','B-021','M')) v(id, code, sexe)
cross join public.races r where r.code = 'HYB' and r.organisation_id is null;

select pg_temp.doit_echouer($$insert into public.animaux (ferme_id, code, sexe, race_id, date_naissance, origine, date_entree, categorie)
  select '00000000-0000-0000-0000-0000000000f1', 'A 088', 'F', id, '2026-05-31', 'ne_ferme', '2026-05-31', 'futur_reproducteur' from public.races where code='HYB' and organisation_id is null$$,
  '23514', 'Code de boucle avec espace refusé (« A 088 » → A088)');

select pg_temp.doit_echouer($$insert into public.animaux (ferme_id, code, sexe, race_id, date_naissance, origine, date_entree, categorie, pere_id)
  select '00000000-0000-0000-0000-0000000000f1', 'A088', 'F', id, '2026-05-31', 'ne_ferme', '2026-05-31', 'futur_reproducteur',
         '00000000-0000-0000-0000-00000000aa01' from public.races where code='HYB' and organisation_id is null$$,
  'PERE_NON_MALE', 'Une femelle ne peut pas être enregistrée comme père');

-- ---------------------------------------------------------------------
-- Saillie, palpation, mise bas
-- ---------------------------------------------------------------------
insert into public.saillies (id, ferme_id, femelle_id, male_id, date_saillie) values
  ('00000000-0000-0000-0000-00000000bb01', '00000000-0000-0000-0000-0000000000f1',
   '00000000-0000-0000-0000-00000000aa01', '00000000-0000-0000-0000-00000000aa03', '2026-08-12'),
  ('00000000-0000-0000-0000-00000000bb02', '00000000-0000-0000-0000-0000000000f1',
   '00000000-0000-0000-0000-00000000aa02', '00000000-0000-0000-0000-00000000aa03', '2026-08-12');

select pg_temp.verifier(
  (select date_palpation_suggeree = date '2026-08-24' and date_mise_bas_suggeree is null
   from public.v_saillies where saillie_id = '00000000-0000-0000-0000-00000000bb01'),
  'Palpation suggérée à J+12, mise bas pas encore suggérée');

update public.saillies set date_palpation = '2026-08-24', resultat_palpation = 'positive'
where id in ('00000000-0000-0000-0000-00000000bb01', '00000000-0000-0000-0000-00000000bb02');

select pg_temp.verifier(
  (select date_mise_bas_suggeree = date '2026-09-12' from public.v_saillies
   where saillie_id = '00000000-0000-0000-0000-00000000bb01'),
  'Mise bas suggérée à J+31 après palpation positive');

select pg_temp.doit_echouer($$insert into public.saillies (ferme_id, femelle_id, male_id, date_saillie)
  values ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-00000000aa03', '00000000-0000-0000-0000-00000000aa01', '2026-08-12')$$,
  'FEMELLE_INVALIDE', 'Saillie avec un mâle à la place de la femelle refusée');

select pg_temp.doit_echouer($$insert into public.portees (ferme_id, saillie_id, mere_id, code, date_naissance, nes_vivants, nes_morts)
  values ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-00000000bb01', '00000000-0000-0000-0000-00000000aa01', 'P-X', '2026-08-31', 6, 0)$$,
  'GESTATION_HORS_FENETRE', 'Mise bas à J+19 refusée sans motif (cas SAI-5ed6f7bc)');

insert into public.portees (id, ferme_id, saillie_id, mere_id, code, date_naissance, nes_vivants, nes_morts) values
  ('00000000-0000-0000-0000-00000000cc01', '00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-00000000bb01',
   '00000000-0000-0000-0000-00000000aa01', 'P-J-A016-260913', '2026-09-13', 8, 1),
  ('00000000-0000-0000-0000-00000000cc02', '00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-00000000bb02',
   '00000000-0000-0000-0000-00000000aa02', 'P-J-A010-260913', '2026-09-13', 4, 0);

select pg_temp.doit_echouer($$insert into public.portees (ferme_id, saillie_id, mere_id, code, date_naissance, nes_vivants, nes_morts)
  values ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-00000000bb01', '00000000-0000-0000-0000-00000000aa01', 'P-DOUBLE', '2026-09-13', 3, 0)$$,
  '23505', 'Deuxième portée pour la même saillie refusée');

insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, dest_portee_id) values
  ('00000000-0000-0000-0000-0000000000f1', '2026-09-13', 'naissance', 8, '00000000-0000-0000-0000-00000000cc01'),
  ('00000000-0000-0000-0000-0000000000f1', '2026-09-13', 'naissance', 4, '00000000-0000-0000-0000-00000000cc02');

-- Pesées hebdomadaires (en kg)
insert into public.pesees (ferme_id, portee_id, date_pesee, nb_individus, poids_total_kg) values
  ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-00000000cc01', '2026-09-20', 8, 1.250);

select pg_temp.doit_echouer($$insert into public.pesees (ferme_id, portee_id, date_pesee, nb_individus, poids_total_kg)
  values ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-00000000cc01', '2026-09-27', 6, 344)$$,
  '23514', 'Pesée de 344 « kg » pour 6 lapereaux refusée (grammes saisis en kg)');

-- Adoption : 2 lapereaux de la portée 1 vers la portée 2
select pg_temp.doit_echouer($$insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_portee_id, dest_portee_id)
  values ('00000000-0000-0000-0000-0000000000f1', '2026-09-15', 'adoption', 2, '00000000-0000-0000-0000-00000000cc01', '00000000-0000-0000-0000-00000000cc02')$$,
  '23514', 'Adoption sans motif refusée');
insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_portee_id, dest_portee_id, motif) values
  ('00000000-0000-0000-0000-0000000000f1', '2026-09-15', 'adoption', 2,
   '00000000-0000-0000-0000-00000000cc01', '00000000-0000-0000-0000-00000000cc02', 'portee_nombreuse');

-- Mortalité d'un lapereau dans la portée 1
insert into public.mortalites (id, ferme_id, date_deces, portee_id, quantite, cause_code) values
  ('00000000-0000-0000-0000-00000000dd01', '00000000-0000-0000-0000-0000000000f1', '2026-09-20',
   '00000000-0000-0000-0000-00000000cc01', 1, 'maladie');
insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_portee_id, mortalite_id) values
  ('00000000-0000-0000-0000-0000000000f1', '2026-09-20', 'mortalite', 1,
   '00000000-0000-0000-0000-00000000cc01', '00000000-0000-0000-0000-00000000dd01');
select pg_temp.doit_echouer($$insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_portee_id, mortalite_id)
  values ('00000000-0000-0000-0000-0000000000f1', '2026-09-20', 'mortalite', 1, '00000000-0000-0000-0000-00000000cc01', '00000000-0000-0000-0000-00000000dd01')$$,
  '23505', 'Même décès compté deux fois refusé');

select pg_temp.verifier(
  (select effectif = 5 and adoptions_cedees = 2 and morts = 1 from public.v_effectif_portee
   where portee_id = '00000000-0000-0000-0000-00000000cc01')
  and (select effectif = 6 and adoptions_recues = 2 from public.v_effectif_portee
       where portee_id = '00000000-0000-0000-0000-00000000cc02'),
  'Effectifs après adoption et décès : portée 1 = 8 − 2 − 1 = 5, portée 2 = 4 + 2 = 6');

select pg_temp.verifier(
  (select statut_reproductif = 'allaitante' and lapereaux_sous_mere = 5 from public.v_statut_femelle
   where animal_id = '00000000-0000-0000-0000-00000000aa01'),
  'Statut reproductif déduit : J-A016 allaitante avec 5 lapereaux');

-- Sevrage vers un lot, puis sélection d'un futur reproducteur
insert into public.lots (id, ferme_id, code, date_constitution) values
  ('00000000-0000-0000-0000-00000000ee01', '00000000-0000-0000-0000-0000000000f1', '04', '2026-10-13');
insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_portee_id, dest_lot_id) values
  ('00000000-0000-0000-0000-0000000000f1', '2026-10-13', 'sevrage', 5, '00000000-0000-0000-0000-00000000cc01', '00000000-0000-0000-0000-00000000ee01'),
  ('00000000-0000-0000-0000-0000000000f1', '2026-10-13', 'sevrage', 6, '00000000-0000-0000-0000-00000000cc02', '00000000-0000-0000-0000-00000000ee01');

insert into public.animaux (id, ferme_id, code, couleur_boucle_id, sexe, race_id, date_naissance, origine,
                            portee_origine_id, mere_id, pere_id, date_entree, categorie)
select '00000000-0000-0000-0000-00000000aa10', '00000000-0000-0000-0000-0000000000f1', 'J-A101',
       '00000000-0000-0000-0000-0000000000c1', 'F', id, '2026-09-13', 'ne_ferme',
       '00000000-0000-0000-0000-00000000cc01', '00000000-0000-0000-0000-00000000aa01',
       '00000000-0000-0000-0000-00000000aa03', '2026-10-19', 'futur_reproducteur'
from public.races where code = 'HYB' and organisation_id is null;
insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_lot_id, dest_animal_id) values
  ('00000000-0000-0000-0000-0000000000f1', '2026-10-19', 'selection_reproducteur', 1,
   '00000000-0000-0000-0000-00000000ee01', '00000000-0000-0000-0000-00000000aa10');

select pg_temp.verifier(
  (select effectif = 10 and entrees = 11 and selectionnes = 1 from public.v_effectif_lot
   where lot_id = '00000000-0000-0000-0000-00000000ee01'),
  'Lot 04 : 11 entrés (2 portées), 1 sélectionné comme reproducteur → effectif 10');
select pg_temp.verifier(public.f_effectif('lot', '00000000-0000-0000-0000-00000000ee01', '2026-10-15') = 11,
  'Effectif du lot à une date passée (15/10) = 11');
select pg_temp.verifier(
  (select effectif = 0 from public.v_effectif_portee where portee_id = '00000000-0000-0000-0000-00000000cc01'),
  'Portée 1 vidée par le sevrage');

-- Incident « lot 004 » : un décès ne peut viser un lot que par son identifiant
select pg_temp.doit_echouer($$insert into public.mortalites (ferme_id, date_deces, lot_id, quantite, cause_code)
  values ('00000000-0000-0000-0000-0000000000f1', '2026-08-19', '00000000-0000-0000-0000-0000000000e4', 2, 'maladie')$$,
  '23503', 'Décès rattaché à un lot inexistant refusé');

-- Isolation : une ferme ne peut pas référencer les lignes d'une autre
select pg_temp.doit_echouer($$insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, dest_portee_id)
  values ('00000000-0000-0000-0000-0000000000f2', '2026-09-13', 'naissance', 3, '00000000-0000-0000-0000-00000000cc01')$$,
  '23503', 'Ferme B ne peut pas écrire dans une portée de la ferme A');

-- Combinaison interdite : naissance dans un lot
select pg_temp.doit_echouer($$insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, dest_lot_id)
  values ('00000000-0000-0000-0000-0000000000f1', '2026-09-13', 'naissance', 3, '00000000-0000-0000-0000-00000000ee01')$$,
  '23514', 'Naissance directement dans un lot refusée');

-- ---------------------------------------------------------------------
-- Stocks
-- ---------------------------------------------------------------------
insert into public.produits (id, ferme_id, nom, nom_commercial, categorie, destination, unite_stock, unite_achat, facteur_achat, seuil_min) values
  ('00000000-0000-0000-0000-00000000ff01', '00000000-0000-0000-0000-0000000000f1', 'Granulés engraissement', null,
   'aliment', 'engraissement', 'kg', 'sac', 25, 50),
  ('00000000-0000-0000-0000-00000000ff02', '00000000-0000-0000-0000-0000000000f1', 'Granulés reproducteurs', 'Mère Plus',
   'aliment', 'reproducteurs', 'kg', 'sac', 25, 50);
insert into public.produits (id, ferme_id, nom, categorie, unite_stock, delai_attente_jours) values
  ('00000000-0000-0000-0000-00000000ff03', '00000000-0000-0000-0000-0000000000f1', 'Oxytétracycline', 'medicament', 'ml', 7);

select pg_temp.doit_echouer($$insert into public.produits (ferme_id, nom, categorie, unite_stock)
  values ('00000000-0000-0000-0000-0000000000f1', 'Granules Engraissement', 'aliment', 'kg')$$,
  '23505', 'Doublon « Granules Engraissement » refusé (casse et accents ignorés)');

select pg_temp.verifier((select suivi_peremption from public.produits where id = '00000000-0000-0000-0000-00000000ff03'),
  'Suivi de péremption imposé pour un médicament');

insert into public.mouvements_stock (ferme_id, date_mouvement, produit_id, type, quantite, cout_unitaire) values
  ('00000000-0000-0000-0000-0000000000f1', current_date - 6, '00000000-0000-0000-0000-00000000ff01', 'entree', 100, 240);
insert into public.mouvements_stock (ferme_id, date_mouvement, produit_id, type, quantite, cible, lot_id, moment) values
  ('00000000-0000-0000-0000-0000000000f1', current_date - 1, '00000000-0000-0000-0000-00000000ff01', 'distribution', 12,
   'lot', '00000000-0000-0000-0000-00000000ee01', 'matin');

select pg_temp.verifier(
  (select quantite = 88 and cout_moyen = 240 and jours_restants = 51 from public.v_stock
   where produit_id = '00000000-0000-0000-0000-00000000ff01'),
  'Stock granulés engraissement : 100 − 12 = 88 kg, coût moyen 240 FCFA/kg, couverture 51 jours');

select pg_temp.doit_echouer($$insert into public.mouvements_stock (ferme_id, date_mouvement, produit_id, type, quantite, cout_unitaire)
  values ('00000000-0000-0000-0000-0000000000f1', current_date, '00000000-0000-0000-0000-00000000ff03', 'entree', 100, 50)$$,
  'LOT_FABRICATION_OBLIGATOIRE', 'Entrée de médicament sans lot de fabrication refusée');
select pg_temp.doit_echouer($$insert into public.lots_fabrication (ferme_id, produit_id, numero_lot)
  values ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-00000000ff03', 'L123')$$,
  'PEREMPTION_OBLIGATOIRE', 'Lot de médicament sans date de péremption refusé');

-- ---------------------------------------------------------------------
-- Finances et paie
-- ---------------------------------------------------------------------
insert into public.depenses (id, ferme_id, date_depense, mode_paiement_code) values
  ('00000000-0000-0000-0000-000000001001', '00000000-0000-0000-0000-0000000000f1', '2026-10-12', 'especes');
select pg_temp.doit_echouer($$insert into public.depense_lignes (ferme_id, depense_id, categorie_code, nature, description, quantite, prix_unitaire, montant)
  values ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-000000001001', 'aliments', 'charge', 'Granulés', 100, 260, 26)$$,
  '23514', 'Montant de 26 FCFA pour 100 kg à 260 FCFA refusé');
select pg_temp.doit_echouer($$insert into public.depense_lignes (ferme_id, depense_id, categorie_code, nature, description, montant)
  values ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-000000001001', 'personnel', 'charge', 'Salaire', 85000)$$,
  '23514', 'Dépense « personnel » saisie hors paie refusée');

insert into public.personnel (id, ferme_id, nom, prenom, fonction_code, type_contrat_code, date_debut, salaire_base) values
  ('00000000-0000-0000-0000-000000002001', '00000000-0000-0000-0000-0000000000f1', 'Test', 'Animalier', 'animalier', 'salarie', '2026-01-01', 85000);
insert into public.bulletins_paie (id, ferme_id, code, personnel_id, periode_debut, periode_fin, salaire_base, net_a_payer) values
  ('00000000-0000-0000-0000-000000003001', '00000000-0000-0000-0000-0000000000f1', 'PAIE-2026-10-001',
   '00000000-0000-0000-0000-000000002001', '2026-10-01', '2026-10-31', 85000, 85000);
update public.bulletins_paie set statut = 'valide', valide_le = now() where id = '00000000-0000-0000-0000-000000003001';
select pg_temp.doit_echouer($$update public.bulletins_paie set salaire_base = 90000 where id = '00000000-0000-0000-0000-000000003001'$$,
  'BULLETIN_VERROUILLE', 'Bulletin validé non modifiable');
update public.bulletins_paie set statut = 'paye_partiel' where id = '00000000-0000-0000-0000-000000003001';
select pg_temp.verifier(true, 'Changement de statut de paiement autorisé sur un bulletin validé');

-- ---------------------------------------------------------------------
-- Traçabilité
-- ---------------------------------------------------------------------
select pg_temp.doit_echouer($$delete from public.mortalites where id = '00000000-0000-0000-0000-00000000dd01'$$,
  'SUPPRESSION_INTERDITE', 'Suppression d''un décès interdite');
select pg_temp.doit_echouer($$update public.mortalites set annule_le = now() where id = '00000000-0000-0000-0000-00000000dd01'$$,
  '23514', 'Annulation sans motif refusée');
update public.mouvements_effectif set annule_le = now(), motif_annulation = 'Test : décès saisi par erreur'
where mortalite_id = '00000000-0000-0000-0000-00000000dd01';
update public.mortalites set annule_le = now(), motif_annulation = 'Test : décès saisi par erreur'
where id = '00000000-0000-0000-0000-00000000dd01';
select pg_temp.verifier(
  public.f_effectif('portee', '00000000-0000-0000-0000-00000000cc01', '2026-09-30') = 6,
  'Après annulation du décès, la portée 1 retrouve 6 lapereaux au 30/09');
select pg_temp.verifier(
  (select count(*) from public.journal_audit where table_nom = 'mortalites' and action = 'annulation'
   and motif = 'Test : décès saisi par erreur') = 1,
  'Annulation tracée dans le journal d''audit avec son motif');
select pg_temp.doit_echouer($$delete from public.journal_audit$$, 'JOURNAL_IMMUABLE', 'Journal d''audit non effaçable');

select pg_temp.verifier(
  (select lapins_engraissement = 10 and femelles_reproductrices = 2 and males_reproducteurs = 1 and futurs_reproducteurs = 1
   from public.v_effectifs_ferme where ferme_id = '00000000-0000-0000-0000-0000000000f1'),
  'Tableau des effectifs de la ferme cohérent');

select pg_temp.verifier((select count(*) from public.courbes_croissance where organisation_id is null) = 60,
  'Catalogue standard : 60 points de courbe de croissance');
select pg_temp.verifier(public.f_parametre('00000000-0000-0000-0000-0000000000f1', 'age_min_saillie_femelle') = 150,
  'Paramètre par défaut : âge minimal de saillie 150 jours');

rollback;
