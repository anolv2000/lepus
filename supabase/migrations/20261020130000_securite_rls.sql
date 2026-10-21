-- =====================================================================
-- LEPUS 2 — Migration 3 : sécurité (RLS par ferme et par rôle)
-- Phase 2, étape 2. Applique la matrice des 7 rôles de la conception :
--   A administrer · V corriger/valider · S saisir · L lire.
--
-- Principes :
--   * aucun accès anonyme (rôle anon) ;
--   * chaque ligne n'est visible que des membres actifs de SA ferme ;
--   * les registres et événements (mouvements, portées, mortalités, soins,
--     dépenses, paie…) ne s'écrivent QUE par les fonctions RPC de l'étape 3 :
--     le rôle « authenticated » n'a sur eux que le droit de lecture ;
--   * les fiches et référentiels s'écrivent directement, selon le rôle ;
--   * le salaire de base n'est lisible que du propriétaire et du comptable.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Utilisateur courant : PostgREST récent transmet le jeton dans
-- request.jwt.claims (JSON) ; les anciennes versions dans request.jwt.claim.sub.
-- On lit les deux (même logique que auth.uid() de Supabase).
-- ---------------------------------------------------------------------
create or replace function lepus.utilisateur()
returns uuid
language sql
stable
set search_path = ''
as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.sub', true), ''),
    (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')
  )::uuid
$$;

-- ---------------------------------------------------------------------
-- Fonctions d'appartenance (security definer : lisent membres_ferme sans
-- dépendre de ses propres politiques, ce qui évite toute récursion)
-- ---------------------------------------------------------------------

