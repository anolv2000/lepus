-- =====================================================================
-- LEPUS 2 — Migration 1 : schéma initial
-- Phase 2, étape 1 : tables, contraintes, déclencheurs d'intégrité,
-- journal d'audit et vues de calcul (effectifs, stocks, saillies).
--
-- Référence : « LEPUS 2 — Conception détaillée » (dictionnaire de données,
-- règles RG-01 à RG-22). Les politiques RLS (étape 2) et les fonctions
-- métier RPC (étape 3) font l'objet de migrations séparées.
--
-- Conventions :
--   * clé primaire `id uuid` (UUID v7 généré par le téléphone ; défaut serveur
--     gen_random_uuid() pour les saisies Web) ;
--   * `ferme_id` sur toute table métier + UNIQUE (ferme_id, id) et clés
--     étrangères composites (ferme_id, x_id) : une ligne ne peut jamais
--     référencer une ligne d'une autre ferme ;
--   * colonnes communes ajoutées par la procédure lepus.ajouter_colonnes_communes ;
--   * aucune suppression physique : annulation logique (annule_le + motif) ;
--   * montants en FCFA numeric(14,0), poids en kg numeric(9,3).
-- =====================================================================

create schema if not exists extensions;
create extension if not exists unaccent with schema extensions;

create schema if not exists lepus;
comment on schema lepus is 'Fonctions internes de LEPUS (non exposées par l''API).';

-- ---------------------------------------------------------------------
-- Fonctions utilitaires
-- ---------------------------------------------------------------------

-- Normalisation des noms pour l'unicité « casse et accents ignorés »
create or replace function lepus.normaliser(p text)
returns text
language sql
immutable
parallel safe
set search_path = ''
as $$
  select lower(extensions.unaccent('extensions.unaccent'::regdictionary, btrim(p)))
$$;

