-- =====================================================================
-- LEPUS 2 — Comptes et fermes : demandes d'adhésion, code de ferme,
-- validation des nouvelles fermes par LEPUS, assistant de démarrage.
--
--   * Une nouvelle ferme reste « en attente » tant qu'un administrateur
--     LEPUS ne l'a pas validée ; une seconde ferme ajoutée par le
--     propriétaire d'une organisation déjà validée est active tout de suite.
--   * Une ferme en attente (ou refusée) n'ouvre aucun droit : role_dans()
--     ne compte que les fermes actives, donc toute la RLS en tient compte.
--   * Le personnel choisit sa ferme dans la liste, saisit le code de la
--     ferme (6 caractères, donné par le propriétaire) et le rôle souhaité :
--     une demande est créée ; le propriétaire ou l'administrateur l'accepte
--     (en corrigeant le rôle si besoin) ou la refuse.
--   * La liste des fermes (nom, localité) et la vérification du code sont
--     les deux seules fonctions ouvertes au rôle anon (écran d'inscription).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Fermes : statut, code d'adhésion, création et validation
-- ---------------------------------------------------------------------
alter table public.fermes
  add column statut text not null default 'active' check (statut in ('en_attente', 'active', 'refusee')),
  add column code_adhesion text,
  add column validee_le timestamptz,
  add column validee_par uuid references public.profils(id),
  add column motif_refus text;
create unique index fermes_code_adhesion_uk on public.fermes (code_adhesion) where code_adhesion is not null;
comment on column public.fermes.statut is 'en_attente : créée, pas encore validée par LEPUS (aucun accès) ; refusee : refusée par LEPUS.';
comment on column public.fermes.code_adhesion is 'Code à 6 caractères que le propriétaire donne à son personnel pour demander à rejoindre la ferme.';

-- Code lisible : sans 0/O, 1/I/L ; tiré d'octets aléatoires (gen_random_uuid)
create or replace function lepus.nouveau_code_ferme()
returns text
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  v_octets bytea; v_code text;
begin
  loop
    v_octets := uuid_send(gen_random_uuid());
    v_code := '';
    for i in 0..5 loop
      v_code := v_code || substr(v_alphabet, 1 + get_byte(v_octets, i) % length(v_alphabet), 1);
    end loop;
    exit when not exists (select 1 from public.fermes where code_adhesion = v_code);
  end loop;
  return v_code;
end;
$$;

-- Saisie tolérante : minuscules, espaces et tirets ignorés
create or replace function lepus.code_normalise(p_code text)
returns text
language sql
immutable
set search_path = ''
as $$ select nullif(upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g')), '') $$;

create or replace function lepus.tg_fermes_code()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.code_adhesion is null then new.code_adhesion := lepus.nouveau_code_ferme(); end if;
  return new;
end;
$$;
create trigger tg_fermes_code before insert on public.fermes
  for each row execute function lepus.tg_fermes_code();

update public.fermes set code_adhesion = lepus.nouveau_code_ferme() where code_adhesion is null;
alter table public.fermes alter column code_adhesion set not null;

-- Statut, code et validation ne se changent que par les fonctions ci-dessous
revoke update on public.fermes from authenticated;
grant update (nom, localite, fuseau_horaire) on public.fermes to authenticated;

-- ---------------------------------------------------------------------
-- 2. Administrateurs LEPUS (valident les nouvelles fermes)
--    Ajout manuel, depuis l'éditeur SQL de Supabase :
--      insert into public.administrateurs_lepus (profil_id)
--      select id from public.profils where lower(email) = lower('<votre e-mail>');
-- ---------------------------------------------------------------------
create table public.administrateurs_lepus (
  profil_id uuid primary key references public.profils(id),
  ajoute_le timestamptz not null default now()
);
alter table public.administrateurs_lepus enable row level security;
revoke all on public.administrateurs_lepus from anon, authenticated;

create or replace function lepus.est_admin_lepus()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.administrateurs_lepus a
                 join public.profils p on p.id = a.profil_id
                 where a.profil_id = lepus.utilisateur() and p.actif)
$$;

-- ---------------------------------------------------------------------
-- 3. Appartenance : seules les fermes actives donnent des droits
-- ---------------------------------------------------------------------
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
  join public.fermes f on f.id = m.ferme_id
  where m.ferme_id = p_ferme_id
    and m.profil_id = lepus.utilisateur()
    and m.actif and p.actif
    and m.annule_le is null
    and f.statut = 'active'
  limit 1
$$;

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
    and f.statut = 'active'
$$;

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
      and f.statut = 'active'
      and m.role = any (p_roles)
  )
