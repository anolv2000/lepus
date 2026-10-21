-- =====================================================================
-- LEPUS 2 — Migration 6 : notifications, bulletins PDF, export
-- Phase 2, étape 6 (partie base de données).
--
-- Notifications : la base PRÉPARE les messages dans une file d'envoi
-- (table notifications) ; la fonction serveur « envoyer-notifications »
-- les envoie par Firebase Cloud Messaging (FCM) et note le résultat.
--   * L'animalier : résumé de ses tâches chaque matin (06:15 au Bénin).
--   * Propriétaire et responsable d'élevage : alertes critiques, tout de suite.
--   * Agent de santé : rappels de soin et péremptions.
--   Chacun peut désactiver une catégorie (table preferences_notifications).
-- Bulletins : stockage privé « bulletins » (PDF générés par « bulletin-pdf »).
-- Export : rpc_export_csv renvoie un fichier CSV lisible par Excel.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Appareils : désactivation (jeton refusé par FCM) sans suppression
-- ---------------------------------------------------------------------
alter table public.appareils
  add column actif boolean not null default true,
  add column desactive_le timestamptz,
  add column motif_desactivation text;

-- Enregistrement du jeton du téléphone à chaque ouverture de l'application.
-- Un jeton déjà connu (téléphone passé à un autre utilisateur) change de propriétaire.
create or replace function public.rpc_enregistrer_appareil(p_jeton text, p_plateforme text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare v_id uuid; v_user uuid := lepus.utilisateur();
begin
  if v_user is null then perform lepus.erreur('NON_CONNECTE', 'vous devez être connecté'); end if;
  if nullif(btrim(p_jeton), '') is null then perform lepus.erreur('JETON_REQUIS', 'jeton de notification manquant'); end if;
  if p_plateforme not in ('android', 'ios', 'web') then
    perform lepus.erreur('PLATEFORME_INVALIDE', 'plateforme attendue : android, ios ou web');
  end if;
  insert into public.appareils (profil_id, jeton_push, plateforme, vu_le, actif)
  values (v_user, p_jeton, p_plateforme, now(), true)
  on conflict (jeton_push) do update
    set profil_id = excluded.profil_id, plateforme = excluded.plateforme, vu_le = now(),
        actif = true, desactive_le = null, motif_desactivation = null
  returning id into v_id;
  return v_id;
end;
$$;

-- ---------------------------------------------------------------------
-- 2. Préférences de notification (absence de ligne = choix par défaut du rôle)
-- ---------------------------------------------------------------------
create table public.preferences_notifications (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  profil_id uuid not null references public.profils(id),
  categorie text not null check (categorie in ('taches_du_jour', 'alertes_critiques', 'sante')),
  actif boolean not null,
  unique (ferme_id, profil_id, categorie)
);
call lepus.ajouter_colonnes_communes('preferences_notifications');
alter table public.preferences_notifications enable row level security;

create policy preferences_soi on public.preferences_notifications for all to authenticated
  using (profil_id = lepus.utilisateur() and lepus.est_membre(ferme_id))
  with check (profil_id = lepus.utilisateur() and lepus.est_membre(ferme_id));
revoke all on public.preferences_notifications from anon, authenticated;
grant select, insert, update (actif) on public.preferences_notifications to authenticated;

-- Le profil reçoit-il cette catégorie dans cette ferme ?
create or replace function lepus.recoit(p_ferme_id uuid, p_profil_id uuid, p_categorie text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select pn.actif from public.preferences_notifications pn
     where pn.ferme_id = p_ferme_id and pn.profil_id = p_profil_id and pn.categorie = p_categorie
       and pn.annule_le is null),
    exists (select 1 from public.membres_ferme m
            where m.ferme_id = p_ferme_id and m.profil_id = p_profil_id and m.actif and m.annule_le is null
              and m.role = any (case p_categorie
                                  when 'taches_du_jour'    then array['animalier']
                                  when 'alertes_critiques' then array['proprietaire', 'responsable_elevage']
                                  when 'sante'             then array['agent_sante']
                                end)))
  and exists (select 1 from public.membres_ferme m
              where m.ferme_id = p_ferme_id and m.profil_id = p_profil_id and m.actif and m.annule_le is null)
$$;