-- Utilisateur courant (null hors session Supabase, ex. scripts d'import)
create or replace function lepus.utilisateur()
returns uuid
language sql
stable
set search_path = ''
as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;

-- Mise à jour de modifie_le / modifie_par
create or replace function lepus.tg_horodater()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.modifie_le := now();
  new.modifie_par := lepus.utilisateur();
  return new;
end;
$$;

-- Ajoute les colonnes communes à une table métier
create or replace procedure lepus.ajouter_colonnes_communes(p_table text)
language plpgsql
set search_path = ''
as $$
begin
  execute format($f$
    alter table public.%1$I
      add column if not exists cree_le timestamptz not null default now(),
      add column if not exists cree_par uuid default lepus.utilisateur(),
      add column if not exists modifie_le timestamptz not null default now(),
      add column if not exists modifie_par uuid,
      add column if not exists annule_le timestamptz,
      add column if not exists annule_par uuid,
      add column if not exists motif_annulation text,
      add column if not exists ancien_id text,
      add column if not exists observations text,
      add constraint %2$I check (annule_le is null or nullif(btrim(motif_annulation), '') is not null)
  $f$, p_table, p_table || '_motif_annulation_ck');
  execute format(
    'create trigger tg_%1$s_horodater before update on public.%1$I for each row execute function lepus.tg_horodater()',
    p_table);
end;
$$;

-- =====================================================================
-- 1. ORGANISATION ET SÉCURITÉ
-- =====================================================================

create table public.organisations (
  id uuid primary key default gen_random_uuid(),
  nom text not null,
  pays text not null default 'Bénin',
  devise char(3) not null default 'XOF'
);
comment on table public.organisations is 'Client de LEPUS : une exploitation ou un éleveur abonné, pouvant regrouper plusieurs fermes.';

create table public.fermes (
  id uuid primary key default gen_random_uuid(),
  organisation_id uuid not null references public.organisations(id),
  nom text not null,
  localite text,
  fuseau_horaire text not null default 'Africa/Porto-Novo',
  actif boolean not null default true,
  unique (organisation_id, nom)
);

create table public.batiments (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  nom text not null,
  type text check (type in ('maternite','engraissement','quarantaine','magasin','autre')),
  actif boolean not null default true,
  unique (ferme_id, id),
  unique (ferme_id, nom)
);

create table public.cages (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  batiment_id uuid not null,
  code text not null,
  usage text check (usage in ('maternite','male','engraissement','attente')),
  capacite smallint not null check (capacite > 0),
  actif boolean not null default true,
  unique (ferme_id, id),
  unique (ferme_id, code),
  foreign key (ferme_id, batiment_id) references public.batiments(ferme_id, id)
);

create table public.profils (
  id uuid primary key references auth.users(id),
  nom text not null,
  prenom text not null,
  telephone text,
  email text unique,
  actif boolean not null default true
);
comment on table public.profils is 'Compte utilisateur (1:1 avec auth.users).';

create table public.membres_ferme (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  profil_id uuid not null references public.profils(id),
  role text not null check (role in ('proprietaire','administrateur','responsable_elevage',
                                     'animalier','agent_sante','comptable','consultation')),
  actif boolean not null default true,
  unique (ferme_id, id),
  unique (ferme_id, profil_id)
);

create table public.journal_audit (
  id bigint generated always as identity primary key,
  ferme_id uuid,
  table_nom text not null,
  ligne_id uuid not null,
  action text not null check (action in ('insert','update','annulation','validation')),
  avant jsonb,
  apres jsonb,
  profil_id uuid,
  horodatage timestamptz not null default now(),
  motif text
);
comment on table public.journal_audit is 'Journal des modifications, alimenté uniquement par déclencheur, en ajout seul.';
create index journal_audit_ligne_idx on public.journal_audit (table_nom, ligne_id);
create index journal_audit_ferme_date_idx on public.journal_audit (ferme_id, horodatage desc);

-- =====================================================================
-- 2. RÉFÉRENTIELS
-- =====================================================================

create table public.listes_valeurs (
  id uuid primary key default gen_random_uuid(),
  organisation_id uuid references public.organisations(id),   -- null = valeur standard LEPUS
  liste text not null,
  code text not null,
  libelle text not null,
  parent_code text,
  ordre smallint not null default 0,
  actif boolean not null default true,
  unique nulls not distinct (organisation_id, liste, code)
);

create table public.races (
  id uuid primary key default gen_random_uuid(),
  organisation_id uuid references public.organisations(id),   -- null = catalogue standard
  code text not null,
  nom text not null,
  type text not null check (type in ('pure','croisement','locale')),
  actif boolean not null default true,
  unique nulls not distinct (organisation_id, code)
);

create table public.couleurs_boucle (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  nom text not null,
  couleur_affichage text check (couleur_affichage ~ '^#[0-9A-Fa-f]{6}$'),
  race_id uuid not null references public.races(id),
  actif boolean not null default true,
  unique (ferme_id, id)
);
create unique index couleurs_boucle_nom_uk on public.couleurs_boucle (ferme_id, lepus.normaliser(nom));

create table public.courbes_croissance (
  id uuid primary key default gen_random_uuid(),
  organisation_id uuid references public.organisations(id),   -- null = catalogue standard
  race_id uuid not null references public.races(id),
  age_jours smallint not null check (age_jours >= 0),
  poids_attendu_kg numeric(9,3) not null check (poids_attendu_kg > 0),
  unique nulls not distinct (organisation_id, race_id, age_jours)
);

create table public.parametres (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid references public.fermes(id),                 -- null = valeur par défaut LEPUS
  cle text not null,
  valeur numeric not null,
  unite text,
  libelle text not null,
  unique nulls not distinct (ferme_id, cle)
);
comment on table public.parametres is 'Seuils et délais. Ligne sans ferme_id = défaut ; une ligne de la ferme la remplace.';

create or replace function public.f_parametre(p_ferme_id uuid, p_cle text)
returns numeric
language sql
stable
set search_path = ''
as $$
  select p.valeur
  from public.parametres p
  where p.cle = p_cle and (p.ferme_id = p_ferme_id or p.ferme_id is null)
  order by p.ferme_id nulls last
  limit 1
$$;

-- =====================================================================
-- 7a. PERSONNEL (créé tôt : référencé par de nombreuses tables)
-- =====================================================================

create table public.personnel (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  profil_id uuid references public.profils(id),
  nom text not null,
  prenom text not null,
  fonction_code text not null,
  telephone text,
  email text,
  adresse text,
  type_contrat_code text not null,
  date_debut date not null,
  date_fin date,
  salaire_base numeric(14,0) check (salaire_base >= 0),
  actif boolean not null default true,
  unique (ferme_id, id),
  check (date_fin is null or date_fin >= date_debut)
);

-- =====================================================================
-- 6a. TIERS (clients et fournisseurs, partagés par l'organisation)
-- =====================================================================

create table public.tiers (
  id uuid primary key default gen_random_uuid(),
  organisation_id uuid not null references public.organisations(id),
  nom text not null,
  est_client boolean not null default false,
  est_fournisseur boolean not null default false,
  telephone text,
  localite text,
  actif boolean not null default true,
  check (est_client or est_fournisseur)
);
create unique index tiers_nom_uk on public.tiers (organisation_id, lepus.normaliser(nom));

-- =====================================================================
-- 3. ANIMAUX ET REPRODUCTION
-- =====================================================================

create table public.animaux (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  code text not null check (code = upper(replace(code, ' ', ''))),
  couleur_boucle_id uuid,
  sexe char(1) not null check (sexe in ('M','F')),
  race_id uuid not null references public.races(id),
  date_naissance date not null,
  date_naissance_estimee boolean not null default false,
  origine text not null check (origine in ('ne_ferme','achete','don')),
  portee_origine_id uuid,                     -- FK ajoutée après la création de portees
  pere_id uuid,
  mere_id uuid,
  fournisseur_id uuid references public.tiers(id),
  date_entree date not null,
  categorie text not null check (categorie in ('reproducteur','futur_reproducteur','engraissement')),
  statut text not null default 'actif' check (statut in ('actif','vendu','mort','reforme')),
  date_sortie date,
  robe text,
  unique (ferme_id, id),
  unique (ferme_id, code),
  foreign key (ferme_id, couleur_boucle_id) references public.couleurs_boucle(ferme_id, id),
  foreign key (ferme_id, pere_id) references public.animaux(ferme_id, id),
  foreign key (ferme_id, mere_id) references public.animaux(ferme_id, id),
  check (pere_id is distinct from id and mere_id is distinct from id),
  check ((statut = 'actif') = (date_sortie is null)),
  check (date_entree >= date_naissance)
);

create table public.saillies (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  femelle_id uuid not null,
  male_id uuid not null,
  date_saillie date not null,
  type text not null default 'naturelle' check (type in ('naturelle','insemination')),
  date_palpation date,
  resultat_palpation text check (resultat_palpation in ('positive','negative','douteuse')),
  motif_derogation text,
  unique (ferme_id, id),
  foreign key (ferme_id, femelle_id) references public.animaux(ferme_id, id),
  foreign key (ferme_id, male_id) references public.animaux(ferme_id, id),
  check (femelle_id <> male_id),
  check (date_palpation is null or date_palpation >= date_saillie),
  check ((resultat_palpation is null) = (date_palpation is null))
);
create index saillies_femelle_idx on public.saillies (femelle_id, date_saillie desc);

create table public.portees (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  saillie_id uuid not null,
  mere_id uuid not null,
  code text not null,
  date_naissance date not null,          -- = date de mise bas réelle
  nes_vivants smallint not null check (nes_vivants >= 0),
  nes_morts smallint not null check (nes_morts >= 0),
  nes_totaux smallint generated always as (nes_vivants + nes_morts) stored,
  statut text not null default 'allaitement' check (statut in ('allaitement','sevree','perdue')),
  date_sevrage date,
  motif_derogation text,
  unique (ferme_id, id),
  unique (saillie_id),                   -- RG-07 : une saillie a au plus une portée
  unique (ferme_id, code),
  foreign key (ferme_id, saillie_id) references public.saillies(ferme_id, id),
  foreign key (ferme_id, mere_id) references public.animaux(ferme_id, id),
  check (nes_vivants + nes_morts > 0),
  check (date_sevrage is null or date_sevrage >= date_naissance),
  check ((statut = 'sevree') = (date_sevrage is not null))
);
comment on column public.portees.date_naissance is 'Date de mise bas réelle (= naissance des lapereaux).';

alter table public.animaux
  add foreign key (ferme_id, portee_origine_id) references public.portees(ferme_id, id);

create table public.lots (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  code text not null,
  date_constitution date not null,
  race_id uuid references public.races(id),
  objectif text not null default 'engraissement' check (objectif in ('engraissement','futurs_reproducteurs')),
  statut text not null default 'actif' check (statut in ('actif','cloture')),
  date_cloture date,
  unique (ferme_id, id),
  unique (ferme_id, code),
  check ((statut = 'cloture') = (date_cloture is not null)),
  check (date_cloture is null or date_cloture >= date_constitution)
);

create table public.affectations_cage (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  cage_id uuid not null,
  animal_id uuid,
  portee_id uuid,
  lot_id uuid,
  debut date not null,
  fin date,
  unique (ferme_id, id),
  foreign key (ferme_id, cage_id) references public.cages(ferme_id, id),
  foreign key (ferme_id, animal_id) references public.animaux(ferme_id, id),
  foreign key (ferme_id, portee_id) references public.portees(ferme_id, id),
  foreign key (ferme_id, lot_id) references public.lots(ferme_id, id),
  check (num_nonnulls(animal_id, portee_id, lot_id) = 1),
  check (fin is null or fin >= debut)
);

create table public.pesees (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  animal_id uuid,
  portee_id uuid,
  lot_id uuid,
  date_pesee date not null,
  nb_individus smallint not null check (nb_individus > 0),
  poids_total_kg numeric(9,3) not null check (poids_total_kg > 0),
  poids_moyen_kg numeric(9,3) generated always as (round(poids_total_kg / nb_individus, 3)) stored,
  age_jours smallint check (age_jours >= 0),
  unique (ferme_id, id),
  foreign key (ferme_id, animal_id) references public.animaux(ferme_id, id),
  foreign key (ferme_id, portee_id) references public.portees(ferme_id, id),
  foreign key (ferme_id, lot_id) references public.lots(ferme_id, id),
  check (num_nonnulls(animal_id, portee_id, lot_id) = 1),
  check (animal_id is null or nb_individus = 1),
  check (poids_total_kg <= 8 * nb_individus)   -- RG-14 : protège contre les grammes saisis en kg
);

create table public.controles_portees (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  portee_id uuid not null,
  date_controle date not null,
  vivants_comptes smallint not null check (vivants_comptes >= 0),
  ecart_effectif smallint,
  etat text not null default 'normal' check (etat in ('normal','a_surveiller','probleme')),
  pesee_id uuid,
  unique (ferme_id, id),
  foreign key (ferme_id, portee_id) references public.portees(ferme_id, id),
  foreign key (ferme_id, pesee_id) references public.pesees(ferme_id, id)
);

-- =====================================================================
-- 7b. PAIE (avant les dépenses : un paiement de salaire crée sa ligne de dépense)
-- =====================================================================

create table public.avances_personnel (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  personnel_id uuid not null,
  date_avance date not null,
  montant numeric(14,0) not null check (montant > 0),
  mode_paiement_code text not null,
  unique (ferme_id, id),
  foreign key (ferme_id, personnel_id) references public.personnel(ferme_id, id)
);

create table public.bulletins_paie (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  code text not null,
  personnel_id uuid not null,
  periode_debut date not null,
  periode_fin date not null,
  salaire_base numeric(14,0) not null check (salaire_base >= 0),
  total_gains numeric(14,0) not null default 0,
  total_retenues numeric(14,0) not null default 0,
  net_a_payer numeric(14,0) not null default 0,
  statut text not null default 'brouillon' check (statut in ('brouillon','valide','paye_partiel','paye')),
  valide_le timestamptz,
  valide_par uuid,
  pdf text,
  unique (ferme_id, id),
  unique (ferme_id, code),
  unique (personnel_id, periode_debut),
  foreign key (ferme_id, personnel_id) references public.personnel(ferme_id, id),
  check (periode_fin >= periode_debut),
  check ((statut = 'brouillon') = (valide_le is null))
);

create table public.lignes_paie (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  bulletin_id uuid not null,
  type text not null check (type in ('prime','heures_supp','indemnite','retenue',
                                     'cotisation_salariale','impot','avance_deduite')),
  libelle text not null,
  base numeric,
  taux numeric,
  montant numeric(14,0) not null,
  avance_id uuid,
  unique (ferme_id, id),
  foreign key (ferme_id, bulletin_id) references public.bulletins_paie(ferme_id, id),
  foreign key (ferme_id, avance_id) references public.avances_personnel(ferme_id, id),
  check (case when type in ('prime','heures_supp','indemnite') then montant > 0 else montant < 0 end),
  check ((type = 'avance_deduite') = (avance_id is not null))
);

create table public.paiements_salaire (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  bulletin_id uuid not null,
  date_paiement date not null,
  montant numeric(14,0) not null check (montant > 0),
  mode_paiement_code text not null,
  reference text,
  unique (ferme_id, id),
  foreign key (ferme_id, bulletin_id) references public.bulletins_paie(ferme_id, id)
);

-- =====================================================================
-- 5a. PRODUITS ET LOTS DE FABRICATION
-- =====================================================================

create table public.produits (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  nom text not null,
  nom_commercial text,
  fabricant text,
  categorie text not null check (categorie in ('aliment','medicament','vaccin','vitamine',
                                               'desinfectant','consommable','materiel')),
  destination text check (destination in ('reproducteurs','maternite','engraissement','tous')),
  unite_stock text not null check (unite_stock in ('kg','g','L','ml','dose','comprime','sachet','piece')),
  unite_achat text,
  facteur_achat numeric(12,3) check (facteur_achat > 0),
  seuil_min numeric(12,3) not null default 0 check (seuil_min >= 0),
  jours_stock_min smallint check (jours_stock_min > 0),
  suivi_peremption boolean not null default false,
  delai_attente_jours smallint check (delai_attente_jours >= 0),
  conservation text,
  stockable boolean not null default true,
  actif boolean not null default true,
  unique (ferme_id, id),
  check ((unite_achat is null) = (facteur_achat is null))
);
create unique index produits_nom_uk on public.produits (ferme_id, lepus.normaliser(nom));

create table public.lots_fabrication (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  produit_id uuid not null,
  numero_lot text not null,
  date_peremption date,
  date_ouverture date,
  unique (ferme_id, id),
  unique (produit_id, numero_lot),
  foreign key (ferme_id, produit_id) references public.produits(ferme_id, id)
);

-- =====================================================================
-- 6b. DÉPENSES
-- =====================================================================

create table public.depenses (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  date_depense date not null,
  fournisseur_id uuid references public.tiers(id),
  reference_facture text,
  mode_paiement_code text not null,
  statut_paiement text not null default 'payee' check (statut_paiement in ('payee','a_payer')),
  justificatif text,
  unique (ferme_id, id)
);

create table public.depense_lignes (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  depense_id uuid not null,
  categorie_code text not null,
  nature text not null check (nature in ('charge','investissement')),
  produit_id uuid,
  description text not null,
  quantite numeric(12,3) check (quantite > 0),
  unite text,
  prix_unitaire numeric(14,2) check (prix_unitaire >= 0),
  montant numeric(14,0) not null check (montant > 0),
  lot_id uuid,
  batiment_id uuid,
  paiement_salaire_id uuid unique,
  unique (ferme_id, id),
  foreign key (ferme_id, depense_id) references public.depenses(ferme_id, id),
  foreign key (ferme_id, produit_id) references public.produits(ferme_id, id),
  foreign key (ferme_id, lot_id) references public.lots(ferme_id, id),
  foreign key (ferme_id, batiment_id) references public.batiments(ferme_id, id),
  foreign key (ferme_id, paiement_salaire_id) references public.paiements_salaire(ferme_id, id),
  check (produit_id is null or quantite is not null),
  -- RG-18 : montant cohérent avec quantité × prix (tolérance 1 %)
  check (quantite is null or prix_unitaire is null
         or abs(montant - quantite * prix_unitaire) <= greatest(1, montant * 0.01)),
  -- RG-19 : la catégorie « personnel » n'existe que liée à un paiement de salaire
  check ((categorie_code = 'personnel') = (paiement_salaire_id is not null))
);

-- =====================================================================
-- 5b. SANTÉ
-- =====================================================================

create table public.visites_veterinaires (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  date_visite date not null,
  veterinaire_id uuid,
  heure_debut time,
  heure_fin time,
  duree_heures numeric(4,2) generated always as
    (round((extract(epoch from (heure_fin - heure_debut)) / 3600)::numeric, 2)) stored,
  motif text,
  constats text,
  recommandations text,
  statut text not null default 'planifiee' check (statut in ('planifiee','effectuee','annulee')),
  depense_ligne_id uuid,
  unique (ferme_id, id),
  foreign key (ferme_id, veterinaire_id) references public.personnel(ferme_id, id),
  foreign key (ferme_id, depense_ligne_id) references public.depense_lignes(ferme_id, id),
  check (heure_fin is null or heure_debut is null or heure_fin > heure_debut)
);

create table public.interventions_sanitaires (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  date_intervention date not null,
  type_code text not null,
  animal_id uuid,
  portee_id uuid,
  lot_id uuid,
  batiment_id uuid,
  nb_sujets smallint not null default 1 check (nb_sujets > 0),
  symptomes text,
  diagnostic text,
  produit_id uuid,
  dose text,
  quantite_produit numeric(12,3) check (quantite_produit > 0),
  cout numeric(14,0) check (cout >= 0),
  fin_delai_attente date,
  intervenant_id uuid not null,
  visite_id uuid,
  date_rappel date,
  rappel_fait boolean not null default false,
  unique (ferme_id, id),
  foreign key (ferme_id, animal_id) references public.animaux(ferme_id, id),
  foreign key (ferme_id, portee_id) references public.portees(ferme_id, id),
  foreign key (ferme_id, lot_id) references public.lots(ferme_id, id),
  foreign key (ferme_id, batiment_id) references public.batiments(ferme_id, id),
  foreign key (ferme_id, produit_id) references public.produits(ferme_id, id),
  foreign key (ferme_id, intervenant_id) references public.personnel(ferme_id, id),
  foreign key (ferme_id, visite_id) references public.visites_veterinaires(ferme_id, id),
  check (num_nonnulls(animal_id, portee_id, lot_id, batiment_id) <= 1),
  check ((produit_id is null) = (quantite_produit is null)),
  check (date_rappel is null or date_rappel >= date_intervention),
  check (fin_delai_attente is null or fin_delai_attente >= date_intervention)
);
create index interventions_attente_idx on public.interventions_sanitaires (fin_delai_attente)
  where fin_delai_attente is not null;

-- =====================================================================
-- 5c. MOUVEMENTS DE STOCK (registre en ajout seul)
-- =====================================================================

create table public.mouvements_stock (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  date_mouvement date not null,
  produit_id uuid not null,
  lot_fabrication_id uuid,
  type text not null check (type in ('entree','distribution','traitement',
                                     'ajustement_plus','ajustement_moins','perte')),
  quantite numeric(12,3) not null check (quantite > 0),
  cible text check (cible in ('reproducteurs','maternite','engraissement','lot','batiment')),
  lot_id uuid,
  batiment_id uuid,
  moment text check (moment in ('matin','soir','journee')),
  cout_unitaire numeric(14,2) check (cout_unitaire >= 0),
  valeur numeric(14,0),
  depense_ligne_id uuid unique,
  intervention_id uuid,
  motif text,
  unique (ferme_id, id),
  foreign key (ferme_id, produit_id) references public.produits(ferme_id, id),
  foreign key (ferme_id, lot_fabrication_id) references public.lots_fabrication(ferme_id, id),
  foreign key (ferme_id, lot_id) references public.lots(ferme_id, id),
  foreign key (ferme_id, batiment_id) references public.batiments(ferme_id, id),
  foreign key (ferme_id, depense_ligne_id) references public.depense_lignes(ferme_id, id),
  foreign key (ferme_id, intervention_id) references public.interventions_sanitaires(ferme_id, id),
  check (type <> 'entree' or cout_unitaire is not null),
  check (type <> 'distribution' or cible is not null),
  check (type <> 'traitement' or intervention_id is not null),
  check (type not in ('ajustement_plus','ajustement_moins','perte') or nullif(btrim(motif), '') is not null),
  check (cible is distinct from 'lot' or lot_id is not null),
  check (cible is distinct from 'batiment' or batiment_id is not null)
);
create index mouvements_stock_produit_idx on public.mouvements_stock (produit_id, date_mouvement);

-- =====================================================================
-- 6c. VENTES ET ENCAISSEMENTS
-- =====================================================================

create table public.ventes (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  code text not null,
  date_vente date not null,
  client_id uuid references public.tiers(id),
  statut text not null default 'brouillon' check (statut in ('brouillon','validee','annulee')),
  valide_le timestamptz,
  valide_par uuid,
  unique (ferme_id, id),
  unique (ferme_id, code),
  check (statut = 'brouillon' or valide_le is not null)
);

create table public.vente_lignes (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  vente_id uuid not null,
  type_produit text not null check (type_produit in ('lapin_vif','reproducteur','carcasse',
                                                     'fumier','peau','autre')),
  lot_id uuid,
  portee_id uuid,
  animal_id uuid,
  quantite numeric(12,3) not null check (quantite > 0),
  poids_total_kg numeric(9,3) check (poids_total_kg > 0),
  prix_unitaire numeric(14,2) check (prix_unitaire >= 0),
  montant numeric(14,0) not null check (montant >= 0),
  unique (ferme_id, id),
  foreign key (ferme_id, vente_id) references public.ventes(ferme_id, id),
  foreign key (ferme_id, lot_id) references public.lots(ferme_id, id),
  foreign key (ferme_id, portee_id) references public.portees(ferme_id, id),
  foreign key (ferme_id, animal_id) references public.animaux(ferme_id, id),
  check (case when type_produit in ('lapin_vif','reproducteur','carcasse')
              then num_nonnulls(lot_id, portee_id, animal_id) = 1 and quantite = trunc(quantite)
              else num_nonnulls(lot_id, portee_id, animal_id) = 0 end),
  check (animal_id is null or quantite = 1)
);

create table public.encaissements (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  date_encaissement date not null,
  vente_id uuid,
  categorie_code text not null,
  tiers_id uuid references public.tiers(id),
  montant numeric(14,0) not null check (montant > 0),
  mode_paiement_code text not null,
  reference text,
  unique (ferme_id, id),
  foreign key (ferme_id, vente_id) references public.ventes(ferme_id, id),
  check (vente_id is null or categorie_code = 'vente')
);

-- =====================================================================
-- 4. EFFECTIFS ET MORTALITÉ
-- =====================================================================

create table public.mortalites (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  date_deces date not null,
  animal_id uuid,
  portee_id uuid,
  lot_id uuid,
  quantite smallint not null check (quantite > 0),
  cause_code text not null,
  age_jours smallint check (age_jours >= 0),
  constate_par uuid,
  unique (ferme_id, id),
  foreign key (ferme_id, animal_id) references public.animaux(ferme_id, id),
  foreign key (ferme_id, portee_id) references public.portees(ferme_id, id),
  foreign key (ferme_id, lot_id) references public.lots(ferme_id, id),
  foreign key (ferme_id, constate_par) references public.personnel(ferme_id, id),
  check (num_nonnulls(animal_id, portee_id, lot_id) = 1),
  check (animal_id is null or quantite = 1)
);

create table public.mouvements_effectif (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  date_mouvement date not null,
  type text not null check (type in ('naissance','achat','sevrage','adoption','transfert',
                                     'selection_reproducteur','mortalite','vente','reforme',
                                     'consommation','don','reprise_historique','ajustement_inventaire')),
  quantite smallint not null check (quantite > 0),
  source_portee_id uuid,
  source_lot_id uuid,
  source_animal_id uuid,
  dest_portee_id uuid,
  dest_lot_id uuid,
  dest_animal_id uuid,
  mortalite_id uuid unique,
  vente_ligne_id uuid,
  motif text,
  unique (ferme_id, id),
  foreign key (ferme_id, source_portee_id) references public.portees(ferme_id, id),
  foreign key (ferme_id, source_lot_id) references public.lots(ferme_id, id),
  foreign key (ferme_id, source_animal_id) references public.animaux(ferme_id, id),
  foreign key (ferme_id, dest_portee_id) references public.portees(ferme_id, id),
  foreign key (ferme_id, dest_lot_id) references public.lots(ferme_id, id),
  foreign key (ferme_id, dest_animal_id) references public.animaux(ferme_id, id),
  foreign key (ferme_id, mortalite_id) references public.mortalites(ferme_id, id),
  foreign key (ferme_id, vente_ligne_id) references public.vente_lignes(ferme_id, id),
  check (num_nonnulls(source_portee_id, source_lot_id, source_animal_id) <= 1),
  check (num_nonnulls(dest_portee_id, dest_lot_id, dest_animal_id) <= 1),
  check (source_animal_id is null or quantite = 1),
  check (dest_animal_id is null or quantite = 1),
  -- Combinaisons autorisées (dictionnaire de données)
  check (case type
    when 'naissance' then
      num_nonnulls(source_portee_id, source_lot_id, source_animal_id) = 0 and dest_portee_id is not null
    when 'achat' then
      num_nonnulls(source_portee_id, source_lot_id, source_animal_id) = 0
      and num_nonnulls(dest_lot_id, dest_animal_id) = 1
    when 'reprise_historique' then
      num_nonnulls(source_portee_id, source_lot_id, source_animal_id) = 0
      and num_nonnulls(dest_portee_id, dest_lot_id, dest_animal_id) = 1
    when 'sevrage' then
      source_portee_id is not null and dest_lot_id is not null
    when 'adoption' then
      source_portee_id is not null and dest_portee_id is not null and source_portee_id <> dest_portee_id
    when 'transfert' then
      source_lot_id is not null and dest_lot_id is not null and source_lot_id <> dest_lot_id
    when 'selection_reproducteur' then
      num_nonnulls(source_portee_id, source_lot_id) = 1 and dest_animal_id is not null
    when 'ajustement_inventaire' then
      num_nonnulls(source_portee_id, source_lot_id, source_animal_id,
                   dest_portee_id, dest_lot_id, dest_animal_id) = 1
    else -- mortalite, vente, reforme, consommation, don
      num_nonnulls(source_portee_id, source_lot_id, source_animal_id) = 1
      and num_nonnulls(dest_portee_id, dest_lot_id, dest_animal_id) = 0
  end),
  check (type <> 'mortalite' or mortalite_id is not null),
  check (type <> 'vente' or vente_ligne_id is not null),
  check (type not in ('adoption','ajustement_inventaire','reprise_historique')
         or nullif(btrim(motif), '') is not null)
);
create index mvt_eff_source_portee_idx on public.mouvements_effectif (source_portee_id) where source_portee_id is not null;
create index mvt_eff_source_lot_idx    on public.mouvements_effectif (source_lot_id)    where source_lot_id is not null;
create index mvt_eff_source_animal_idx on public.mouvements_effectif (source_animal_id) where source_animal_id is not null;
create index mvt_eff_dest_portee_idx   on public.mouvements_effectif (dest_portee_id)   where dest_portee_id is not null;
create index mvt_eff_dest_lot_idx      on public.mouvements_effectif (dest_lot_id)      where dest_lot_id is not null;
create index mvt_eff_dest_animal_idx   on public.mouvements_effectif (dest_animal_id)   where dest_animal_id is not null;
create index mvt_eff_ferme_date_idx    on public.mouvements_effectif (ferme_id, date_mouvement);

-- =====================================================================
-- 7c. TÂCHES ET ALERTES
-- =====================================================================

create table public.taches (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  titre text not null,
  type text not null check (type in ('palpation','mise_bas','controle_portee','pesee','sevrage',
                                     'soin','stock','autre')),
  echeance date not null,
  assigne_a uuid,
  statut text not null default 'a_faire' check (statut in ('a_faire','faite','annulee')),
  source text not null default 'manuel' check (source in ('auto','manuel')),
  objet_type text,
  objet_id uuid,
  unique (ferme_id, id),
  foreign key (ferme_id, assigne_a) references public.personnel(ferme_id, id)
);
create unique index taches_auto_uk on public.taches (ferme_id, type, objet_type, objet_id, echeance)
  where source = 'auto' and statut <> 'annulee';
create index taches_a_faire_idx on public.taches (ferme_id, echeance) where statut = 'a_faire';

create table public.alertes (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  type text not null check (type in ('mortalite_anormale','mortalite_naissance','ecart_comptage',
                                     'stock_bas','peremption','delai_attente','rappel_soin',
                                     'retard_palpation','retard_mise_bas','pesee_manquee',
                                     'croissance_faible','gestation_hors_fenetre',
                                     'action_corrective_retard')),
  gravite text not null default 'attention' check (gravite in ('info','attention','critique')),
  objet_type text,
  objet_id uuid,
  message text not null,
  statut text not null default 'active' check (statut in ('active','vue','resolue')),
  resolue_le timestamptz,
  resolue_par uuid,
  unique (ferme_id, id),
  check ((statut = 'resolue') = (resolue_le is not null))
);
create unique index alertes_active_uk on public.alertes (ferme_id, type, objet_type, objet_id)
  nulls not distinct where statut = 'active';

create table public.investigations_mortalite (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  code text not null,
  ouverte_le date not null,
  declencheur text not null check (declencheur in ('alerte','manuel')),
  alerte_id uuid,
  perimetre text not null check (perimetre in ('lot','portee','batiment','ferme')),
  lot_id uuid,
  portee_id uuid,
  batiment_id uuid,
  hypotheses text,
  examens text,
  responsable_id uuid not null,
  statut text not null default 'ouverte' check (statut in ('ouverte','en_cours','close')),
  cause_retenue_code text,
  conclusion text,
  close_le date,
  unique (ferme_id, id),
  unique (ferme_id, code),
  foreign key (ferme_id, alerte_id) references public.alertes(ferme_id, id),
  foreign key (ferme_id, lot_id) references public.lots(ferme_id, id),
  foreign key (ferme_id, portee_id) references public.portees(ferme_id, id),
  foreign key (ferme_id, batiment_id) references public.batiments(ferme_id, id),
  foreign key (ferme_id, responsable_id) references public.personnel(ferme_id, id),
  check (case perimetre
           when 'lot' then lot_id is not null
           when 'portee' then portee_id is not null
           when 'batiment' then batiment_id is not null
           else num_nonnulls(lot_id, portee_id, batiment_id) = 0 end),
  check (statut <> 'close' or (cause_retenue_code is not null and nullif(btrim(conclusion), '') is not null
                               and close_le is not null)),
  check (declencheur <> 'alerte' or alerte_id is not null)
);

create table public.investigation_mortalites (
  ferme_id uuid not null references public.fermes(id),
  investigation_id uuid not null,
  mortalite_id uuid not null,
  primary key (investigation_id, mortalite_id),
  foreign key (ferme_id, investigation_id) references public.investigations_mortalite(ferme_id, id),
  foreign key (ferme_id, mortalite_id) references public.mortalites(ferme_id, id)
);

create table public.actions_correctives (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  investigation_id uuid not null,
  description text not null,
  responsable_id uuid not null,
  echeance date not null,
  statut text not null default 'a_faire' check (statut in ('a_faire','en_cours','faite','abandonnee')),
  faite_le date,
  resultat text,
  unique (ferme_id, id),
  foreign key (ferme_id, investigation_id) references public.investigations_mortalite(ferme_id, id),
  foreign key (ferme_id, responsable_id) references public.personnel(ferme_id, id),
  check ((statut = 'faite') = (faite_le is not null))
);

-- =====================================================================
-- Tables techniques
-- =====================================================================

create table public.appareils (
  id uuid primary key default gen_random_uuid(),
  profil_id uuid not null references public.profils(id),
  jeton_push text not null unique,
  plateforme text not null check (plateforme in ('android','ios','web')),
  vu_le timestamptz not null default now()
);

create table public.operations_traitees (
  id uuid primary key,                         -- identifiant d'opération généré par le téléphone
  profil_id uuid,
  fonction text not null,
  resultat jsonb,
  recu_le timestamptz not null default now()
);
comment on table public.operations_traitees is 'Idempotence (RG-22) : une opération rejouée renvoie le même résultat sans rien recréer.';

-- =====================================================================
-- Colonnes communes et horodatage
-- =====================================================================

do $$
declare t text;
begin
  foreach t in array array[
    'organisations','fermes','batiments','cages','profils','membres_ferme',
    'listes_valeurs','races','couleurs_boucle','courbes_croissance','parametres',
    'personnel','tiers',
    'animaux','saillies','portees','lots','affectations_cage','pesees','controles_portees',
    'avances_personnel','bulletins_paie','lignes_paie','paiements_salaire',
    'produits','lots_fabrication','depenses','depense_lignes',
    'visites_veterinaires','interventions_sanitaires','mouvements_stock',
    'ventes','vente_lignes','encaissements',
    'mortalites','mouvements_effectif','taches','alertes',
    'investigations_mortalite','investigation_mortalites','actions_correctives'
  ] loop
    call lepus.ajouter_colonnes_communes(t);
  end loop;
end;
$$;

-- =====================================================================
-- Déclencheurs d'intégrité (règles qui touchent plusieurs tables)
-- Les contrôles d'effectif et de stock disponibles (RG-02, RG-15) sont
-- faits sous verrou dans les fonctions RPC (étape 3).
-- =====================================================================

-- RG-13 : père mâle, mère femelle, nés avant l'animal
create or replace function lepus.tg_animaux_parents()
returns trigger
language plpgsql
set search_path = ''
as $$
declare v_sexe char(1); v_naiss date;
begin
  if new.pere_id is not null then
    select sexe, date_naissance into v_sexe, v_naiss from public.animaux where id = new.pere_id;
    if v_sexe <> 'M' then raise exception 'PERE_NON_MALE: le père doit être un mâle' using errcode = 'P0001'; end if;
    if v_naiss >= new.date_naissance then raise exception 'PARENT_TROP_JEUNE: le père doit être né avant l''animal' using errcode = 'P0001'; end if;
  end if;
  if new.mere_id is not null then
    select sexe, date_naissance into v_sexe, v_naiss from public.animaux where id = new.mere_id;
    if v_sexe <> 'F' then raise exception 'MERE_NON_FEMELLE: la mère doit être une femelle' using errcode = 'P0001'; end if;
    if v_naiss >= new.date_naissance then raise exception 'PARENT_TROP_JEUNE: la mère doit être née avant l''animal' using errcode = 'P0001'; end if;
  end if;
  return new;
end;
$$;
create trigger tg_animaux_parents before insert or update of pere_id, mere_id, date_naissance
  on public.animaux for each row execute function lepus.tg_animaux_parents();

-- RG-04 : sexes des reproducteurs d'une saillie
create or replace function lepus.tg_saillies_sexes()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if (select sexe from public.animaux where id = new.femelle_id) <> 'F' then
    raise exception 'FEMELLE_INVALIDE: l''animal choisi comme femelle n''est pas une femelle' using errcode = 'P0001';
  end if;
  if (select sexe from public.animaux where id = new.male_id) <> 'M' then
    raise exception 'MALE_INVALIDE: l''animal choisi comme mâle n''est pas un mâle' using errcode = 'P0001';
  end if;
  return new;
end;
$$;
create trigger tg_saillies_sexes before insert or update of femelle_id, male_id
  on public.saillies for each row execute function lepus.tg_saillies_sexes();

-- RG-06 / RG-07 : mère = femelle de la saillie ; mise bas dans la fenêtre J+28–J+35
create or replace function lepus.tg_portees_coherence()
returns trigger
language plpgsql
set search_path = ''
as $$
declare v_femelle uuid; v_date_saillie date; v_min numeric; v_max numeric; v_jours int;
begin
  select femelle_id, date_saillie into v_femelle, v_date_saillie
  from public.saillies where id = new.saillie_id;
  if new.mere_id <> v_femelle then
    raise exception 'MERE_INCOHERENTE: la mère de la portée doit être la femelle de la saillie' using errcode = 'P0001';
  end if;
  v_min := coalesce(public.f_parametre(new.ferme_id, 'fenetre_mise_bas_min'), 28);
  v_max := coalesce(public.f_parametre(new.ferme_id, 'fenetre_mise_bas_max'), 35);
  v_jours := new.date_naissance - v_date_saillie;
  if (v_jours < v_min or v_jours > v_max) and nullif(btrim(new.motif_derogation), '') is null then
    raise exception 'GESTATION_HORS_FENETRE: mise bas % jours après la saillie (attendu % à %) ; un motif de dérogation est obligatoire',
      v_jours, v_min, v_max using errcode = 'P0001';
  end if;
  return new;
end;
$$;
create trigger tg_portees_coherence before insert or update of saillie_id, mere_id, date_naissance, motif_derogation
  on public.portees for each row execute function lepus.tg_portees_coherence();

-- Médicaments et vaccins : suivi de péremption imposé
create or replace function lepus.tg_produits_peremption()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.categorie in ('medicament','vaccin') then
    new.suivi_peremption := true;
  end if;
  return new;
end;
$$;
create trigger tg_produits_peremption before insert or update of categorie, suivi_peremption
  on public.produits for each row execute function lepus.tg_produits_peremption();

-- Lot de fabrication : péremption obligatoire si le produit est suivi
create or replace function lepus.tg_lots_fabrication_peremption()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.date_peremption is null
     and (select suivi_peremption from public.produits where id = new.produit_id) then
    raise exception 'PEREMPTION_OBLIGATOIRE: la date de péremption est obligatoire pour ce produit' using errcode = 'P0001';
  end if;
  return new;
end;
$$;
create trigger tg_lots_fabrication_peremption before insert or update of date_peremption, produit_id
  on public.lots_fabrication for each row execute function lepus.tg_lots_fabrication_peremption();

-- Mouvement de stock : lot de fabrication obligatoire pour un produit suivi, et du même produit
create or replace function lepus.tg_mouvements_stock_lot()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.lot_fabrication_id is null then
    if (select suivi_peremption from public.produits where id = new.produit_id) then
      raise exception 'LOT_FABRICATION_OBLIGATOIRE: indiquez le lot de fabrication (numéro et péremption)' using errcode = 'P0001';
    end if;
  elsif (select produit_id from public.lots_fabrication where id = new.lot_fabrication_id) <> new.produit_id then
    raise exception 'LOT_FABRICATION_INCOHERENT: ce lot de fabrication appartient à un autre produit' using errcode = 'P0001';
  end if;
  return new;
end;
$$;
create trigger tg_mouvements_stock_lot before insert or update of lot_fabrication_id, produit_id
  on public.mouvements_stock for each row execute function lepus.tg_mouvements_stock_lot();

-- RG-19 : bulletin validé = verrouillé
create or replace function lepus.tg_bulletins_verrou()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if old.statut <> 'brouillon' then
    if (new.personnel_id, new.periode_debut, new.periode_fin, new.salaire_base,
        new.total_gains, new.total_retenues, new.net_a_payer, new.code)
       is distinct from
       (old.personnel_id, old.periode_debut, old.periode_fin, old.salaire_base,
        old.total_gains, old.total_retenues, old.net_a_payer, old.code)
       or new.statut = 'brouillon' then
      raise exception 'BULLETIN_VERROUILLE: un bulletin validé ne peut plus être modifié' using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;
create trigger tg_bulletins_verrou before update on public.bulletins_paie
  for each row execute function lepus.tg_bulletins_verrou();

create or replace function lepus.tg_lignes_paie_verrou()
returns trigger
language plpgsql
set search_path = ''
as $$
declare v_statut text;
begin
  select statut into v_statut from public.bulletins_paie
  where id = coalesce(new.bulletin_id, old.bulletin_id);
  if v_statut <> 'brouillon' then
    raise exception 'BULLETIN_VERROUILLE: les lignes d''un bulletin validé ne peuvent plus être modifiées' using errcode = 'P0001';
  end if;
  return coalesce(new, old);
end;
$$;
create trigger tg_lignes_paie_verrou before insert or update or delete on public.lignes_paie
  for each row execute function lepus.tg_lignes_paie_verrou();

-- RG-21 : pas de suppression physique des données métier
create or replace function lepus.tg_interdire_suppression()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'SUPPRESSION_INTERDITE: utilisez l''annulation (avec motif) au lieu de supprimer' using errcode = 'P0001';
end;
$$;

-- =====================================================================
-- Journal d'audit (RG-21)
-- =====================================================================

create or replace function lepus.tg_journaliser()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_apres jsonb := case when tg_op = 'DELETE' then null else to_jsonb(new) end;
  v_avant jsonb := case when tg_op = 'INSERT' then null else to_jsonb(old) end;
  v_action text;
  v_ligne jsonb := coalesce(v_apres, v_avant);
begin
  if tg_op = 'INSERT' then
    v_action := 'insert';
  elsif (v_avant ->> 'annule_le') is null and (v_apres ->> 'annule_le') is not null then
    v_action := 'annulation';
  elsif tg_table_name in ('bulletins_paie','ventes') and (v_avant ->> 'statut') is distinct from (v_apres ->> 'statut')
        and (v_apres ->> 'statut') in ('valide','validee') then
    v_action := 'validation';
  else
    v_action := 'update';
  end if;

  insert into public.journal_audit (ferme_id, table_nom, ligne_id, action, avant, apres, profil_id, motif)
  values (
    nullif(v_ligne ->> 'ferme_id', '')::uuid,
    tg_table_name,
    (v_ligne ->> 'id')::uuid,
    v_action,
    v_avant,
    v_apres,
    lepus.utilisateur(),
    v_apres ->> 'motif_annulation'
  );
  return null;
end;
$$;

do $$
declare t text;
begin
  foreach t in array array[
    'fermes','batiments','cages','membres_ferme','couleurs_boucle','parametres',
    'personnel','tiers',
    'animaux','saillies','portees','lots','affectations_cage','pesees','controles_portees',
    'avances_personnel','bulletins_paie','lignes_paie','paiements_salaire',
    'produits','lots_fabrication','depenses','depense_lignes',
    'visites_veterinaires','interventions_sanitaires','mouvements_stock',
    'ventes','vente_lignes','encaissements',
    'mortalites','mouvements_effectif','investigations_mortalite','actions_correctives'
  ] loop
    execute format(
      'create trigger tg_%1$s_journal after insert or update on public.%1$I for each row execute function lepus.tg_journaliser()', t);
    -- Exception : les lignes d'un bulletin en brouillon sont recalculées (le verrou
    -- tg_lignes_paie_verrou interdit toute suppression une fois le bulletin validé).
    if t <> 'lignes_paie' then
      execute format(
        'create trigger tg_%1$s_sans_suppression before delete on public.%1$I for each row execute function lepus.tg_interdire_suppression()', t);
    end if;
  end loop;
end;
$$;

-- Le journal lui-même est en ajout seul
create or replace function lepus.tg_journal_immuable()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'JOURNAL_IMMUABLE: le journal d''audit ne peut être ni modifié ni supprimé' using errcode = 'P0001';
end;
$$;
create trigger tg_journal_immuable before update or delete on public.journal_audit
  for each row execute function lepus.tg_journal_immuable();

-- =====================================================================
-- VUES DE CALCUL (security_invoker : la RLS de l'utilisateur s'applique)
-- =====================================================================

-- Chaque mouvement vu depuis chaque groupe concerné : + à la destination, − à la source
create view public.v_mouvements_effectif_signes
with (security_invoker = true) as
select m.ferme_id, m.id as mouvement_id, m.date_mouvement, m.type,
       'portee'::text as sujet_type, m.dest_portee_id as sujet_id, m.quantite as delta
from public.mouvements_effectif m where m.dest_portee_id is not null and m.annule_le is null
union all
select m.ferme_id, m.id, m.date_mouvement, m.type, 'lot', m.dest_lot_id, m.quantite
from public.mouvements_effectif m where m.dest_lot_id is not null and m.annule_le is null
union all
select m.ferme_id, m.id, m.date_mouvement, m.type, 'animal', m.dest_animal_id, m.quantite
from public.mouvements_effectif m where m.dest_animal_id is not null and m.annule_le is null
union all
select m.ferme_id, m.id, m.date_mouvement, m.type, 'portee', m.source_portee_id, -m.quantite
from public.mouvements_effectif m where m.source_portee_id is not null and m.annule_le is null
union all
select m.ferme_id, m.id, m.date_mouvement, m.type, 'lot', m.source_lot_id, -m.quantite
from public.mouvements_effectif m where m.source_lot_id is not null and m.annule_le is null
union all
select m.ferme_id, m.id, m.date_mouvement, m.type, 'animal', m.source_animal_id, -m.quantite
from public.mouvements_effectif m where m.source_animal_id is not null and m.annule_le is null;

-- RG-01 : effectif d'un groupe à une date (incluse)
create or replace function public.f_effectif(p_sujet_type text, p_sujet_id uuid, p_date date default current_date)
returns integer
language sql
stable
security invoker
set search_path = ''
as $$
  select coalesce(sum(s.delta), 0)::integer
  from public.v_mouvements_effectif_signes s
  where s.sujet_type = p_sujet_type and s.sujet_id = p_sujet_id and s.date_mouvement <= p_date
$$;

create view public.v_effectif_portee
with (security_invoker = true) as
select p.ferme_id, p.id as portee_id, p.code, p.mere_id, p.date_naissance,
       (current_date - p.date_naissance) as age_jours,
       p.nes_vivants, p.nes_morts, p.nes_totaux, p.statut,
       coalesce(sum(s.delta) filter (where s.type = 'naissance'), 0)::int            as entrees_naissance,
       coalesce(sum(s.delta) filter (where s.type = 'adoption' and s.delta > 0), 0)::int  as adoptions_recues,
       coalesce(-sum(s.delta) filter (where s.type = 'adoption' and s.delta < 0), 0)::int as adoptions_cedees,
       coalesce(-sum(s.delta) filter (where s.type = 'mortalite'), 0)::int            as morts,
       coalesce(-sum(s.delta) filter (where s.type = 'sevrage'), 0)::int              as sevres,
       coalesce(-sum(s.delta) filter (where s.type = 'selection_reproducteur'), 0)::int as selectionnes,
       coalesce(-sum(s.delta) filter (where s.type in ('vente','reforme','consommation','don')), 0)::int as autres_sorties,
       coalesce(sum(s.delta) filter (where s.type in ('ajustement_inventaire','reprise_historique')), 0)::int as ajustements,
       coalesce(sum(s.delta), 0)::int as effectif
from public.portees p
left join public.v_mouvements_effectif_signes s on s.sujet_type = 'portee' and s.sujet_id = p.id
where p.annule_le is null
group by p.id;

create view public.v_effectif_lot
with (security_invoker = true) as
select l.ferme_id, l.id as lot_id, l.code, l.date_constitution, l.statut, l.objectif,
       coalesce(sum(s.delta) filter (where s.delta > 0), 0)::int                       as entrees,
       coalesce(-sum(s.delta) filter (where s.type = 'mortalite'), 0)::int            as morts,
       coalesce(-sum(s.delta) filter (where s.type = 'vente'), 0)::int                as vendus,
       coalesce(-sum(s.delta) filter (where s.type = 'transfert' and s.delta < 0), 0)::int as transferes,
       coalesce(-sum(s.delta) filter (where s.type = 'selection_reproducteur'), 0)::int as selectionnes,
       coalesce(-sum(s.delta) filter (where s.type in ('reforme','consommation','don')), 0)::int as autres_sorties,
       coalesce(sum(s.delta), 0)::int as effectif,
       case when coalesce(sum(s.delta) filter (where s.delta > 0), 0) = 0 then null
            else round(coalesce(-sum(s.delta) filter (where s.type = 'mortalite'), 0)::numeric
                       / sum(s.delta) filter (where s.delta > 0), 4) end as taux_mortalite
from public.lots l
left join public.v_mouvements_effectif_signes s on s.sujet_type = 'lot' and s.sujet_id = l.id
where l.annule_le is null
group by l.id;

-- Saillies : dates suggérées (palpation immédiatement ; mise bas après palpation positive)
create view public.v_saillies
with (security_invoker = true) as
select s.ferme_id, s.id as saillie_id, s.femelle_id, s.male_id, s.date_saillie, s.type,
       s.date_palpation, s.resultat_palpation,
       s.date_saillie + coalesce(public.f_parametre(s.ferme_id, 'delai_palpation'), 12)::int as date_palpation_suggeree,
       case when s.resultat_palpation = 'positive'
            then s.date_saillie + coalesce(public.f_parametre(s.ferme_id, 'duree_gestation'), 31)::int end
         as date_mise_bas_suggeree,
       p.id as portee_id,
       p.date_naissance as date_mise_bas_reelle,
       p.date_naissance - s.date_saillie as duree_gestation_reelle,
       case
         when p.id is not null then 'mise_bas'
         when s.resultat_palpation = 'negative' then 'palpation_negative'
         when current_date > s.date_saillie + coalesce(public.f_parametre(s.ferme_id, 'fenetre_mise_bas_max'), 35)::int
           then 'echec'
         when s.resultat_palpation = 'positive' then 'gestante'
         else 'en_attente_palpation'
       end as issue
from public.saillies s
left join public.portees p on p.saillie_id = s.id and p.annule_le is null
where s.annule_le is null;

-- RG-08 : statut reproductif déduit des événements
create view public.v_statut_femelle
with (security_invoker = true) as
with derniere_saillie as (
  select distinct on (vs.femelle_id) vs.*
  from public.v_saillies vs
  order by vs.femelle_id, vs.date_saillie desc
),
portee_active as (
  select distinct on (ep.mere_id) ep.mere_id, ep.portee_id, ep.effectif
  from public.v_effectif_portee ep
  where ep.statut = 'allaitement' and ep.effectif > 0
  order by ep.mere_id, ep.date_naissance desc
)
select a.ferme_id, a.id as animal_id, a.code,
       case
         when pa.portee_id is not null then 'allaitante'
         when ds.issue = 'gestante' then 'gestante'
         when ds.issue = 'en_attente_palpation' then 'saillie'
         else 'vide'
       end as statut_reproductif,
       ds.saillie_id as derniere_saillie_id,
       ds.date_saillie as derniere_saillie,
       ds.date_palpation_suggeree,
       ds.date_mise_bas_suggeree,
       pa.portee_id as portee_en_cours_id,
       pa.effectif as lapereaux_sous_mere
from public.animaux a
left join derniere_saillie ds on ds.femelle_id = a.id
left join portee_active pa on pa.mere_id = a.id
where a.sexe = 'F' and a.statut = 'actif' and a.annule_le is null;

-- Stock par produit : quantité, coût moyen pondéré des entrées, consommation, couverture
create view public.v_stock
with (security_invoker = true) as
with m as (
  select ms.*,
         case when ms.type in ('entree','ajustement_plus') then ms.quantite else -ms.quantite end as delta
  from public.mouvements_stock ms
  where ms.annule_le is null
)
select p.ferme_id, p.id as produit_id, p.nom, p.categorie, p.unite_stock, p.seuil_min, p.jours_stock_min,
       coalesce(sum(m.delta), 0) as quantite,
       case when sum(m.quantite) filter (where m.type = 'entree') > 0
            then round(sum(m.quantite * m.cout_unitaire) filter (where m.type = 'entree')
                       / sum(m.quantite) filter (where m.type = 'entree'), 2) end as cout_moyen,
       round(coalesce(sum(m.quantite) filter (where m.type in ('distribution','traitement')
                                         and m.date_mouvement > current_date - 7), 0) / 7.0, 3)
         as consommation_jour_7j,
       case when coalesce(sum(m.quantite) filter (where m.type in ('distribution','traitement')
                                             and m.date_mouvement > current_date - 7), 0) > 0
            then floor(coalesce(sum(m.delta), 0)
                       / (sum(m.quantite) filter (where m.type in ('distribution','traitement')
                                                  and m.date_mouvement > current_date - 7) / 7.0))::int
       end as jours_restants,
       (coalesce(sum(m.delta), 0) < p.seuil_min) as sous_seuil
from public.produits p
left join m on m.produit_id = p.id
where p.annule_le is null and p.stockable
group by p.id;

-- Stock restant par lot de fabrication (péremption, FEFO)
create view public.v_stock_lots
with (security_invoker = true) as
select lf.ferme_id, lf.id as lot_fabrication_id, lf.produit_id, lf.numero_lot, lf.date_peremption,
       lf.date_peremption - current_date as jours_avant_peremption,
       coalesce(sum(case when ms.type in ('entree','ajustement_plus') then ms.quantite else -ms.quantite end), 0)
         as quantite
from public.lots_fabrication lf
left join public.mouvements_stock ms on ms.lot_fabrication_id = lf.id and ms.annule_le is null
where lf.annule_le is null
group by lf.id;

-- Remplace l'onglet 14_Effectifs
create view public.v_effectifs_ferme
with (security_invoker = true) as
select f.id as ferme_id,
  (select count(*) from public.animaux a where a.ferme_id = f.id and a.statut = 'actif'
     and a.sexe = 'M' and a.categorie = 'reproducteur' and a.annule_le is null)::int as males_reproducteurs,
  (select count(*) from public.animaux a where a.ferme_id = f.id and a.statut = 'actif'
     and a.sexe = 'F' and a.categorie = 'reproducteur' and a.annule_le is null)::int as femelles_reproductrices,
  (select count(*) from public.v_statut_femelle v where v.ferme_id = f.id and v.statut_reproductif = 'gestante')::int as femelles_gestantes,
  (select count(*) from public.v_statut_femelle v where v.ferme_id = f.id and v.statut_reproductif = 'allaitante')::int as femelles_allaitantes,
  (select count(*) from public.v_statut_femelle v where v.ferme_id = f.id and v.statut_reproductif in ('vide','saillie'))::int as femelles_vides_ou_saillies,
  (select count(*) from public.animaux a where a.ferme_id = f.id and a.statut = 'actif'
     and a.categorie = 'futur_reproducteur' and a.annule_le is null)::int as futurs_reproducteurs,
  (select coalesce(sum(ep.effectif), 0) from public.v_effectif_portee ep where ep.ferme_id = f.id)::int as lapereaux_sous_mere,
  (select coalesce(sum(el.effectif), 0) from public.v_effectif_lot el where el.ferme_id = f.id)::int as lapins_engraissement,
  ((select count(*) from public.animaux a where a.ferme_id = f.id and a.statut = 'actif' and a.annule_le is null)
   + (select coalesce(sum(ep.effectif), 0) from public.v_effectif_portee ep where ep.ferme_id = f.id)
   + (select coalesce(sum(el.effectif), 0) from public.v_effectif_lot el where el.ferme_id = f.id))::int as effectif_total
from public.fermes f;

-- =====================================================================
-- Sécurité par défaut : RLS activée sur toutes les tables, sans politique.
-- Tant que l'étape 2 (politiques par ferme et par rôle) n'est pas appliquée,
-- l'API Supabase ne renvoie AUCUNE ligne : rien n'est exposé par erreur.
-- =====================================================================
do $$
declare t record;
begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t.tablename);
  end loop;
end;
$$;