$$;

-- ---------------------------------------------------------------------
-- 4. Demandes d'adhésion
-- ---------------------------------------------------------------------
create table public.demandes_adhesion (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  profil_id uuid not null references public.profils(id),
  role_demande text not null check (role_demande in ('responsable_elevage', 'animalier', 'agent_sante',
                                                     'comptable', 'consultation')),
  message text check (length(message) <= 500),
  statut text not null default 'en_attente' check (statut in ('en_attente', 'acceptee', 'refusee', 'annulee')),
  cree_le timestamptz not null default now(),
  traitee_le timestamptz,
  traitee_par uuid references public.profils(id),
  role_attribue text,
  motif_refus text,
  check ((statut = 'en_attente') = (traitee_le is null))
);
create unique index demandes_adhesion_en_attente_uk on public.demandes_adhesion (ferme_id, profil_id)
  where statut = 'en_attente';
create index demandes_adhesion_ferme_idx on public.demandes_adhesion (ferme_id, statut);
alter table public.demandes_adhesion enable row level security;
create policy demandes_lecture on public.demandes_adhesion for select to authenticated
  using (profil_id = lepus.utilisateur() or lepus.a_role(ferme_id, array['proprietaire', 'administrateur']));
revoke all on public.demandes_adhesion from anon, authenticated;
grant select on public.demandes_adhesion to authenticated;

-- Catégorie de notification « comptes » (demandes, validation des fermes)
alter table public.notifications drop constraint notifications_categorie_check;
alter table public.notifications add constraint notifications_categorie_check
  check (categorie in ('taches_du_jour', 'alertes_critiques', 'sante', 'comptes'));

-- Message direct à des comptes précis (sans passer par les préférences de la ferme)
create or replace function lepus.notifier_comptes(p_ferme_id uuid, p_profils uuid[], p_titre text, p_corps text,
                                                  p_donnees jsonb, p_cle text)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.notifications (ferme_id, profil_id, categorie, titre, corps, donnees, cle_unicite)
  select p_ferme_id, u, 'comptes', p_titre, p_corps, coalesce(p_donnees, '{}'), p_cle || ':' || u
  from unnest(p_profils) u
  where u is not null
  on conflict (cle_unicite) do nothing
$$;

