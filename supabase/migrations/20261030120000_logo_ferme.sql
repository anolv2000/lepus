-- =====================================================================
-- LEPUS 2 — Logo de la ferme
--   * fermes.logo_chemin : chemin de l'image dans le stockage « logos »
--     (« <ferme_id>/logo-<horodatage>.png »), public en lecture : le logo
--     s'affiche aussi sur l'écran d'inscription (liste des fermes).
--   * Le propriétaire et l'administrateur le changent ; le créateur d'une
--     ferme encore en attente de validation peut déjà le déposer.
-- =====================================================================

alter table public.fermes add column logo_chemin text
  check (logo_chemin is null or logo_chemin ~ '^[0-9a-f-]{36}/[A-Za-z0-9._-]+$');
comment on column public.fermes.logo_chemin is 'Logo de la ferme dans le stockage « logos » (lecture publique).';

-- Qui peut déposer ou changer le logo d'une ferme
create or replace function lepus.peut_gerer_logo(p_ferme_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select lepus.a_role(p_ferme_id, array['proprietaire', 'administrateur'])
      or exists (select 1 from public.fermes f
                 where f.id = p_ferme_id and f.statut = 'en_attente' and f.cree_par = lepus.utilisateur())
$$;

-- Enregistre (ou retire, p_chemin null) le logo déposé dans le stockage
create or replace function public.rpc_definir_logo_ferme(p_operation_id uuid, p_ferme_id uuid, p_chemin text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  if lepus.utilisateur() is null then perform lepus.erreur('NON_CONNECTE', 'vous devez être connecté'); end if;
  if not lepus.peut_gerer_logo(p_ferme_id) then
    perform lepus.erreur('ACCES_REFUSE', 'seuls le propriétaire et l''administrateur changent le logo');
  end if;
  if p_chemin is not null and split_part(p_chemin, '/', 1) <> p_ferme_id::text then
    perform lepus.erreur('CHEMIN_INVALIDE', 'le logo doit être rangé dans le dossier de la ferme');
  end if;
  update public.fermes set logo_chemin = p_chemin where id = p_ferme_id;
  return lepus.terminer_operation(p_operation_id, 'rpc_definir_logo_ferme',
    jsonb_build_object('ferme_id', p_ferme_id, 'logo', p_chemin));
end;
$$;

-- ---------------------------------------------------------------------
-- Le logo dans les lectures existantes
-- ---------------------------------------------------------------------
drop function public.rpc_fermes_inscription();
create function public.rpc_fermes_inscription()
returns table (id uuid, nom text, localite text, logo text)
language sql
stable
security definer
set search_path = ''
as $$
  select f.id, f.nom, f.localite, f.logo_chemin from public.fermes f
  where f.statut = 'active' and f.actif and f.annule_le is null
  order by lepus.normaliser(f.nom), f.localite
$$;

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
               'organisation_id', f.organisation_id, 'motif_refus', f.motif_refus, 'cree_le', f.cree_le,
               'logo', f.logo_chemin)
             order by lepus.normaliser(f.nom))
      from public.membres_ferme m
      join public.fermes f on f.id = m.ferme_id
      join public.profils p on p.id = m.profil_id
      where m.profil_id = v_user and m.actif and m.annule_le is null and p.actif and f.actif
        and f.annule_le is null), '[]'),
    'demandes', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', d.id, 'ferme_id', d.ferme_id, 'ferme_nom', f.nom, 'ferme_localite', f.localite,
               'role_demande', d.role_demande, 'statut', d.statut, 'motif_refus', d.motif_refus, 'cree_le', d.cree_le,
               'logo', f.logo_chemin)
             order by d.cree_le desc)
      from public.demandes_adhesion d
      join public.fermes f on f.id = d.ferme_id
      where d.profil_id = v_user
        and (d.statut = 'en_attente' or (d.statut = 'refusee' and d.traitee_le > now() - interval '30 days'))), '[]'),
    'admin_lepus', lepus.est_admin_lepus());
end;
$$;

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
             'cages', (select count(*) from public.cages c where c.ferme_id = f.id),
             'logo', f.logo_chemin)
           order by f.cree_le)
    from public.fermes f
    join public.organisations o on o.id = f.organisation_id
    left join public.profils p on p.id = f.cree_par
    where f.statut = 'en_attente'), '[]');
end;
$$;

-- ---------------------------------------------------------------------
-- Stockage « logos » : lecture publique, dépôt réservé (1 Mo, PNG, JPEG ou WebP)
-- ---------------------------------------------------------------------
do $$
begin
  if to_regclass('storage.buckets') is not null then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('logos', 'logos', true, 1048576, array['image/png', 'image/jpeg', 'image/webp'])
    on conflict (id) do nothing;
    execute $p$
      create policy logos_depot on storage.objects for insert to authenticated
      with check (bucket_id = 'logos' and lepus.peut_gerer_logo(((storage.foldername(name))[1])::uuid))$p$;
    execute $p$
      create policy logos_remplacement on storage.objects for update to authenticated
      using (bucket_id = 'logos' and lepus.peut_gerer_logo(((storage.foldername(name))[1])::uuid))
      with check (bucket_id = 'logos' and lepus.peut_gerer_logo(((storage.foldername(name))[1])::uuid))$p$;
    execute $p$
      create policy logos_retrait on storage.objects for delete to authenticated
      using (bucket_id = 'logos' and lepus.peut_gerer_logo(((storage.foldername(name))[1])::uuid))$p$;
  else
    raise notice 'Supabase Storage absent : stockage des logos non créé';
  end if;
end;
$$;

-- ---------------------------------------------------------------------
-- Droits
-- ---------------------------------------------------------------------
revoke execute on function lepus.peut_gerer_logo(uuid) from public, anon;
grant execute on function lepus.peut_gerer_logo(uuid) to authenticated;   -- utilisée par les politiques du stockage
revoke execute on function public.rpc_definir_logo_ferme(uuid, uuid, text), public.rpc_fermes_inscription() from public, anon;
grant execute on function public.rpc_definir_logo_ferme(uuid, uuid, text) to authenticated;
grant execute on function public.rpc_fermes_inscription() to anon, authenticated;
