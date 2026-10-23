-- =====================================================================
-- LEPUS 2 — Reprise de l'historique Google Sheets (phase 2, étape 4)
-- Fichier 20 : DÉCISIONS DE REPRISE  ← le seul fichier à modifier
--
-- Toutes les interprétations des données Sheets sont rassemblées ici.
-- Choix CONFIRMÉS par le propriétaire le 23/10/2026 (réponses aux questions
-- de reprise, voir README.md). Pour changer un choix : modifiez la
-- valeur, puis relancez la reprise sur une base vide (voir README.md).
--
-- Ce fichier ne touche qu'au schéma « import » (tables de travail), jamais
-- aux tables de l'application.
-- =====================================================================
set client_min_messages = warning;
begin;

-- ---------------------------------------------------------------------
-- 1. Réglages simples
-- ---------------------------------------------------------------------
drop table if exists import.decisions;
create table import.decisions (
  cle text primary key,
  valeur text,
  libelle text not null
);
insert into import.decisions (cle, valeur, libelle) values
  ('ferme_organisation', 'Bénin Lapin',
   'Nom de l''organisation (l''entreprise) créée pour la ferme'),
  ('ferme_nom', 'Ferme Bénin Lapin de Tori-Bossito',
   'Nom de la ferme (repris de la dépense DEP-047)'),
  ('ferme_localite', 'Tori-Bossito', 'Localité de la ferme'),
  ('email_proprietaire', 'anolv2000@gmail.com',
   'Si un compte LEPUS existe déjà avec cet e-mail, il devient propriétaire de la ferme'),
  ('date_reprise', '2026-10-23',
   'Date de bascule : date d''entrée par défaut d''un lapin acheté sans aucune activité connue'),
  -- Question 1 (23/10/2026 : ignorer)
  ('q1_mortalites_ignorees', 'MORT-001',
   'Q1 — Mortalités NON reprises (liste séparée par des virgules) : MORT-001 visait le lot « 004 », inexistant à cette date'),
  -- Question 4
  ('q4_age_estime_mois', '4',
   'Q4 — Femelles achetées dont la date de naissance = date d''achat : âge estimé à l''achat, en mois'),
  -- Question 3 (23/10/2026 : portées sevrées 4 semaines après la naissance)
  ('q3_age_sevrage_jours', '28',
   'Q3 — Portées sans sevrage saisi : sevrées à cet âge (jours), si cet âge est atteint à la date de reprise'),
  ('q3_regroupement', 'vague',
   'Q3 — Lots créés pour ces sevrages : un lot par vague (sevrages à moins de 3 jours d''écart) ou un seul lot (unique)'),
  -- Question 6 (23/10/2026 : SAI-5ed6f7bc supprimée, voir la table saillies_exclues)
  ('q6_motif_hors_fenetre', 'Durée de gestation hors fenêtre : date de saillie ou de mise bas à vérifier (reprise Sheets)',
   'Q6 — Motif de dérogation posé sur les portées nées hors de la fenêtre J+28–J+35 (ex. SAI-5ed6f7bc)'),
  -- Questions 8 et 13 (23/10/2026 : aucun mouvement de stock repris ; la ferme repart des entrées)
  ('q13_stock', 'ne_pas_reprendre',
   'Q13 — Mouvements de stock de Sheets (12_Stocks_Mouvements) : reprendre / ne_pas_reprendre'),
  ('q8_produit_mvt_114', 'GR',
   'Q8 — Produit du mouvement MVT-114 (utilisé seulement si q13_stock = reprendre)'),
  -- Question 10 (23/10/2026 : aucune paie reprise)
  ('q10_paie', 'ne_pas_reprendre',
   'Q10 — Bulletins et paiements de salaire de Sheets (20_Paie) : reprendre / ne_pas_reprendre'),
  ('q10_paie_creer_depenses', 'non',
   'Q10 — Si la paie est reprise : créer une dépense « personnel » pour chaque salaire payé (oui / non)'),
  -- Point nouveau (V1_3) — 23/10/2026 : le doublon est supprimé (non repris)
  ('q11_saillies_doublons', 'supprimer',
   'Q11 — Saillie saisie deux fois (même femelle, même mâle, même jour) : supprimer (non reprise) / annuler / garder');