-- Profil du compte (créé à partir de ce qui a été saisi à l'inscription)
create or replace function lepus.assurer_profil(p_user uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.profils (id, nom, prenom, telephone, email)
  select u.id,
         coalesce(nullif(btrim(u.raw_user_meta_data ->> 'nom'), ''), 'À compléter'),
         coalesce(nullif(btrim(u.raw_user_meta_data ->> 'prenom'), ''), 'À compléter'),
         nullif(btrim(u.raw_user_meta_data ->> 'telephone'), ''),
         lower(u.email)
  from auth.users u where u.id = p_user
  on conflict (id) do nothing
$$;

-- Crée (ou met à jour) la demande d'un compte ; contrôle la ferme, le code et le rôle
create or replace function lepus.creer_demande(p_user uuid, p_ferme_id uuid, p_code text, p_role text, p_message text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare v_ferme public.fermes%rowtype; v_id uuid; v_nom text;
begin
  if p_user is null then perform lepus.erreur('NON_CONNECTE', 'vous devez être connecté'); end if;
  select * into v_ferme from public.fermes where id = p_ferme_id;
  if v_ferme.id is null or v_ferme.statut <> 'active' or not v_ferme.actif then
    perform lepus.erreur('FERME_INCONNUE', 'cette ferme n''accepte pas de demande');
  end if;
  if lepus.code_normalise(p_code) is distinct from v_ferme.code_adhesion then
    perform lepus.erreur('CODE_INCORRECT', 'code de la ferme incorrect : demandez-le au propriétaire');
  end if;
  if p_role is null or p_role not in ('responsable_elevage', 'animalier', 'agent_sante', 'comptable', 'consultation') then
    perform lepus.erreur('ROLE_INVALIDE', 'rôle non proposé à l''inscription');
  end if;
  perform lepus.assurer_profil(p_user);
  if exists (select 1 from public.membres_ferme where ferme_id = p_ferme_id and profil_id = p_user
             and actif and annule_le is null) then
    perform lepus.erreur('DEJA_MEMBRE', 'vous faites déjà partie de cette ferme');
  end if;

  update public.demandes_adhesion set role_demande = p_role, message = nullif(btrim(p_message), '')
  where ferme_id = p_ferme_id and profil_id = p_user and statut = 'en_attente'
  returning id into v_id;
  if v_id is null then
    insert into public.demandes_adhesion (ferme_id, profil_id, role_demande, message)
    values (p_ferme_id, p_user, p_role, nullif(btrim(p_message), ''))
    returning id into v_id;

    select btrim(prenom || ' ' || nom) into v_nom from public.profils where id = p_user;
    perform lepus.notifier_comptes(p_ferme_id,
      array(select profil_id from public.membres_ferme
            where ferme_id = p_ferme_id and actif and annule_le is null and role in ('proprietaire', 'administrateur')),
      'Nouvelle demande — ' || v_ferme.nom,
      v_nom || ' souhaite rejoindre la ferme comme ' || p_role || '.',
      jsonb_build_object('type', 'demande_adhesion', 'demande_id', v_id, 'ferme_id', p_ferme_id),
      'demande:' || v_id);
  end if;
  return v_id;
end;
$$;

-- Inscription : la demande saisie dans « Créer un compte » est créée avec le compte.
-- Les métadonnées portent {"adhesion": {"ferme_id", "code", "role", "message"}} ;
-- une erreur ici ne doit jamais empêcher la création du compte (le code a été
-- vérifié juste avant par l'application ; sinon la personne refera sa demande).
create or replace function lepus.tg_auth_users_adhesion()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare a jsonb := new.raw_user_meta_data -> 'adhesion';
begin
  if a is null or jsonb_typeof(a) <> 'object' then return null; end if;
  begin
    perform lepus.creer_demande(new.id, (a ->> 'ferme_id')::uuid, a ->> 'code', a ->> 'role', a ->> 'message');
  exception when others then
    raise warning 'demande d''adhésion non créée pour % : %', new.id, sqlerrm;
  end;
  return null;
end;
$$;
create trigger tg_auth_users_adhesion after insert on auth.users
  for each row execute function lepus.tg_auth_users_adhesion();

-- ---------------------------------------------------------------------
-- 5. Fonctions de l'écran d'inscription (ouvertes au rôle anon)
-- ---------------------------------------------------------------------
create or replace function public.rpc_fermes_inscription()
returns table (id uuid, nom text, localite text)
language sql
stable
security definer
set search_path = ''
as $$
  select f.id, f.nom, f.localite from public.fermes f
  where f.statut = 'active' and f.actif and f.annule_le is null
  order by lepus.normaliser(f.nom), f.localite
$$;

create or replace function public.rpc_verifier_code_ferme(p_ferme_id uuid, p_code text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  -- Ralentit les essais au hasard (le code n'est qu'un premier filtre : la demande reste à valider)
  perform pg_sleep(0.3);
  return exists (select 1 from public.fermes
                 where id = p_ferme_id and statut = 'active' and actif and code_adhesion = lepus.code_normalise(p_code));
end;
$$;

-- ---------------------------------------------------------------------
-- 6. Fonctions du compte connecté
-- ---------------------------------------------------------------------

-- Mes fermes (toutes, avec leur statut), mes demandes récentes, et si je suis administrateur LEPUS
create or replace function public.rpc_mes_fermes()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare v_user uuid := lepus.utilisateur();
begin
  if v_user is null then perform lepus.erreur('NON_CONNECTE', 'vous devez être connecté'); end if;
  return jsonb_build_object(
    'fermes', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', f.id, 'nom', f.nom, 'localite', f.localite, 'role', m.role, 'statut', f.statut,
               'organisation_id', f.organisation_id, 'motif_refus', f.motif_refus, 'cree_le', f.cree_le)
             order by lepus.normaliser(f.nom))
      from public.membres_ferme m
      join public.fermes f on f.id = m.ferme_id
      join public.profils p on p.id = m.profil_id
      where m.profil_id = v_user and m.actif and m.annule_le is null and p.actif and f.actif
        and f.annule_le is null), '[]'),
    'demandes', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', d.id, 'ferme_id', d.ferme_id, 'ferme_nom', f.nom, 'ferme_localite', f.localite,
               'role_demande', d.role_demande, 'statut', d.statut, 'motif_refus', d.motif_refus, 'cree_le', d.cree_le)
             order by d.cree_le desc)
      from public.demandes_adhesion d
      join public.fermes f on f.id = d.ferme_id
      where d.profil_id = v_user
        and (d.statut = 'en_attente' or (d.statut = 'refusee' and d.traitee_le > now() - interval '30 days'))), '[]'),
    'admin_lepus', lepus.est_admin_lepus());