-- Préférences effectives de l'utilisateur connecté (écran « Notifications »)
create or replace function public.rpc_mes_notifications(p_ferme_id uuid)
returns table (categorie text, libelle text, actif boolean, par_defaut boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select c.categorie, c.libelle,
         lepus.recoit(p_ferme_id, lepus.utilisateur(), c.categorie),
         not exists (select 1 from public.preferences_notifications pn
                     where pn.ferme_id = p_ferme_id and pn.profil_id = lepus.utilisateur()
                       and pn.categorie = c.categorie and pn.annule_le is null)
  from (values (1, 'taches_du_jour', 'Résumé de mes tâches chaque matin'),
               (2, 'alertes_critiques', 'Alertes critiques (mortalité anormale, rupture, produit périmé)'),
               (3, 'sante', 'Rappels de soin et péremptions')) c(ordre, categorie, libelle)
  where lepus.est_membre(p_ferme_id)
  order by c.ordre
$$;

-- ---------------------------------------------------------------------
-- 3. File d'envoi des notifications (jamais supprimée : historique des envois)
-- ---------------------------------------------------------------------
create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  profil_id uuid not null references public.profils(id),
  categorie text not null check (categorie in ('taches_du_jour', 'alertes_critiques', 'sante')),
  titre text not null,
  corps text not null,
  donnees jsonb not null default '{}',
  cle_unicite text not null unique,
  statut text not null default 'a_envoyer'
    check (statut in ('a_envoyer', 'en_cours', 'envoyee', 'echec', 'sans_appareil')),
  tentatives smallint not null default 0,
  pris_le timestamptz,
  envoyee_le timestamptz,
  erreur text,
  lue_le timestamptz,
  cree_le timestamptz not null default now()
);
create index notifications_a_envoyer_idx on public.notifications (cree_le) where statut in ('a_envoyer', 'en_cours');
create index notifications_profil_idx on public.notifications (profil_id, cree_le desc);
alter table public.notifications enable row level security;
create trigger tg_notifications_sans_suppression before delete on public.notifications
  for each row execute function lepus.tg_interdire_suppression();

-- Boîte de réception dans l'application : chacun lit les siennes et peut les marquer lues
create policy notifications_soi on public.notifications for select to authenticated
  using (profil_id = lepus.utilisateur());
create policy notifications_lecture_soi on public.notifications for update to authenticated
  using (profil_id = lepus.utilisateur()) with check (profil_id = lepus.utilisateur());
revoke all on public.notifications from anon, authenticated;
grant select on public.notifications to authenticated;
grant update (lue_le) on public.notifications to authenticated;