-- ---------------------------------------------------------------------
-- Saillies non reprises (question 6, décision du 23/10/2026)
-- Une portée est liée à sa saillie : la portée de la saillie exclue (et ses
-- contrôles) n'est pas reprise non plus ; ses lapereaux seront retrouvés au
-- comptage physique de bascule.
-- ---------------------------------------------------------------------
drop table if exists import.saillies_exclues;
create table import.saillies_exclues (id_saillie text primary key, motif text not null);
insert into import.saillies_exclues values
  ('SAI-5ed6f7bc', 'Gestation de 19 jours (B-090, saillie du 25/08, mise bas du 13/09) : supprimée à la demande du propriétaire');

create or replace function import.decision(p_cle text)
returns text
language sql
stable
as $$ select valeur from import.decisions where cle = p_cle $$;

-- ---------------------------------------------------------------------
-- 2. Couleurs de boucle → race (la ferme pourra les modifier dans l'application)
-- ---------------------------------------------------------------------
drop table if exists import.correspondance_couleurs;
create table import.correspondance_couleurs (
  couleur text primary key,
  race_code text not null,
  couleur_affichage text not null
);
insert into import.correspondance_couleurs values
  ('Bleu',  'NZW',  '#1E6FD9'),
  ('Jaune', 'HYB',  '#F2C200'),
  ('Vert',  'CAL',  '#2E9E44'),
  ('Rouge', 'GPAP', '#D62828');

-- ---------------------------------------------------------------------
-- 3. Libellés Sheets → codes LEPUS
-- ---------------------------------------------------------------------
drop table if exists import.correspondance_listes;
create table import.correspondance_listes (
  liste text not null,
  libelle text not null,
  code text not null,
  primary key (liste, libelle)
);
insert into import.correspondance_listes values
  ('sexe', 'Mâle', 'M'), ('sexe', 'Femelle', 'F'),
  ('source', 'Acheté', 'achete'), ('source', 'Né sur la ferme', 'ne_ferme'),
  ('resultat_palpation', 'Positive', 'positive'), ('resultat_palpation', 'Negative', 'negative'),
  ('resultat_palpation', 'Négative', 'negative'),
  ('mode_paiement', 'Cash', 'especes'), ('mode_paiement', 'Mobile Money', 'mobile_money'),
  ('fonction', 'Animalier', 'animalier'), ('fonction', 'Agent de santé animale', 'agent_sante'),
  ('fonction', 'Proprietaire', 'proprietaire'), ('fonction', 'Gestionnaire', 'gestionnaire'),
  ('type_contrat', 'Salarié', 'salarie'), ('type_contrat', 'Vétérinaire externe', 'veterinaire_externe'),
  ('type_contrat', 'Prestataire occasionnel', 'occasionnel'), ('type_contrat', 'Autre', 'autre'),
  ('cause_mortalite', 'Maladie', 'maladie'), ('cause_mortalite', 'Accident', 'accident'),
  ('cause_mortalite', 'Stress thermique / coup de chaleur', 'stress_thermique'),
  ('cause_mortalite', 'Prédation', 'predation'), ('cause_mortalite', 'Cause inconnue', 'inconnue'),
  ('cause_mortalite', 'Autre', 'autre'),
  ('race_lot', 'Hybride_Standard', 'HYB'),
  ('etat_portee', 'En cours', 'normal'), ('etat_portee', 'En sevrage', 'normal'),
  ('etat_portee', 'À contrôler', 'a_surveiller');

-- ---------------------------------------------------------------------
-- 4. Question 4 : femelles achetées dont la date de naissance saisie est
--    en réalité la date d'achat. Date d'entrée = date saisie ;
--    date de naissance = date saisie − q4_age_estime_mois (marquée « estimée »).
-- ---------------------------------------------------------------------
drop table if exists import.achats_date_estimee;
create table import.achats_date_estimee (code_sheets text primary key);
insert into import.achats_date_estimee values
  ('A086'), ('A046'), ('A018'), ('A072'), ('A058'), ('A074'), ('A078'), ('A036'), ('A038'),  -- 19/08
  ('A092'),                                                                                   -- 20/08
  ('B-018');                                                                                  -- 11/08

-- ---------------------------------------------------------------------
-- 5. Question 5 : parents écrits en texte libre (« A 037 », « 021 »…).
--    Un parent n'est relié QUE si confirme = true. Par défaut, rien n'est
--    relié : le texte d'origine est conservé dans les observations du lapin.
-- ---------------------------------------------------------------------
drop table if exists import.correspondance_parents;
create table import.correspondance_parents (
  texte_sheets text primary key,      -- texte sans espaces, en majuscules
  code_lepus text,                    -- code du parent proposé
  confirme boolean not null default false,
  note text
);
insert into import.correspondance_parents values
  ('A037', 'J-A037', true,  'Seul A037 du cheptel (mâle, Jaune) — confirmé le 23/10/2026'),
  ('A082', 'J-A082', true,  'Seule A082 du cheptel (femelle, Jaune) — confirmé le 23/10/2026'),
  ('021',  'B-021',  true,  'Seul 021 du cheptel (mâle, Bleu) — confirmé le 23/10/2026'),
  ('A013', 'J-A013', true,  'Seul A013 du cheptel (mâle, Jaune) — confirmé le 23/10/2026'),
  ('A020', null,     false, 'Ambigu : J-020 ou B-020'),
  ('A090', null,     false, 'Ambigu : J-A090 ou B-090'),
  ('A008', null,     false, 'Ambigu : J-A008 ou B-008'),
  ('010',  null,     false, 'Ambigu : J-A010 ou B-010'),
  ('003',  null,     false, 'Ambigu : J-A003 ou B-003');

-- ---------------------------------------------------------------------
-- 6. Produits de la ferme et libellés Sheets
--    « Granulés reproducteurs » et « Granulés mère+lapereaux » = même produit (Mère Plus).
--    « Granulés Reproducteurs+Engraissement » n'existe pas : ignoré.
--    Sac de 25 kg pour les deux granulés.
-- ---------------------------------------------------------------------
drop table if exists import.produits;
create table import.produits (
  code text primary key,
  nom text not null,
  categorie text not null,
  destination text,
  unite_stock text not null,
  unite_achat text,
  facteur_achat numeric,
  seuil_min numeric not null,
  libelle_sheets text           -- nom dans l'onglet 13_Stocks_Actuel
);
insert into import.produits values
  ('GR', 'Granulés reproducteurs (Mère Plus)', 'aliment', 'reproducteurs', 'kg', 'sac', 25, 50, 'Granulés reproducteurs'),
  ('GE', 'Granulés engraissement', 'aliment', 'engraissement', 'kg', 'sac', 25, 100, 'Granulés engraissement'),
  ('VMYX', 'Vaccin myxomatose', 'vaccin', 'tous', 'dose', null, null, 5, 'Vaccin myxomatose'),
  ('CVIT', 'Complexe vitaminé', 'vitamine', 'tous', 'L', null, null, 2, 'Complexe vitaminé');

drop table if exists import.correspondance_produits;
create table import.correspondance_produits (
  libelle_sheets text primary key,
  produit_code text references import.produits(code)
);
insert into import.correspondance_produits values
  ('Granulés reproducteurs', 'GR'), ('Granulés mère+lapereaux', 'GR'),
  ('Granulé mère plus', 'GR'), ('Granulé mere plus', 'GR'),
  ('Granulés engraissement', 'GE'), ('Granulés Engraissement', 'GE'),
  ('Granulé', null);   -- mai–juin 2026, sans précision : pas de lien produit

-- ---------------------------------------------------------------------
-- 7. Dépenses : catégorie LEPUS de chaque ligne de l'onglet 10_Depenses.
--    Classement proposé à partir du type et des observations ; corrigez
--    une ligne en changeant categorie_code. Nature « investissement » pour
--    construction et achat d'animaux, « charge » sinon.
--    Question 7 : DEP-104 saisi 26 FCFA, retenu 26 000.
--    Question 9 : DEP-038 (200 000 du 11/07) classé achat d'animaux.
-- ---------------------------------------------------------------------
drop table if exists import.correspondance_depenses;
create table import.correspondance_depenses (
  id_depense text primary key,
  categorie_code text not null,
  nature text not null check (nature in ('charge','investissement')),
  produit_code text references import.produits(code),
  montant_retenu numeric,        -- null = montant de Sheets
  regle text
);
insert into import.correspondance_depenses values
  ('DEP-006', 'achat_animaux', 'investissement', null, null, 'achat de reproducteurs'),
  ('DEP-007', 'achat_animaux', 'investissement', null, null, 'achat de reproducteurs'),
  ('DEP-008', 'achat_animaux', 'investissement', null, null, 'achat de reproducteurs'),
  ('DEP-009', 'materiel', 'charge', null, null, 'catégorie Sheets Équipement'),
  ('DEP-010', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-011', 'aliments', 'charge', null, null, 'catégorie Sheets Aliments ; produit « Granulé » ambigu : pas de lien produit'),
  ('DEP-012', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-013', 'aliments', 'charge', null, null, 'catégorie Sheets Aliments ; produit « Granulé » ambigu : pas de lien produit'),
  ('DEP-014', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-015', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-016', 'aliments', 'charge', null, null, 'catégorie Sheets Aliments ; produit « Granulé » ambigu : pas de lien produit'),
  ('DEP-017', 'achat_animaux', 'investissement', null, null, 'achat de reproducteurs'),
  ('DEP-018', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-019', 'sante', 'charge', null, null, 'technicien vétérinaire (confirmé le 23/10/2026)'),
  ('DEP-020', 'materiel', 'charge', null, null, 'catégorie Sheets Équipement'),
  ('DEP-021', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-022', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-023', 'materiel', 'charge', null, null, 'matériel et équipement'),
  ('DEP-024', 'materiel', 'charge', null, null, 'matériel et équipement'),
  ('DEP-025', 'achat_animaux', 'investissement', null, null, 'achat de reproducteurs'),
  ('DEP-026', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-027', 'materiel', 'charge', null, null, 'matériel et équipement'),
  ('DEP-028', 'materiel', 'charge', null, null, 'matériel et équipement'),
  ('DEP-029', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-030', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-031', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-032', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-033', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-034', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-035', 'aliments', 'charge', 'GE', null, 'catégorie Sheets Aliments'),
  ('DEP-036', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-037', 'materiel', 'charge', null, null, 'matériel et équipement'),
  ('DEP-038', 'achat_animaux', 'investissement', null, null, 'Question 9 : 200 000 du 11/07 classé achat d''animaux'),
  ('DEP-039', 'achat_animaux', 'investissement', null, null, 'achat de reproducteurs'),
  ('DEP-040', 'materiel', 'charge', null, null, 'lanternes (confirmé le 23/10/2026)'),
  ('DEP-041', 'entretien', 'charge', null, null, 'pétrole (confirmé le 23/10/2026)'),
  ('DEP-042', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-043', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-044', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-045', 'materiel', 'charge', null, null, 'matériel et équipement'),
  ('DEP-046', 'entretien', 'charge', null, null, 'litière et consommables'),
  ('DEP-047', 'construction', 'investissement', null, null, 'travaux / installation'),
  ('DEP-048', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-049', 'materiel', 'charge', null, null, 'matériel et équipement'),
  ('DEP-050', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-051', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-052', 'aliments', 'charge', null, null, 'lait en poudre (aliment)'),
  ('DEP-053', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-054', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-055', 'sante', 'charge', null, null, 'hygiène et soins'),
  ('DEP-056', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-057', 'materiel', 'charge', null, null, 'matériel et équipement'),
  ('DEP-058', 'construction', 'investissement', null, null, 'travaux / installation'),
  ('DEP-059', 'autres', 'charge', null, null, 'tenues / frais financiers'),
  ('DEP-060', 'achat_animaux', 'investissement', null, null, 'achat de reproducteurs'),
  ('DEP-061', 'transport', 'charge', null, null, 'catégorie Sheets Transport'),
  ('DEP-062', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-063', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-064', 'autres', 'charge', null, null, 'tenues / frais financiers'),
  ('DEP-065', 'autres', 'charge', null, null, 'tenues / frais financiers'),
  ('DEP-066', 'materiel', 'charge', null, null, 'matériel et équipement'),
  ('DEP-067', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-068', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-069', 'materiel', 'charge', null, null, 'matériel et équipement'),
  ('DEP-070', 'sante', 'charge', null, null, 'hygiène et soins'),
  ('DEP-071', 'sante', 'charge', null, null, 'hygiène et soins'),
  ('DEP-072', 'sante', 'charge', null, null, 'hygiène et soins'),
  ('DEP-073', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-074', 'materiel', 'charge', null, null, 'matériel et équipement'),
  ('DEP-075', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-076', 'entretien', 'charge', null, null, 'litière et consommables'),
  ('DEP-077', 'sante', 'charge', null, null, 'hygiène et soins'),
  ('DEP-078', 'entretien', 'charge', null, null, 'litière et consommables'),
  ('DEP-079', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-080', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-081', 'materiel', 'charge', null, null, 'matériel et équipement'),
  ('DEP-082', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-083', 'aliments', 'charge', 'GE', null, 'catégorie Sheets Aliments'),
  ('DEP-084', 'aliments', 'charge', 'GE', null, 'catégorie Sheets Aliments'),
  ('DEP-085', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-086', 'materiel', 'charge', null, null, 'matériel et équipement'),
  ('DEP-087', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-088', 'aliments', 'charge', 'GE', null, 'catégorie Sheets Aliments'),
  ('DEP-089', 'sante', 'charge', null, null, 'hygiène et soins'),
  ('DEP-090', 'entretien', 'charge', null, null, 'réparation'),
  ('DEP-091', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-092', 'aliments', 'charge', 'GE', null, 'catégorie Sheets Aliments'),
  ('DEP-093', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-094', 'sante', 'charge', null, null, 'hygiène et soins'),
  ('DEP-095', 'construction', 'investissement', null, null, 'travaux / installation'),
  ('DEP-096', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-097', 'aliments', 'charge', 'GE', null, 'catégorie Sheets Aliments'),
  ('DEP-098', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-099', 'aliments', 'charge', 'GE', null, 'catégorie Sheets Aliments'),
  ('DEP-100', 'construction', 'investissement', null, null, 'travaux / installation'),
  ('DEP-101', 'construction', 'investissement', null, null, 'travaux / installation'),
  ('DEP-102', 'construction', 'investissement', null, null, 'travaux / installation'),
  ('DEP-103', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-104', 'aliments', 'charge', 'GR', 26000, 'catégorie Sheets Aliments ; Question 7 : 26 FCFA saisi, 26 000 retenu'),
  ('DEP-105', 'aliments', 'charge', 'GE', null, 'catégorie Sheets Aliments'),
  ('DEP-106', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-107', 'construction', 'investissement', null, null, 'travaux / installation'),
  ('DEP-108', 'construction', 'investissement', null, null, 'travaux / installation'),
  ('DEP-109', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-110', 'materiel', 'charge', null, null, 'matériel et équipement'),
  ('DEP-111', 'construction', 'investissement', null, null, 'travaux / installation'),
  ('DEP-112', 'sante', 'charge', null, null, 'catégorie Sheets Vaccins/Santé'),
  ('DEP-113', 'materiel', 'charge', null, null, 'matériel et équipement'),
  ('DEP-114', 'materiel', 'charge', null, null, 'matériel et équipement'),
  ('DEP-115', 'aliments', 'charge', 'GE', null, 'catégorie Sheets Aliments'),
  ('DEP-116', 'aliments', 'charge', 'GR', null, 'catégorie Sheets Aliments'),
  ('DEP-117', 'entretien', 'charge', null, null, 'réparation')
;

commit;