end;
$$;

-- Demander à rejoindre une ferme depuis un compte existant
create or replace function public.rpc_demander_adhesion(p_operation_id uuid, p_ferme_id uuid, p_code text, p_role text,
                                                        p_message text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_id uuid;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  v_id := lepus.creer_demande(lepus.utilisateur(), p_ferme_id, p_code, p_role, p_message);
  return lepus.terminer_operation(p_operation_id, 'rpc_demander_adhesion', jsonb_build_object('demande_id', v_id));
end;
$$;

create or replace function public.rpc_annuler_demande(p_operation_id uuid, p_demande_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  update public.demandes_adhesion set statut = 'annulee', traitee_le = now(), traitee_par = lepus.utilisateur()
  where id = p_demande_id and profil_id = lepus.utilisateur() and statut = 'en_attente';
  if not found then perform lepus.erreur('DEMANDE_INTROUVABLE', 'aucune demande en attente à annuler'); end if;
  return lepus.terminer_operation(p_operation_id, 'rpc_annuler_demande', jsonb_build_object('demande_id', p_demande_id));
end;
$$;

-- ---------------------------------------------------------------------
-- 7. Propriétaire et administrateur : demandes et code de la ferme
-- ---------------------------------------------------------------------
create or replace function public.rpc_demandes_adhesion(p_ferme_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform lepus.exiger_role(p_ferme_id, array['proprietaire', 'administrateur']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', d.id, 'profil_id', d.profil_id, 'nom', p.nom, 'prenom', p.prenom, 'email', p.email,
             'telephone', p.telephone, 'role_demande', d.role_demande, 'message', d.message, 'cree_le', d.cree_le,
             'email_confirme', u.email_confirmed_at is not null)
           order by d.cree_le)
    from public.demandes_adhesion d
    join public.profils p on p.id = d.profil_id
    left join auth.users u on u.id = d.profil_id
    where d.ferme_id = p_ferme_id and d.statut = 'en_attente'), '[]');
end;
$$;

-- Accepter (le rôle peut être corrigé) ou refuser une demande
create or replace function public.rpc_traiter_demande(p_operation_id uuid, p_ferme_id uuid, p_demande_id uuid,
                                                      p_accepter boolean, p_role text default null,
                                                      p_motif text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_d public.demandes_adhesion%rowtype; v_role text; v_email text; v_ajout jsonb; v_ferme text;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, array['proprietaire', 'administrateur']);
  select * into v_d from public.demandes_adhesion where id = p_demande_id and ferme_id = p_ferme_id for update;
  if v_d.id is null or v_d.statut <> 'en_attente' then
    perform lepus.erreur('DEMANDE_INTROUVABLE', 'cette demande n''est plus en attente');
  end if;
  select nom into v_ferme from public.fermes where id = p_ferme_id;

  if coalesce(p_accepter, false) then
    v_role := coalesce(p_role, v_d.role_demande);
    select email into v_email from public.profils where id = v_d.profil_id;
    -- Mêmes contrôles et même rattachement à la fiche du personnel que l'ajout par e-mail
    v_ajout := public.rpc_ajouter_membre(gen_random_uuid(), p_ferme_id, v_email, v_role);
    update public.demandes_adhesion
    set statut = 'acceptee', traitee_le = now(), traitee_par = lepus.utilisateur(), role_attribue = v_role
    where id = v_d.id;
    perform lepus.notifier_comptes(p_ferme_id, array[v_d.profil_id], 'Demande acceptée — ' || v_ferme,
      'Vous pouvez maintenant ouvrir la ferme dans LEPUS.', jsonb_build_object('type', 'demande_acceptee', 'ferme_id', p_ferme_id),
      'demande_traitee:' || v_d.id);
  else
    update public.demandes_adhesion
    set statut = 'refusee', traitee_le = now(), traitee_par = lepus.utilisateur(), motif_refus = nullif(btrim(p_motif), '')
    where id = v_d.id;
    perform lepus.notifier_comptes(p_ferme_id, array[v_d.profil_id], 'Demande refusée — ' || v_ferme,
      coalesce(nullif(btrim(p_motif), ''), 'Le responsable de la ferme a refusé votre demande.'),
      jsonb_build_object('type', 'demande_refusee', 'ferme_id', p_ferme_id), 'demande_traitee:' || v_d.id);
  end if;

  return lepus.terminer_operation(p_operation_id, 'rpc_traiter_demande',
    jsonb_build_object('demande_id', v_d.id, 'acceptee', coalesce(p_accepter, false), 'role', v_role,
                       'membre_id', v_ajout ->> 'membre_id'));
