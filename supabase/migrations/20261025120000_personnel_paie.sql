-- =====================================================================
-- LEPUS 2 — Migration 9 : personnel, paie, comptes (phase 3, étape 5b)
--
--   * Fiche du personnel : création et modification par une seule fonction
--     (listes contrôlées, salaire réservé au propriétaire et au comptable,
--     départ = date de fin + fiche inactive, jamais supprimée). La fiche
--     est reliée au compte de l'application ayant le même e-mail.
--   * Avances sur salaire (déduites ensuite par les bulletins).
--   * Comptes : ajouter à la ferme un compte existant (par e-mail) avec un
--     rôle, changer de rôle, désactiver / réactiver ; la ferme garde
--     toujours au moins un propriétaire actif.
--   * Vues de lecture : v_bulletins, v_avances, v_membres.
-- Aucune donnée n'est supprimée ; les tables existantes ne changent pas.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Fiche du personnel
-- p_fiche = {"id": "…" (absent = création), "nom", "prenom", "fonction_code", "type_contrat_code",
--            "telephone", "email", "adresse", "date_debut", "date_fin", "salaire_base", "observations"}
-- Clés absentes = inchangées (modification). "salaire_base" présent = salaire fixé (ou effacé si null).
-- ---------------------------------------------------------------------
create or replace function public.rpc_enregistrer_personnel(p_operation_id uuid, p_ferme_id uuid, p_fiche jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_id uuid := (p_fiche ->> 'id')::uuid; v_p public.personnel%rowtype; v_admin boolean; v_paie boolean;
  v_email text; v_fin date; v_profil uuid;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  v_admin := lepus.a_role(p_ferme_id, array['proprietaire','administrateur']);
  v_paie := lepus.a_role(p_ferme_id, array['proprietaire','comptable']);
  if lepus.utilisateur() is null then perform lepus.erreur('NON_CONNECTE', 'vous devez être connecté'); end if;
  if not (v_admin or v_paie) then
    perform lepus.erreur('ACCES_REFUSE', 'votre rôle ne permet pas de modifier le personnel');
  end if;
  if p_fiche ? 'salaire_base' and not v_paie then
    perform lepus.erreur('SALAIRE_RESERVE', 'seuls le propriétaire et le comptable peuvent fixer un salaire');
  end if;
  -- Le comptable (sans rôle d'administration) ne modifie que le salaire
  if not v_admin and (v_id is null or exists (select 1 from jsonb_object_keys(p_fiche) k
                                              where k not in ('id','salaire_base'))) then
    perform lepus.erreur('ACCES_REFUSE', 'le comptable ne peut modifier que le salaire');
  end if;

  if v_id is not null then
    select * into v_p from public.personnel where id = v_id and ferme_id = p_ferme_id and annule_le is null for update;
    if v_p.id is null then perform lepus.erreur('PERSONNEL_INTROUVABLE', 'fiche introuvable dans cette ferme'); end if;
  end if;

  -- Valeurs finales (clé absente = valeur actuelle)
  v_p.nom := coalesce(nullif(btrim(p_fiche ->> 'nom'), ''), case when p_fiche ? 'nom' then null else v_p.nom end);
  v_p.prenom := coalesce(nullif(btrim(p_fiche ->> 'prenom'), ''), case when p_fiche ? 'prenom' then null else v_p.prenom end);
  if v_p.nom is null or v_p.prenom is null then perform lepus.erreur('NOM_REQUIS', 'le nom et le prénom sont obligatoires'); end if;
  if p_fiche ? 'fonction_code' then v_p.fonction_code := p_fiche ->> 'fonction_code'; end if;
  if p_fiche ? 'type_contrat_code' then v_p.type_contrat_code := p_fiche ->> 'type_contrat_code'; end if;
  if not exists (select 1 from public.listes_valeurs where liste = 'fonction_personnel' and code = v_p.fonction_code and actif) then
    perform lepus.erreur('FONCTION_INVALIDE', 'choisissez la fonction dans la liste');
  end if;
  if not exists (select 1 from public.listes_valeurs where liste = 'type_contrat' and code = v_p.type_contrat_code and actif) then
    perform lepus.erreur('CONTRAT_INVALIDE', 'choisissez le type de contrat dans la liste');
  end if;
  if p_fiche ? 'telephone' then v_p.telephone := nullif(btrim(p_fiche ->> 'telephone'), ''); end if;
  if p_fiche ? 'adresse' then v_p.adresse := nullif(btrim(p_fiche ->> 'adresse'), ''); end if;
  if p_fiche ? 'observations' then v_p.observations := nullif(btrim(p_fiche ->> 'observations'), ''); end if;
  if p_fiche ? 'email' then
    v_email := lower(nullif(btrim(p_fiche ->> 'email'), ''));
    if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
      perform lepus.erreur('EMAIL_INVALIDE', 'adresse e-mail invalide');
    end if;
    v_p.email := v_email;
  end if;
  if p_fiche ? 'date_debut' then v_p.date_debut := (p_fiche ->> 'date_debut')::date; end if;
  v_p.date_debut := coalesce(v_p.date_debut, current_date);
  if p_fiche ? 'date_fin' then
    v_fin := (p_fiche ->> 'date_fin')::date;
    if v_fin is not null and v_fin < v_p.date_debut then
      perform lepus.erreur('DATE_INVALIDE', 'la date de départ précède la date d''arrivée');
    end if;
    v_p.date_fin := v_fin;
  end if;
  v_p.actif := v_p.date_fin is null or v_p.date_fin >= current_date;
  if p_fiche ? 'salaire_base' then
    if (p_fiche ->> 'salaire_base')::numeric < 0 then perform lepus.erreur('SALAIRE_INVALIDE', 'salaire invalide'); end if;
    v_p.salaire_base := (p_fiche ->> 'salaire_base')::numeric;
  end if;

  -- Fiche reliée au compte de la ferme qui a le même e-mail (si elle ne l'est pas déjà)
  if v_p.profil_id is null and v_p.email is not null then
    select pr.id into v_profil from public.profils pr
    join public.membres_ferme m on m.profil_id = pr.id and m.ferme_id = p_ferme_id and m.annule_le is null
    where lower(pr.email) = v_p.email
      and not exists (select 1 from public.personnel x where x.ferme_id = p_ferme_id and x.profil_id = pr.id
                      and x.annule_le is null and x.id is distinct from v_id)
    limit 1;
    v_p.profil_id := v_profil;
  end if;

  if v_id is null then
    v_id := gen_random_uuid();
    insert into public.personnel (id, ferme_id, profil_id, nom, prenom, fonction_code, type_contrat_code, telephone, email,
                                  adresse, date_debut, date_fin, salaire_base, actif, observations)
    values (v_id, p_ferme_id, v_p.profil_id, v_p.nom, v_p.prenom, v_p.fonction_code, v_p.type_contrat_code, v_p.telephone,
            v_p.email, v_p.adresse, v_p.date_debut, v_p.date_fin, v_p.salaire_base, v_p.actif, v_p.observations);
  else
    update public.personnel
    set profil_id = v_p.profil_id, nom = v_p.nom, prenom = v_p.prenom, fonction_code = v_p.fonction_code,
        type_contrat_code = v_p.type_contrat_code, telephone = v_p.telephone, email = v_p.email, adresse = v_p.adresse,
        date_debut = v_p.date_debut, date_fin = v_p.date_fin, salaire_base = v_p.salaire_base, actif = v_p.actif,
        observations = v_p.observations
    where id = v_id;
  end if;

  return lepus.terminer_operation(p_operation_id, 'rpc_enregistrer_personnel',
    jsonb_build_object('personnel_id', v_id, 'actif', v_p.actif, 'compte_relie', v_p.profil_id is not null));
end;
$$;

-- ---------------------------------------------------------------------
-- 2. Avance sur salaire
-- ---------------------------------------------------------------------
create or replace function public.rpc_enregistrer_avance(
  p_operation_id uuid, p_ferme_id uuid, p_personnel_id uuid, p_montant numeric, p_mode_paiement_code text,
  p_date date default null, p_observations text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_id uuid; v_date date := coalesce(p_date, current_date);
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, lepus.roles('paie'));
  if not exists (select 1 from public.personnel where id = p_personnel_id and ferme_id = p_ferme_id and annule_le is null) then
    perform lepus.erreur('PERSONNEL_INTROUVABLE', 'fiche introuvable dans cette ferme');
  end if;
  if coalesce(p_montant, 0) <= 0 then perform lepus.erreur('MONTANT_INVALIDE', 'le montant doit être positif'); end if;
  if v_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date ne peut pas être dans le futur'); end if;
  if not exists (select 1 from public.listes_valeurs where liste = 'mode_paiement' and code = p_mode_paiement_code and actif) then
    perform lepus.erreur('MODE_PAIEMENT_INVALIDE', 'mode de paiement inconnu');
  end if;
  insert into public.avances_personnel (ferme_id, personnel_id, date_avance, montant, mode_paiement_code, observations)
  values (p_ferme_id, p_personnel_id, v_date, round(p_montant), p_mode_paiement_code, nullif(btrim(p_observations), ''))
  returning id into v_id;
  return lepus.terminer_operation(p_operation_id, 'rpc_enregistrer_avance', jsonb_build_object('avance_id', v_id));
end;
$$;

-- ---------------------------------------------------------------------
-- 3. Comptes de la ferme
-- ---------------------------------------------------------------------

-- Nombre de propriétaires actifs (hors une ligne donnée)
create or replace function lepus.autres_proprietaires(p_ferme_id uuid, p_sauf uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::int from public.membres_ferme
  where ferme_id = p_ferme_id and role = 'proprietaire' and actif and annule_le is null and id <> p_sauf
$$;

-- Ajoute à la ferme un compte EXISTANT (la personne a créé son compte dans l'application)
create or replace function public.rpc_ajouter_membre(p_operation_id uuid, p_ferme_id uuid, p_email text, p_role text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_user uuid; v_meta jsonb; v_email text := lower(btrim(p_email)); v_m public.membres_ferme%rowtype;
        v_pers uuid;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, array['proprietaire','administrateur']);
  if p_role is null or p_role not in ('proprietaire','administrateur','responsable_elevage','animalier','agent_sante',
                                      'comptable','consultation') then
    perform lepus.erreur('ROLE_INVALIDE', 'rôle inconnu');
  end if;
  if p_role = 'proprietaire' and not lepus.a_role(p_ferme_id, array['proprietaire']) then
    perform lepus.erreur('ACCES_REFUSE', 'seul un propriétaire peut nommer un autre propriétaire');
  end if;

  select id, raw_user_meta_data into v_user, v_meta from auth.users where lower(email) = v_email;
  if v_user is null then
    perform lepus.erreur('COMPTE_INEXISTANT',
      'aucun compte avec cet e-mail : la personne doit d''abord créer son compte dans l''application (« Créer un compte »)');
  end if;
  insert into public.profils (id, nom, prenom, email)
  values (v_user, coalesce(nullif(v_meta ->> 'nom', ''), 'À compléter'), coalesce(nullif(v_meta ->> 'prenom', ''), 'À compléter'),
          v_email)
  on conflict (id) do nothing;

  select * into v_m from public.membres_ferme where ferme_id = p_ferme_id and profil_id = v_user for update;
  if v_m.id is not null and v_m.actif and v_m.annule_le is null then
    perform lepus.erreur('DEJA_MEMBRE', 'ce compte fait déjà partie de la ferme (changez son rôle si besoin)');
  end if;
  if v_m.id is null then
    insert into public.membres_ferme (ferme_id, profil_id, role) values (p_ferme_id, v_user, p_role) returning * into v_m;
  else
    if v_m.role = 'proprietaire' and not lepus.a_role(p_ferme_id, array['proprietaire']) then
      perform lepus.erreur('ACCES_REFUSE', 'seul un propriétaire peut réactiver un propriétaire');
    end if;
    update public.membres_ferme set role = p_role, actif = true where id = v_m.id;
  end if;

  -- Fiche du personnel au même e-mail : reliée au compte
  update public.personnel set profil_id = v_user
  where ferme_id = p_ferme_id and profil_id is null and lower(email) = v_email and annule_le is null
    and not exists (select 1 from public.personnel x where x.ferme_id = p_ferme_id and x.profil_id = v_user and x.annule_le is null)
  returning id into v_pers;

  return lepus.terminer_operation(p_operation_id, 'rpc_ajouter_membre',
    jsonb_build_object('membre_id', v_m.id, 'profil_id', v_user, 'personnel_relie', v_pers));
end;
$$;

-- Change le rôle ou l'accès d'un compte (désactiver = l'accès est retiré, rien n'est supprimé)
create or replace function public.rpc_modifier_membre(
  p_operation_id uuid, p_ferme_id uuid, p_membre_id uuid, p_role text, p_actif boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_m public.membres_ferme%rowtype; v_proprio boolean;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, array['proprietaire','administrateur']);
  v_proprio := lepus.a_role(p_ferme_id, array['proprietaire']);
  select * into v_m from public.membres_ferme where id = p_membre_id and ferme_id = p_ferme_id and annule_le is null for update;
  if v_m.id is null then perform lepus.erreur('MEMBRE_INTROUVABLE', 'compte introuvable dans cette ferme'); end if;
  if p_role is null or p_role not in ('proprietaire','administrateur','responsable_elevage','animalier','agent_sante',
                                      'comptable','consultation') then
    perform lepus.erreur('ROLE_INVALIDE', 'rôle inconnu');
  end if;
  if (v_m.role = 'proprietaire' or p_role = 'proprietaire') and not v_proprio then
    perform lepus.erreur('ACCES_REFUSE', 'seul un propriétaire peut modifier un propriétaire');
  end if;
  if v_m.role = 'proprietaire' and v_m.actif and (p_role <> 'proprietaire' or not p_actif)
     and lepus.autres_proprietaires(p_ferme_id, v_m.id) = 0 then
    perform lepus.erreur('DERNIER_PROPRIETAIRE', 'la ferme doit garder au moins un propriétaire actif');
  end if;

  update public.membres_ferme set role = p_role, actif = coalesce(p_actif, true) where id = v_m.id;
  return lepus.terminer_operation(p_operation_id, 'rpc_modifier_membre',
    jsonb_build_object('membre_id', v_m.id, 'role', p_role, 'actif', coalesce(p_actif, true)));
end;
$$;

-- ---------------------------------------------------------------------
-- 4. Vues de lecture (RLS des tables sous-jacentes appliquée)
-- ---------------------------------------------------------------------

-- Bulletins avec le nom de l'employé et ce qui reste à payer (propriétaire, comptable)
create view public.v_bulletins with (security_invoker = true) as
select b.ferme_id, b.id as bulletin_id, b.code, b.personnel_id, p.prenom || ' ' || p.nom as personnel_nom,
       b.periode_debut, b.periode_fin, b.salaire_base, b.total_gains, b.total_retenues, b.net_a_payer, b.statut,
       b.valide_le, coalesce(pa.paye, 0) as paye, b.net_a_payer - coalesce(pa.paye, 0) as reste_a_payer
from public.bulletins_paie b
join public.personnel p on p.id = b.personnel_id
left join lateral (select sum(ps.montant) as paye from public.paiements_salaire ps
                   where ps.bulletin_id = b.id and ps.annule_le is null) pa on true
where b.annule_le is null;

-- Avances avec ce qui a déjà été déduit des bulletins (propriétaire, comptable)
create view public.v_avances with (security_invoker = true) as
select a.ferme_id, a.id as avance_id, a.personnel_id, p.prenom || ' ' || p.nom as personnel_nom, a.date_avance,
       a.montant, a.mode_paiement_code, coalesce(d.deduit, 0) as deduit, a.montant - coalesce(d.deduit, 0) as reste,
       a.observations
from public.avances_personnel a
join public.personnel p on p.id = a.personnel_id
left join lateral (select -sum(lp.montant) as deduit from public.lignes_paie lp
                   where lp.avance_id = a.id and lp.annule_le is null) d on true
where a.annule_le is null;

-- Comptes de la ferme (tout membre voit les autres membres)
create view public.v_membres with (security_invoker = true) as
select m.ferme_id, m.id as membre_id, m.profil_id, m.role, m.actif, pr.nom, pr.prenom, pr.email, pr.telephone,
       (select pe.id from public.personnel pe where pe.ferme_id = m.ferme_id and pe.profil_id = m.profil_id
          and pe.annule_le is null limit 1) as personnel_id,
       m.cree_le
from public.membres_ferme m
join public.profils pr on pr.id = m.profil_id
where m.annule_le is null;

revoke all on public.v_bulletins, public.v_avances, public.v_membres from anon;
grant select on public.v_bulletins, public.v_avances, public.v_membres to authenticated;

-- ---------------------------------------------------------------------
-- 5. Droits
-- ---------------------------------------------------------------------
revoke execute on function lepus.autres_proprietaires(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.rpc_enregistrer_personnel(uuid, uuid, jsonb),
                           public.rpc_enregistrer_avance(uuid, uuid, uuid, numeric, text, date, text),
                           public.rpc_ajouter_membre(uuid, uuid, text, text),
                           public.rpc_modifier_membre(uuid, uuid, uuid, text, boolean)
  from public, anon;
grant execute on function public.rpc_enregistrer_personnel(uuid, uuid, jsonb),
                          public.rpc_enregistrer_avance(uuid, uuid, uuid, numeric, text, date, text),
                          public.rpc_ajouter_membre(uuid, uuid, text, text),
                          public.rpc_modifier_membre(uuid, uuid, uuid, text, boolean)
  to authenticated;