-- Met un message en file pour chaque membre qui reçoit la catégorie
create or replace function lepus.notifier(p_ferme_id uuid, p_categorie text, p_titre text, p_corps text,
                                          p_donnees jsonb, p_cle text, p_profils uuid[] default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare v_n int;
begin
  insert into public.notifications (ferme_id, profil_id, categorie, titre, corps, donnees, cle_unicite)
  select p_ferme_id, m.profil_id, p_categorie, p_titre, p_corps, coalesce(p_donnees, '{}'),
         p_cle || ':' || m.profil_id
  from (select distinct profil_id from public.membres_ferme
        where ferme_id = p_ferme_id and actif and annule_le is null) m
  where lepus.recoit(p_ferme_id, m.profil_id, p_categorie)
    and (p_profils is null or m.profil_id = any (p_profils))
  on conflict (cle_unicite) do nothing;
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

-- ---------------------------------------------------------------------
-- 4. Alertes → notifications immédiates
--    critique → propriétaire et responsable d'élevage ; soins et péremptions → agent de santé.
--    Une personne concernée deux fois ne reçoit qu'un message par alerte et par gravité.
-- ---------------------------------------------------------------------
create or replace function lepus.tg_alertes_notifier()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare v_titre text; v_donnees jsonb;
begin
  if new.statut <> 'active' then return null; end if;
  if tg_op = 'UPDATE' and new.gravite = old.gravite and old.statut = 'active' then return null; end if;
  v_titre := case new.gravite when 'critique' then 'Alerte critique' when 'attention' then 'Attention' else 'Information' end
             || ' — ' || (select nom from public.fermes where id = new.ferme_id);
  v_donnees := jsonb_build_object('type', 'alerte', 'alerte_id', new.id, 'alerte_type', new.type,
                                  'objet_type', new.objet_type, 'objet_id', new.objet_id, 'ferme_id', new.ferme_id);
  if new.gravite = 'critique' then
    perform lepus.notifier(new.ferme_id, 'alertes_critiques', v_titre, new.message, v_donnees,
                           'alerte:' || new.id || ':' || new.gravite);
  end if;
  if new.type in ('rappel_soin', 'peremption') then
    perform lepus.notifier(new.ferme_id, 'sante', v_titre, new.message, v_donnees,
                           'alerte:' || new.id || ':' || new.gravite);
  end if;
  return null;
end;
$$;
create trigger tg_alertes_notifier after insert or update of gravite, statut on public.alertes
  for each row execute function lepus.tg_alertes_notifier();

-- ---------------------------------------------------------------------
-- 5. Résumé quotidien des tâches (une notification par personne et par jour)
--    Tâches assignées à la personne + tâches non assignées.
-- ---------------------------------------------------------------------
create or replace function lepus.preparer_resume_quotidien(p_ferme_id uuid, p_date date default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_date date := coalesce(p_date, (select (now() at time zone fuseau_horaire)::date from public.fermes where id = p_ferme_id));
  r record; v_n int := 0; v_jour int; v_retard int; v_liste text; v_titre text;
begin
  for r in
    select distinct m.profil_id, pe.id as personnel_id
    from public.membres_ferme m
    left join public.personnel pe on pe.ferme_id = m.ferme_id and pe.profil_id = m.profil_id and pe.annule_le is null
    where m.ferme_id = p_ferme_id and m.actif and m.annule_le is null
      and lepus.recoit(p_ferme_id, m.profil_id, 'taches_du_jour')
  loop
    select count(*) filter (where t.echeance = v_date), count(*) filter (where t.echeance < v_date),
           string_agg('• ' || t.titre, E'\n' order by t.echeance, t.titre) filter (where t.rang <= 5)
      into v_jour, v_retard, v_liste
    from (select tt.*, row_number() over (order by tt.echeance, tt.titre) as rang
          from public.taches tt
          where tt.ferme_id = p_ferme_id and tt.statut = 'a_faire' and tt.annule_le is null
            and tt.echeance <= v_date
            and (tt.assigne_a is null or tt.assigne_a = r.personnel_id)) t;
    continue when v_jour + v_retard = 0;
    v_titre := case when v_jour > 0 then v_jour || ' tâche' || case when v_jour > 1 then 's' else '' end || ' aujourd''hui'
                    else 'Aucune tâche prévue aujourd''hui' end
               || case when v_retard > 0 then ', ' || v_retard || ' en retard' else '' end;
    v_n := v_n + lepus.notifier(p_ferme_id, 'taches_du_jour', v_titre,
                                v_liste || case when v_jour + v_retard > 5 then E'\n… et ' || (v_jour + v_retard - 5) || ' autre(s)' else '' end,
                                jsonb_build_object('type', 'taches', 'date', v_date, 'ferme_id', p_ferme_id),
                                'resume:' || v_date, array[r.profil_id]);
  end loop;
  return v_n;
end;
$$;

create or replace function lepus.preparer_resumes_toutes_fermes()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare f record; v_n int := 0;
begin
  for f in select id, nom from public.fermes where actif and annule_le is null loop
    begin
      v_n := v_n + lepus.preparer_resume_quotidien(f.id);
    exception when others then
      raise warning 'Résumé quotidien de « % » en erreur : %', f.nom, sqlerrm;
    end;
  end loop;
  perform lepus.declencher_envoi();
  return v_n;
end;
$$;

-- ---------------------------------------------------------------------
-- 6. Fonctions réservées à la fonction serveur d'envoi (rôle service_role)
-- ---------------------------------------------------------------------
-- Réserve un lot de messages à envoyer (et reprend ceux bloqués depuis 15 min)
create or replace function public.srv_reserver_notifications(p_limite integer default 100)
returns table (id uuid, titre text, corps text, donnees jsonb, jetons text[])
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- Sans appareil actif : rien à envoyer, statut noté (la notification reste lisible dans l'application)
  update public.notifications n set statut = 'sans_appareil', pris_le = now()
  where n.statut = 'a_envoyer'
    and not exists (select 1 from public.appareils a where a.profil_id = n.profil_id and a.actif);

  return query
  with lot as (
    select n.id from public.notifications n
    where n.statut = 'a_envoyer' or (n.statut = 'en_cours' and n.pris_le < now() - interval '15 minutes')
    order by n.cree_le
    limit greatest(coalesce(p_limite, 100), 1)
    for update skip locked
  ), pris as (
    update public.notifications n set statut = 'en_cours', pris_le = now(), tentatives = n.tentatives + 1
    from lot where n.id = lot.id
    returning n.id, n.titre, n.corps, n.donnees, n.profil_id
  )
  select p.id, p.titre, p.corps, p.donnees,
         coalesce((select array_agg(a.jeton_push order by a.vu_le desc) from public.appareils a
                   where a.profil_id = p.profil_id and a.actif), '{}')
  from pris p;
end;
$$;

-- Résultat d'un envoi ; les jetons refusés par FCM sont désactivés (pas supprimés)
create or replace function public.srv_resultat_notification(p_id uuid, p_succes boolean, p_erreur text default null,
                                                            p_jetons_invalides text[] default '{}')
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.appareils
  set actif = false, desactive_le = now(), motif_desactivation = coalesce(p_erreur, 'Jeton refusé par FCM')
  where jeton_push = any (coalesce(p_jetons_invalides, '{}')) and actif;

  update public.notifications
  set statut = case when p_succes then 'envoyee'
                    when tentatives >= 3 then 'echec'
                    else 'a_envoyer' end,
      envoyee_le = case when p_succes then now() end,
      erreur = p_erreur
  where id = p_id and statut = 'en_cours';
end;
$$;

-- ---------------------------------------------------------------------
-- 7. Déclenchement de l'envoi (pg_net → fonction serveur), s'il est configuré.
--    Secrets du coffre (Vault) : lepus_url_projet, lepus_cle_envoi.
--    Sans configuration, les messages attendent simplement dans la file.
-- ---------------------------------------------------------------------
create or replace function lepus.declencher_envoi()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare v_url text; v_cle text;
begin
  if not exists (select 1 from public.notifications where statut in ('a_envoyer', 'en_cours')) then return false; end if;
  if to_regclass('vault.decrypted_secrets') is null
     or not exists (select 1 from pg_extension where extname = 'pg_net') then
    return false;
  end if;
  execute $q$select max(decrypted_secret) filter (where name = 'lepus_url_projet'),
                    max(decrypted_secret) filter (where name = 'lepus_cle_envoi')
             from vault.decrypted_secrets$q$ into v_url, v_cle;
  if v_url is null or v_cle is null then return false; end if;
  execute 'select net.http_post(url := $1, headers := $2, body := $3, timeout_milliseconds := 30000)'
    using rtrim(v_url, '/') || '/functions/v1/envoyer-notifications',
          jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_cle),
          '{}'::jsonb;
  return true;
end;
$$;

-- ---------------------------------------------------------------------
-- 8. Export CSV (séparateur « ; », lisible par Excel en français).
--    Les droits de lecture de l'utilisateur s'appliquent (RLS) : un animalier
--    n'exporte pas les dépenses.
-- ---------------------------------------------------------------------
create view public.v_export_reproducteurs with (security_invoker = true) as
select a.ferme_id, a.code as "Numéro", cb.nom as "Boucle", r.nom as "Race",
       case a.sexe when 'M' then 'Mâle' else 'Femelle' end as "Sexe",
       to_char(a.date_naissance, 'DD/MM/YYYY') as "Naissance",
       case when a.date_naissance_estimee then 'oui' else '' end as "Naissance estimée",
       case a.origine when 'ne_ferme' then 'Né sur la ferme' when 'achete' then 'Acheté' else 'Don' end as "Origine",
       to_char(a.date_entree, 'DD/MM/YYYY') as "Entrée", a.categorie as "Catégorie", a.statut as "Statut",
       sf.statut_reproductif as "Statut reproductif", sf.lapereaux_sous_mere as "Lapereaux sous la mère",
       pere.code as "Père", mere.code as "Mère", a.robe as "Robe", a.observations as "Observations"
from public.animaux a
join public.races r on r.id = a.race_id
left join public.couleurs_boucle cb on cb.id = a.couleur_boucle_id
left join public.animaux pere on pere.id = a.pere_id
left join public.animaux mere on mere.id = a.mere_id
left join public.v_statut_femelle sf on sf.animal_id = a.id
where a.annule_le is null;

create view public.v_export_portees with (security_invoker = true) as
select ep.ferme_id, ep.code as "Portée", m.code as "Mère", to_char(ep.date_naissance, 'DD/MM/YYYY') as "Née le",
       ep.age_jours as "Âge (jours)", ep.nes_vivants as "Nés vivants", ep.nes_morts as "Morts-nés",
       ep.adoptions_recues as "Adoptions reçues", ep.adoptions_cedees as "Adoptions cédées", ep.morts as "Morts",
       ep.sevres as "Sevrés", ep.effectif as "Effectif actuel", ep.statut as "Statut"
from public.v_effectif_portee ep join public.animaux m on m.id = ep.mere_id;

create view public.v_export_lots with (security_invoker = true) as
select el.ferme_id, el.code as "Lot", to_char(el.date_constitution, 'DD/MM/YYYY') as "Constitué le",
       el.objectif as "Objectif", el.entrees as "Entrées", el.morts as "Morts", el.vendus as "Vendus",
       el.selectionnes as "Sélectionnés reproducteurs", el.effectif as "Effectif actuel",
       round(el.taux_mortalite * 100, 1) as "Mortalité (%)", el.statut as "Statut"
from public.v_effectif_lot el;

create view public.v_export_depenses with (security_invoker = true) as
select dl.ferme_id, to_char(d.date_depense, 'DD/MM/YYYY') as "Date", coalesce(lv.libelle, dl.categorie_code) as "Catégorie",
       case dl.nature when 'investissement' then 'Investissement' else 'Charge' end as "Nature",
       dl.description as "Description", dl.quantite as "Quantité", dl.unite as "Unité", dl.montant as "Montant (FCFA)",
       t.nom as "Fournisseur", d.reference_facture as "Facture", coalesce(mp.libelle, d.mode_paiement_code) as "Paiement",
       d.ancien_id as "Ancien n°"
from public.depense_lignes dl
join public.depenses d on d.id = dl.depense_id
left join public.tiers t on t.id = d.fournisseur_id
left join public.listes_valeurs lv on lv.liste = 'categorie_depense' and lv.code = dl.categorie_code and lv.organisation_id is null
left join public.listes_valeurs mp on mp.liste = 'mode_paiement' and mp.code = d.mode_paiement_code and mp.organisation_id is null
where dl.annule_le is null and d.annule_le is null;

create view public.v_export_stock with (security_invoker = true) as
select ms.ferme_id, to_char(ms.date_mouvement, 'DD/MM/YYYY') as "Date", p.nom as "Produit",
       case ms.type when 'entree' then 'Entrée' when 'distribution' then 'Distribution' when 'traitement' then 'Traitement'
                    when 'ajustement_plus' then 'Ajustement +' when 'ajustement_moins' then 'Ajustement −' else 'Perte' end as "Mouvement",
       case when ms.type in ('entree', 'ajustement_plus') then ms.quantite else -ms.quantite end as "Quantité",
       p.unite_stock as "Unité", ms.cible as "Destination", ms.moment as "Moment", ms.valeur as "Valeur (FCFA)",
       ms.motif as "Motif"
from public.mouvements_stock ms join public.produits p on p.id = ms.produit_id
where ms.annule_le is null;

grant select on public.v_export_reproducteurs, public.v_export_portees, public.v_export_lots,
                public.v_export_depenses, public.v_export_stock to authenticated;

-- Une valeur CSV : texte entre guillemets, nombre avec la virgule décimale
create or replace function lepus.csv_champ(p_valeur jsonb)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_valeur is null or jsonb_typeof(p_valeur) = 'null' then ''
    when jsonb_typeof(p_valeur) = 'number' then replace(p_valeur #>> '{}', '.', ',')
    else '"' || replace(regexp_replace(p_valeur #>> '{}', '[\r\n]+', ' ', 'g'), '"', '""') || '"'
  end
$$;

create or replace function public.rpc_export_csv(p_ferme_id uuid, p_jeu text)
returns text
language plpgsql
stable
security invoker
set search_path = ''
as $$
declare
  v_vue text := case p_jeu when 'reproducteurs' then 'v_export_reproducteurs' when 'portees' then 'v_export_portees'
                           when 'lots' then 'v_export_lots' when 'depenses' then 'v_export_depenses'
                           when 'stock' then 'v_export_stock' end;
  v_cols text[]; v_lignes text;
begin
  if v_vue is null then
    raise exception 'JEU_INVALIDE: export attendu : reproducteurs, portees, lots, depenses ou stock' using errcode = 'P0001';
  end if;
  if not lepus.est_membre(p_ferme_id) then
    raise exception 'ACCES_REFUSE: vous n''êtes pas membre de cette ferme' using errcode = 'P0001';
  end if;
  select array_agg(a.attname::text order by a.attnum) into v_cols
  from pg_attribute a
  where a.attrelid = ('public.' || v_vue)::regclass and a.attnum > 0 and not a.attisdropped and a.attname <> 'ferme_id';

  execute format($q$
    select string_agg((select string_agg(lepus.csv_champ(r.j -> c.nom), ';' order by c.ord)
                       from unnest($2::text[]) with ordinality c(nom, ord)), E'\r\n')
    from (select to_jsonb(v) as j from public.%I v where v.ferme_id = $1) r$q$, v_vue)
    using p_ferme_id, v_cols into v_lignes;

  -- Marque UTF-8 (BOM) pour qu'Excel affiche correctement les accents
  return chr(65279)
         || (select string_agg(lepus.csv_champ(to_jsonb(c)), ';' order by o) from unnest(v_cols) with ordinality x(c, o))
         || E'\r\n' || coalesce(v_lignes, '');
end;
$$;

-- ---------------------------------------------------------------------
-- 9. Stockage privé des bulletins de paie (Supabase Storage)
--    Chemin : <ferme_id>/<code du bulletin>.pdf — lecture : propriétaire et comptable.
--    L'écriture se fait uniquement par la fonction serveur « bulletin-pdf ».
-- ---------------------------------------------------------------------
do $$
begin
  if to_regclass('storage.buckets') is not null then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('bulletins', 'bulletins', false, 5242880, array['application/pdf'])
    on conflict (id) do nothing;
    execute $p$
      create policy bulletins_lecture on storage.objects for select to authenticated
      using (bucket_id = 'bulletins'
             and lepus.a_role(((storage.foldername(name))[1])::uuid, array['proprietaire', 'comptable']))$p$;
  else
    raise notice 'Supabase Storage absent : stockage des bulletins non créé';
  end if;
end;
$$;

-- ---------------------------------------------------------------------
-- 10. Droits
-- ---------------------------------------------------------------------
revoke execute on function lepus.recoit(uuid, uuid, text),
                           lepus.notifier(uuid, text, text, text, jsonb, text, uuid[]),
                           lepus.tg_alertes_notifier(),
                           lepus.preparer_resume_quotidien(uuid, date),
                           lepus.preparer_resumes_toutes_fermes(),
                           lepus.declencher_envoi()
  from public, anon, authenticated;
grant execute on function lepus.csv_champ(jsonb) to authenticated;

revoke execute on function public.srv_reserver_notifications(integer),
                           public.srv_resultat_notification(uuid, boolean, text, text[])
  from public, anon, authenticated;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    -- Les fonctions serveur écrivent avec le rôle service_role : les déclencheurs
    -- (horodatage, verrous) appellent des outils du schéma lepus
    grant usage on schema lepus to service_role;
    grant execute on function public.srv_reserver_notifications(integer),
                              public.srv_resultat_notification(uuid, boolean, text, text[]) to service_role;
  end if;
end;
$$;

revoke execute on function public.rpc_enregistrer_appareil(text, text), public.rpc_mes_notifications(uuid),
                           public.rpc_export_csv(uuid, text)
  from public, anon;
grant execute on function public.rpc_enregistrer_appareil(text, text), public.rpc_mes_notifications(uuid),
                          public.rpc_export_csv(uuid, text) to authenticated;

-- ---------------------------------------------------------------------
-- 11. Planification : résumés à 05:15 UTC (06:15 au Bénin), envoi toutes les 5 minutes
-- ---------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    if exists (select 1 from pg_available_extensions where name = 'pg_net') then
      create extension if not exists pg_net with schema extensions;
    end if;
    if exists (select 1 from cron.job where jobname = 'lepus-resume-quotidien') then
      perform cron.unschedule('lepus-resume-quotidien');
    end if;
    if exists (select 1 from cron.job where jobname = 'lepus-envoi-notifications') then
      perform cron.unschedule('lepus-envoi-notifications');
    end if;
    perform cron.schedule('lepus-resume-quotidien', '15 5 * * *', 'select lepus.preparer_resumes_toutes_fermes()');
    perform cron.schedule('lepus-envoi-notifications', '*/5 * * * *', 'select lepus.declencher_envoi()');
  else
    raise notice 'pg_cron indisponible : résumés et envois non planifiés';
  end if;
end;
$$;