end;
$$;

create or replace function public.rpc_code_ferme(p_ferme_id uuid)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform lepus.exiger_role(p_ferme_id, array['proprietaire', 'administrateur']);
  return (select code_adhesion from public.fermes where id = p_ferme_id);
end;
$$;

create or replace function public.rpc_nouveau_code_ferme(p_operation_id uuid, p_ferme_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_code text;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, array['proprietaire', 'administrateur']);
  v_code := lepus.nouveau_code_ferme();
  update public.fermes set code_adhesion = v_code where id = p_ferme_id;
  return lepus.terminer_operation(p_operation_id, 'rpc_nouveau_code_ferme', jsonb_build_object('code', v_code));
end;
$$;

-- ---------------------------------------------------------------------
-- 8. Création d'une ferme (avec assistant de démarrage)
--    p_demarrage : {"batiments": [{"nom", "type", "cages": n, "prefixe", "usage", "capacite"}],
--                   "couleurs":  [{"nom", "couleur_affichage", "race_id"}]}
-- ---------------------------------------------------------------------
drop function public.rpc_creer_ferme(uuid, text, text, text, text, text, text, uuid);

create function public.rpc_creer_ferme(
  p_operation_id uuid, p_nom_ferme text, p_localite text default null,
  p_nom text default null, p_prenom text default null, p_telephone text default null,
  p_nom_organisation text default null, p_organisation_id uuid default null,
  p_demarrage jsonb default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_user uuid := lepus.utilisateur(); v_org uuid := p_organisation_id; v_ferme uuid;
  v_statut text; v_b jsonb; v_c jsonb; v_bat uuid; v_n int; v_prefixe text; v_code text;
  v_admins uuid[];
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  if v_user is null then perform lepus.erreur('NON_CONNECTE', 'vous devez être connecté'); end if;
  if nullif(btrim(p_nom_ferme), '') is null then perform lepus.erreur('NOM_REQUIS', 'le nom de la ferme est obligatoire'); end if;

  perform lepus.assurer_profil(v_user);
  update public.profils set nom = coalesce(nullif(btrim(p_nom), ''), nom),
                            prenom = coalesce(nullif(btrim(p_prenom), ''), prenom),
                            telephone = coalesce(nullif(btrim(p_telephone), ''), telephone)
  where id = v_user and (nom = 'À compléter' or prenom = 'À compléter' or telephone is null);

  if v_org is null then
    if (select count(*) from public.fermes where cree_par = v_user and statut = 'en_attente') >= 2 then
      perform lepus.erreur('TROP_DE_DEMANDES', 'vous avez déjà des fermes en attente de validation par LEPUS');
    end if;
    insert into public.organisations (nom) values (coalesce(nullif(btrim(p_nom_organisation), ''), btrim(p_nom_ferme)))
    returning id into v_org;
    v_statut := case when lepus.est_admin_lepus() then 'active' else 'en_attente' end;
  elsif lepus.a_role_organisation(v_org, array['proprietaire']) then
    v_statut := 'active';   -- organisation déjà validée : la nouvelle ferme est ouverte tout de suite
  else
    perform lepus.erreur('ACCES_REFUSE', 'seul un propriétaire peut ajouter une ferme à cette organisation');
  end if;

  if exists (select 1 from public.fermes where organisation_id = v_org and lepus.normaliser(nom) = lepus.normaliser(p_nom_ferme)) then
    perform lepus.erreur('NOM_DEJA_PRIS', 'une ferme porte déjà ce nom dans votre organisation');
  end if;

  insert into public.fermes (organisation_id, nom, localite, statut, cree_par, validee_le, validee_par)
  values (v_org, btrim(p_nom_ferme), nullif(btrim(p_localite), ''), v_statut, v_user,
          case when v_statut = 'active' then now() end, case when v_statut = 'active' then v_user end)
  returning id into v_ferme;
  insert into public.membres_ferme (ferme_id, profil_id, role) values (v_ferme, v_user, 'proprietaire');

  -- Assistant de démarrage : bâtiments, cages numérotées, couleurs de boucle
  for v_b in select * from jsonb_array_elements(coalesce(p_demarrage -> 'batiments', '[]')) loop
    if nullif(btrim(v_b ->> 'nom'), '') is null then continue; end if;
    insert into public.batiments (ferme_id, nom, type)
    values (v_ferme, btrim(v_b ->> 'nom'), nullif(v_b ->> 'type', ''))
    returning id into v_bat;
    v_n := least(greatest(coalesce((v_b ->> 'cages')::int, 0), 0), 200);
    v_prefixe := coalesce(nullif(upper(btrim(v_b ->> 'prefixe')), ''), upper(left(lepus.normaliser(v_b ->> 'nom'), 1)));
    for i in 1..v_n loop
      v_code := v_prefixe || lpad(i::text, 2, '0');
      insert into public.cages (ferme_id, batiment_id, code, usage, capacite)
      values (v_ferme, v_bat, v_code, nullif(v_b ->> 'usage', ''), greatest(coalesce((v_b ->> 'capacite')::int, 1), 1));
    end loop;
  end loop;
  for v_c in select * from jsonb_array_elements(coalesce(p_demarrage -> 'couleurs', '[]')) loop
    if nullif(btrim(v_c ->> 'nom'), '') is null then continue; end if;
    if not exists (select 1 from public.races r where r.id = (v_c ->> 'race_id')::uuid
                   and (r.organisation_id is null or r.organisation_id = v_org)) then
      perform lepus.erreur('RACE_INCONNUE', 'race inconnue pour la couleur « ' || (v_c ->> 'nom') || ' »');
    end if;
    insert into public.couleurs_boucle (ferme_id, nom, couleur_affichage, race_id)
    values (v_ferme, btrim(v_c ->> 'nom'), nullif(v_c ->> 'couleur_affichage', ''), (v_c ->> 'race_id')::uuid);
  end loop;

  if v_statut = 'en_attente' then
    select array_agg(profil_id) into v_admins from public.administrateurs_lepus;
    perform lepus.notifier_comptes(v_ferme, v_admins, 'Ferme à valider',
      btrim(p_nom_ferme) || coalesce(' (' || nullif(btrim(p_localite), '') || ')', '') || ' attend votre validation.',
      jsonb_build_object('type', 'ferme_a_valider', 'ferme_id', v_ferme), 'ferme_a_valider:' || v_ferme);
  end if;

  return lepus.terminer_operation(p_operation_id, 'rpc_creer_ferme',
    jsonb_build_object('organisation_id', v_org, 'ferme_id', v_ferme, 'statut', v_statut,
                       'code', (select code_adhesion from public.fermes where id = v_ferme)));
end;
$$;

-- ---------------------------------------------------------------------
-- 9. Administrateurs LEPUS : fermes à valider
-- ---------------------------------------------------------------------
create or replace function public.rpc_fermes_a_valider()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not lepus.est_admin_lepus() then perform lepus.erreur('ACCES_REFUSE', 'réservé aux administrateurs LEPUS'); end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', f.id, 'nom', f.nom, 'localite', f.localite, 'organisation', o.nom, 'cree_le', f.cree_le,
             'createur', btrim(p.prenom || ' ' || p.nom), 'email', p.email, 'telephone', p.telephone,
             'batiments', (select count(*) from public.batiments b where b.ferme_id = f.id),
             'cages', (select count(*) from public.cages c where c.ferme_id = f.id))
           order by f.cree_le)
    from public.fermes f
    join public.organisations o on o.id = f.organisation_id
    left join public.profils p on p.id = f.cree_par
    where f.statut = 'en_attente'), '[]');