-- Rôle de l'utilisateur courant dans une ferme (null s'il n'en est pas membre actif)
create or replace function lepus.role_dans(p_ferme_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select m.role
  from public.membres_ferme m
  join public.profils p on p.id = m.profil_id
  where m.ferme_id = p_ferme_id
    and m.profil_id = lepus.utilisateur()
    and m.actif and p.actif
    and m.annule_le is null
  limit 1
$$;

-- L'utilisateur a-t-il l'un de ces rôles dans la ferme ?
create or replace function lepus.a_role(p_ferme_id uuid, p_roles text[])
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(lepus.role_dans(p_ferme_id) = any (p_roles), false)
$$;

create or replace function lepus.est_membre(p_ferme_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select lepus.role_dans(p_ferme_id) is not null
$$;

-- Organisations dont l'utilisateur est membre (par au moins une ferme)
create or replace function lepus.mes_organisations()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select distinct f.organisation_id
  from public.membres_ferme m
  join public.fermes f on f.id = m.ferme_id
  join public.profils p on p.id = m.profil_id
  where m.profil_id = lepus.utilisateur() and m.actif and p.actif and m.annule_le is null
$$;

-- L'utilisateur a-t-il l'un de ces rôles dans au moins une ferme de l'organisation ?
create or replace function lepus.a_role_organisation(p_organisation_id uuid, p_roles text[])
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.membres_ferme m
    join public.fermes f on f.id = m.ferme_id
    join public.profils p on p.id = m.profil_id
    where f.organisation_id = p_organisation_id
      and m.profil_id = lepus.utilisateur()
      and m.actif and p.actif and m.annule_le is null
      and m.role = any (p_roles)
  )
$$;

grant usage on schema lepus to authenticated;
-- unaccent (index « casse et accents ignorés ») : déjà accordé sur Supabase, explicité ici
grant usage on schema extensions to authenticated;
grant execute on function lepus.role_dans(uuid), lepus.a_role(uuid, text[]), lepus.est_membre(uuid),
                          lepus.mes_organisations(), lepus.a_role_organisation(uuid, text[]),
                          lepus.utilisateur(), lepus.normaliser(text)
  to authenticated;

-- ---------------------------------------------------------------------
-- Droits de base
-- ---------------------------------------------------------------------
revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;
revoke execute on all functions in schema public from anon;
alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke execute on functions from anon;

-- Tables réservées aux fonctions RPC (étape 3) : lecture seule pour l'application
do $$
declare t text;
begin
  foreach t in array array[
    'saillies','portees','controles_portees','pesees','mortalites','mouvements_effectif',
    'interventions_sanitaires','mouvements_stock','depenses','depense_lignes','encaissements',
    'bulletins_paie','lignes_paie','paiements_salaire','journal_audit','affectations_cage'
  ] loop
    execute format('revoke insert, update, delete, truncate on public.%I from authenticated', t);
  end loop;
end;
$$;
revoke all on public.operations_traitees from authenticated;   -- usage interne des RPC uniquement
revoke insert, update, delete, truncate on public.animaux from authenticated;
grant update (couleur_boucle_id, race_id, date_naissance, date_naissance_estimee, pere_id, mere_id,
              fournisseur_id, categorie, robe, observations)
  on public.animaux to authenticated;   -- fiche modifiable ; création et sorties par RPC

-- Salaire : colonne masquée (l'application liste ses colonnes au lieu de « select * »)
revoke select on public.personnel from authenticated;
grant select (id, ferme_id, profil_id, nom, prenom, fonction_code, telephone, email, adresse,
              type_contrat_code, date_debut, date_fin, actif,
              cree_le, cree_par, modifie_le, modifie_par, annule_le, annule_par,
              motif_annulation, ancien_id, observations)
  on public.personnel to authenticated;

-- ---------------------------------------------------------------------
-- Générateur de politiques pour les tables par ferme
--   p_lecture  : rôles autorisés à lire
--   p_ecriture : rôles autorisés à créer et modifier (null = écriture par RPC seulement)
-- ---------------------------------------------------------------------
create or replace procedure lepus.politiques_ferme(p_table text, p_lecture text[], p_ecriture text[])
language plpgsql
set search_path = ''
as $$
begin
  execute format(
    'create policy %I on public.%I for select to authenticated using (lepus.a_role(ferme_id, %L::text[]))',
    p_table || '_lecture', p_table, p_lecture);
  if p_ecriture is not null then
    execute format(
      'create policy %I on public.%I for insert to authenticated with check (lepus.a_role(ferme_id, %L::text[]))',
      p_table || '_creation', p_table, p_ecriture);
    execute format(
      'create policy %I on public.%I for update to authenticated using (lepus.a_role(ferme_id, %L::text[])) with check (lepus.a_role(ferme_id, %L::text[]))',
      p_table || '_modification', p_table, p_ecriture, p_ecriture);
  end if;
end;
$$;

-- Groupes de rôles (matrice de la conception, onglet Vue d'ensemble)
do $$
declare
  tous     text[] := array['proprietaire','administrateur','responsable_elevage','animalier',
                           'agent_sante','comptable','consultation'];
  admin    text[] := array['proprietaire','administrateur'];
  elevage_v text[] := array['proprietaire','administrateur','responsable_elevage'];
  elevage_s text[] := array['proprietaire','administrateur','responsable_elevage','animalier'];
  invest_l text[] := array['proprietaire','administrateur','responsable_elevage','animalier',
                           'agent_sante','consultation'];
  invest_s text[] := array['proprietaire','administrateur','responsable_elevage','agent_sante'];
  sante_v  text[] := array['proprietaire','administrateur','responsable_elevage','agent_sante'];
  stock_s  text[] := array['proprietaire','administrateur','responsable_elevage','animalier','agent_sante'];
  finance_l text[] := array['proprietaire','administrateur','responsable_elevage','comptable','consultation'];
  finance_s text[] := array['proprietaire','administrateur','responsable_elevage','comptable'];
  personnel_l text[] := array['proprietaire','administrateur','responsable_elevage','comptable'];
  paie     text[] := array['proprietaire','comptable'];
  saisie   text[] := array['proprietaire','administrateur','responsable_elevage','animalier',
                           'agent_sante','comptable'];
begin
  -- Infrastructures
  call lepus.politiques_ferme('batiments',  tous, admin);
  call lepus.politiques_ferme('cages',      tous, admin);
  call lepus.politiques_ferme('couleurs_boucle', tous, admin);

  -- Élevage (événements : écriture par RPC)
  call lepus.politiques_ferme('animaux',            tous, null);
  call lepus.politiques_ferme('saillies',           tous, null);
  call lepus.politiques_ferme('portees',            tous, null);
  call lepus.politiques_ferme('controles_portees',  tous, null);
  call lepus.politiques_ferme('pesees',             tous, null);
  call lepus.politiques_ferme('affectations_cage',  tous, null);
  call lepus.politiques_ferme('mouvements_effectif', tous, null);
  call lepus.politiques_ferme('mortalites',         tous, null);
  call lepus.politiques_ferme('lots',               tous, elevage_v);

  -- Suivi des mortalités
  call lepus.politiques_ferme('investigations_mortalite', invest_l, invest_s);
  call lepus.politiques_ferme('investigation_mortalites', invest_l, invest_s);
  call lepus.politiques_ferme('actions_correctives',      invest_l, invest_s);

  -- Santé
  call lepus.politiques_ferme('interventions_sanitaires', tous, null);
  call lepus.politiques_ferme('visites_veterinaires',     tous, sante_v);

  -- Stocks
  call lepus.politiques_ferme('produits',          tous, elevage_v);
  call lepus.politiques_ferme('lots_fabrication',  tous, stock_s);
  call lepus.politiques_ferme('mouvements_stock',  tous, null);

  -- Finances et ventes
  call lepus.politiques_ferme('depenses',       finance_l, null);
  call lepus.politiques_ferme('depense_lignes', finance_l, null);
  call lepus.politiques_ferme('ventes',         finance_l, finance_s);
  call lepus.politiques_ferme('vente_lignes',   finance_l, finance_s);
  call lepus.politiques_ferme('encaissements',  finance_l, null);

  -- Personnel et paie
  call lepus.politiques_ferme('personnel',          personnel_l, admin);
  call lepus.politiques_ferme('avances_personnel',  paie, paie);
  call lepus.politiques_ferme('bulletins_paie',     paie, null);
  call lepus.politiques_ferme('lignes_paie',        paie, null);
  call lepus.politiques_ferme('paiements_salaire',  paie, null);

  -- Tâches et alertes
  call lepus.politiques_ferme('taches',   tous, saisie);
  call lepus.politiques_ferme('alertes',  tous, sante_v);

  -- Journal d'audit
  call lepus.politiques_ferme('journal_audit', admin, null);
end;
$$;

-- Une vente validée ou annulée ne se modifie plus directement (RPC uniquement)
create policy ventes_brouillon_seulement on public.ventes as restrictive for update to authenticated
  using (statut = 'brouillon') with check (statut = 'brouillon');
create policy ventes_creation_brouillon on public.ventes as restrictive for insert to authenticated
  with check (statut = 'brouillon');
create policy vente_lignes_creation_brouillon on public.vente_lignes as restrictive for insert to authenticated
  with check (exists (select 1 from public.ventes v where v.id = vente_id and v.statut = 'brouillon'));
create policy vente_lignes_modification_brouillon on public.vente_lignes as restrictive for update to authenticated
  using (exists (select 1 from public.ventes v where v.id = vente_id and v.statut = 'brouillon'))
  with check (exists (select 1 from public.ventes v where v.id = vente_id and v.statut = 'brouillon'));

-- Fiche animal : modifiable par les rôles V de l'élevage (colonnes autorisées ci-dessus)
create policy animaux_modification_fiche on public.animaux for update to authenticated
  using (lepus.a_role(ferme_id, array['proprietaire','administrateur','responsable_elevage']))
  with check (lepus.a_role(ferme_id, array['proprietaire','administrateur','responsable_elevage']));

-- Le comptable peut modifier une fiche du personnel (pour le salaire, cf. déclencheur plus bas)
create policy personnel_modification_comptable on public.personnel for update to authenticated
  using (lepus.a_role(ferme_id, array['comptable']))
  with check (lepus.a_role(ferme_id, array['comptable']));

-- ---------------------------------------------------------------------
-- Organisation, fermes, membres, profils
-- ---------------------------------------------------------------------
create policy organisations_lecture on public.organisations for select to authenticated
  using (id in (select lepus.mes_organisations()));
create policy organisations_modification on public.organisations for update to authenticated
  using (lepus.a_role_organisation(id, array['proprietaire']))
  with check (lepus.a_role_organisation(id, array['proprietaire']));

create policy fermes_lecture on public.fermes for select to authenticated
  using (lepus.est_membre(id));
create policy fermes_modification on public.fermes for update to authenticated
  using (lepus.a_role(id, array['proprietaire','administrateur']))
  with check (lepus.a_role(id, array['proprietaire','administrateur']));
-- La création d'une ferme passera par une fonction d'inscription (étape 3).

create policy membres_lecture on public.membres_ferme for select to authenticated
  using (lepus.est_membre(ferme_id));
create policy membres_creation on public.membres_ferme for insert to authenticated
  with check (lepus.a_role(ferme_id, array['proprietaire','administrateur'])
              -- seul un propriétaire peut nommer un autre propriétaire
              and (role <> 'proprietaire' or lepus.a_role(ferme_id, array['proprietaire'])));
create policy membres_modification on public.membres_ferme for update to authenticated
  using (lepus.a_role(ferme_id, array['proprietaire','administrateur'])
         -- un administrateur ne peut pas modifier la ligne d'un propriétaire
         and (role <> 'proprietaire' or lepus.a_role(ferme_id, array['proprietaire'])))
  with check (lepus.a_role(ferme_id, array['proprietaire','administrateur'])
              and (role <> 'proprietaire' or lepus.a_role(ferme_id, array['proprietaire'])));

create policy profils_lecture on public.profils for select to authenticated
  using (id = lepus.utilisateur()
         or exists (select 1 from public.membres_ferme m
                    where m.profil_id = profils.id and lepus.est_membre(m.ferme_id)));
create policy profils_modification_soi on public.profils for update to authenticated
  using (id = lepus.utilisateur()) with check (id = lepus.utilisateur());
-- Un utilisateur ne peut pas se réactiver lui-même
revoke update on public.profils from authenticated;
grant update (nom, prenom, telephone) on public.profils to authenticated;

-- ---------------------------------------------------------------------
-- Référentiels : catalogue standard (lecture pour tous les connectés) +
-- valeurs propres à l'organisation (écriture : propriétaire, administrateur)
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['listes_valeurs','races','courbes_croissance'] loop
    execute format($f$
      create policy %1$s_lecture on public.%1$I for select to authenticated
        using (organisation_id is null or organisation_id in (select lepus.mes_organisations()))
    $f$, t);
    execute format($f$
      create policy %1$s_creation on public.%1$I for insert to authenticated
        with check (organisation_id is not null
                    and lepus.a_role_organisation(organisation_id, array['proprietaire','administrateur']))
    $f$, t);
    execute format($f$
      create policy %1$s_modification on public.%1$I for update to authenticated
        using (organisation_id is not null
               and lepus.a_role_organisation(organisation_id, array['proprietaire','administrateur']))
        with check (organisation_id is not null
                    and lepus.a_role_organisation(organisation_id, array['proprietaire','administrateur']))
    $f$, t);
  end loop;
end;
$$;

create policy parametres_lecture on public.parametres for select to authenticated
  using (ferme_id is null or lepus.est_membre(ferme_id));
create policy parametres_creation on public.parametres for insert to authenticated
  with check (ferme_id is not null and lepus.a_role(ferme_id, array['proprietaire','administrateur']));
create policy parametres_modification on public.parametres for update to authenticated
  using (ferme_id is not null and lepus.a_role(ferme_id, array['proprietaire','administrateur']))
  with check (ferme_id is not null and lepus.a_role(ferme_id, array['proprietaire','administrateur']));

-- Tiers (clients, fournisseurs) : partagés par l'organisation
create policy tiers_lecture on public.tiers for select to authenticated
  using (organisation_id in (select lepus.mes_organisations()));
create policy tiers_creation on public.tiers for insert to authenticated
  with check (lepus.a_role_organisation(organisation_id,
              array['proprietaire','administrateur','responsable_elevage','comptable']));
create policy tiers_modification on public.tiers for update to authenticated
  using (lepus.a_role_organisation(organisation_id,
         array['proprietaire','administrateur','responsable_elevage','comptable']))
  with check (lepus.a_role_organisation(organisation_id,
              array['proprietaire','administrateur','responsable_elevage','comptable']));

-- Appareils : chacun gère les siens
create policy appareils_soi on public.appareils for all to authenticated
  using (profil_id = lepus.utilisateur()) with check (profil_id = lepus.utilisateur());

-- ---------------------------------------------------------------------
-- Salaires : accès réservé (propriétaire, comptable)
-- ---------------------------------------------------------------------
create or replace function public.f_salaires(p_ferme_id uuid)
returns table (personnel_id uuid, nom text, prenom text, salaire_base numeric)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, p.nom, p.prenom, p.salaire_base
  from public.personnel p
  where p.ferme_id = p_ferme_id
    and p.annule_le is null
    and lepus.a_role(p_ferme_id, array['proprietaire','comptable'])
$$;
revoke execute on function public.f_salaires(uuid) from public, anon;
grant execute on function public.f_salaires(uuid) to authenticated;

-- Le salaire se modifie par le propriétaire ou le comptable uniquement
create or replace function lepus.tg_personnel_salaire()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.salaire_base is distinct from (case when tg_op = 'UPDATE' then old.salaire_base end)
     and lepus.utilisateur() is not null
     and not lepus.a_role(new.ferme_id, array['proprietaire','comptable']) then
    raise exception 'SALAIRE_RESERVE: seuls le propriétaire et le comptable peuvent fixer un salaire' using errcode = 'P0001';
  end if;
  return new;
end;
$$;
create trigger tg_personnel_salaire before insert or update of salaire_base on public.personnel
  for each row execute function lepus.tg_personnel_salaire();