end;
$$;

create or replace function public.rpc_valider_ferme(p_operation_id uuid, p_ferme_id uuid, p_accepter boolean,
                                                    p_motif text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_f public.fermes%rowtype;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  if not lepus.est_admin_lepus() then perform lepus.erreur('ACCES_REFUSE', 'réservé aux administrateurs LEPUS'); end if;
  select * into v_f from public.fermes where id = p_ferme_id for update;
  if v_f.id is null or v_f.statut <> 'en_attente' then
    perform lepus.erreur('FERME_INTROUVABLE', 'cette ferme n''est plus en attente');
  end if;
  if not coalesce(p_accepter, false) and nullif(btrim(p_motif), '') is null then
    perform lepus.erreur('MOTIF_REQUIS', 'indiquez le motif du refus');
  end if;
  update public.fermes
  set statut = case when p_accepter then 'active' else 'refusee' end,
      validee_le = now(), validee_par = lepus.utilisateur(),
      motif_refus = case when p_accepter then null else btrim(p_motif) end
  where id = p_ferme_id;
  perform lepus.notifier_comptes(p_ferme_id, array[v_f.cree_par],
    case when p_accepter then 'Ferme validée — ' else 'Ferme refusée — ' end || v_f.nom,
    case when p_accepter then 'Votre ferme est ouverte : vous pouvez commencer à l''utiliser.' else btrim(p_motif) end,
    jsonb_build_object('type', 'ferme_validee', 'ferme_id', p_ferme_id, 'acceptee', p_accepter),
    'ferme_validee:' || p_ferme_id);
  return lepus.terminer_operation(p_operation_id, 'rpc_valider_ferme',
    jsonb_build_object('ferme_id', p_ferme_id, 'statut', case when p_accepter then 'active' else 'refusee' end));
end;
$$;

-- ---------------------------------------------------------------------
-- 10. Droits
-- ---------------------------------------------------------------------
revoke execute on function lepus.nouveau_code_ferme(), lepus.tg_fermes_code(), lepus.est_admin_lepus(),
                           lepus.notifier_comptes(uuid, uuid[], text, text, jsonb, text), lepus.assurer_profil(uuid),
                           lepus.creer_demande(uuid, uuid, text, text, text), lepus.tg_auth_users_adhesion()
  from public, anon, authenticated;
grant execute on function lepus.code_normalise(text) to authenticated;

revoke execute on function public.rpc_fermes_inscription(), public.rpc_verifier_code_ferme(uuid, text),
                           public.rpc_mes_fermes(), public.rpc_demander_adhesion(uuid, uuid, text, text, text),
                           public.rpc_annuler_demande(uuid, uuid), public.rpc_demandes_adhesion(uuid),
                           public.rpc_traiter_demande(uuid, uuid, uuid, boolean, text, text),
                           public.rpc_code_ferme(uuid), public.rpc_nouveau_code_ferme(uuid, uuid),
                           public.rpc_creer_ferme(uuid, text, text, text, text, text, text, uuid, jsonb),
                           public.rpc_fermes_a_valider(), public.rpc_valider_ferme(uuid, uuid, boolean, text)
  from public, anon;
-- Écran d'inscription : seules exceptions au principe « aucun accès anonyme »
grant execute on function public.rpc_fermes_inscription(), public.rpc_verifier_code_ferme(uuid, text) to anon, authenticated;
grant execute on function public.rpc_mes_fermes(), public.rpc_demander_adhesion(uuid, uuid, text, text, text),
                          public.rpc_annuler_demande(uuid, uuid), public.rpc_demandes_adhesion(uuid),
                          public.rpc_traiter_demande(uuid, uuid, uuid, boolean, text, text),
                          public.rpc_code_ferme(uuid), public.rpc_nouveau_code_ferme(uuid, uuid),
                          public.rpc_creer_ferme(uuid, text, text, text, text, text, text, uuid, jsonb),
                          public.rpc_fermes_a_valider(), public.rpc_valider_ferme(uuid, uuid, boolean, text)
  to authenticated;
