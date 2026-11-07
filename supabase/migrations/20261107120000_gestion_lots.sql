-- =====================================================================
-- LEPUS 2 — Gestion des lots d'engraissement à la main
--
-- En plus des lots créés au sevrage :
--   * constituer un lot (saisie élevage, animalier compris) à partir
--       - d'autres lots (regroupement, séparation) : transferts,
--       - de lapins déjà à la ferme et pas encore dans Lepus (reprise),
--       - de lapins achetés ;
--   * modifier un lot (code, date, objectif, race, observations),
--   * clôturer un lot, même s'il reste des lapins comptés (écart d'inventaire avec motif),
--   * supprimer un lot créé par erreur (s'il n'a encore aucun historique).
--   Ces trois dernières actions : propriétaire et administrateur seulement.
-- =====================================================================

-- Le code d'un lot supprimé (annulé) peut être réutilisé
alter table public.lots drop constraint if exists lots_ferme_id_code_key;
create unique index if not exists lots_code_uk on public.lots (ferme_id, code) where annule_le is null;

create or replace function lepus.exiger_gestion_lot(p_lot_id uuid)
returns public.lots
language plpgsql
security definer
set search_path = ''
as $$
declare v_lot public.lots;
begin
  select * into v_lot from public.lots where id = p_lot_id and annule_le is null for update;
  if v_lot.id is null then perform lepus.erreur('LOT_INTROUVABLE', 'lot introuvable'); end if;
  perform lepus.exiger_role(v_lot.ferme_id, array['proprietaire', 'administrateur']);
  return v_lot;
end;
$$;

-- ---------------------------------------------------------------------
-- Constituer un lot
-- p_lot : code, date_constitution, objectif, race_id, observations,
--         origine ('transfert' | 'reprise' | 'achat'),
--         sources [{lot_id, quantite}] (transfert) ou quantite (reprise, achat), motif
-- ---------------------------------------------------------------------
create or replace function public.rpc_constituer_lot(p_operation_id uuid, p_ferme_id uuid, p_lot jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_lot uuid; v_code text := upper(btrim(p_lot ->> 'code'));
  v_date date := coalesce((p_lot ->> 'date_constitution')::date, current_date);
  v_origine text := p_lot ->> 'origine';
  v_source jsonb; v_src uuid; v_qte int; v_total int := 0;
  v_motif text := nullif(btrim(p_lot ->> 'motif'), '');
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, lepus.roles('elevage_s'));

  if v_code is null or v_code = '' then perform lepus.erreur('CODE_REQUIS', 'indiquez le code du lot'); end if;
  if v_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date ne peut pas être dans le futur'); end if;
  if v_origine is null or v_origine not in ('transfert', 'reprise', 'achat') then
    perform lepus.erreur('ORIGINE_INVALIDE', 'origine attendue : transfert, reprise ou achat');
  end if;
  if exists (select 1 from public.lots where ferme_id = p_ferme_id and code = v_code and annule_le is null) then
    perform lepus.erreur('LOT_EXISTE', format('le lot %s existe déjà', v_code));
  end if;

  insert into public.lots (ferme_id, code, date_constitution, objectif, race_id, observations)
  values (p_ferme_id, v_code, v_date, coalesce(p_lot ->> 'objectif', 'engraissement'),
          (p_lot ->> 'race_id')::uuid, nullif(btrim(p_lot ->> 'observations'), ''))
  returning id into v_lot;

  if v_origine = 'transfert' then
    if jsonb_typeof(p_lot -> 'sources') is distinct from 'array' or jsonb_array_length(p_lot -> 'sources') = 0 then
      perform lepus.erreur('SOURCES_REQUISES', 'indiquez au moins un lot d''origine et un nombre');
    end if;
    for v_source in select * from jsonb_array_elements(p_lot -> 'sources') loop
      v_src := (v_source ->> 'lot_id')::uuid;
      v_qte := (v_source ->> 'quantite')::int;
      if coalesce(v_qte, 0) <= 0 then perform lepus.erreur('QUANTITE_INVALIDE', 'chaque nombre doit être positif'); end if;
      if v_src = v_lot or lepus.ferme_du_sujet('lot', v_src) is distinct from p_ferme_id then
        perform lepus.erreur('LOT_INTROUVABLE', 'lot d''origine introuvable dans cette ferme');
      end if;
      perform lepus.reserver_effectif('lot', v_src, v_date, v_qte);
      insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_lot_id, dest_lot_id, motif)
      values (p_ferme_id, v_date, 'transfert', v_qte, v_src, v_lot, coalesce(v_motif, 'Constitution du lot ' || v_code));
      perform lepus.cloturer_lot_si_vide(v_src, v_date);
      v_total := v_total + v_qte;
    end loop;
  else
    v_qte := (p_lot ->> 'quantite')::int;
    if coalesce(v_qte, 0) <= 0 then perform lepus.erreur('QUANTITE_INVALIDE', 'indiquez le nombre de lapins'); end if;
    insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, dest_lot_id, motif)
    values (p_ferme_id, v_date, case v_origine when 'reprise' then 'reprise_historique' else 'achat' end, v_qte, v_lot,
            case when v_origine = 'reprise' then coalesce(v_motif, 'Lapins déjà présents, repris dans Lepus') else v_motif end);
    v_total := v_qte;
  end if;

  return lepus.terminer_operation(p_operation_id, 'rpc_constituer_lot',
    jsonb_build_object('lot_id', v_lot, 'code', v_code, 'effectif', v_total));
end;
$$;

-- ---------------------------------------------------------------------
-- Modifier un lot (propriétaire, administrateur)
-- p_modifs : code, date_constitution, objectif, race_id, observations (champs présents seulement)
-- ---------------------------------------------------------------------
create or replace function public.rpc_modifier_lot(p_lot_id uuid, p_modifs jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_lot public.lots; v_code text; v_date date; v_premier date;
begin
  v_lot := lepus.exiger_gestion_lot(p_lot_id);
  v_code := coalesce(upper(btrim(p_modifs ->> 'code')), v_lot.code);
  v_date := coalesce((p_modifs ->> 'date_constitution')::date, v_lot.date_constitution);

  if v_code = '' then perform lepus.erreur('CODE_REQUIS', 'indiquez le code du lot'); end if;
  if v_code <> v_lot.code and exists (select 1 from public.lots where ferme_id = v_lot.ferme_id and code = v_code
                                      and annule_le is null and id <> p_lot_id) then
    perform lepus.erreur('LOT_EXISTE', format('le lot %s existe déjà', v_code));
  end if;
  if v_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date ne peut pas être dans le futur'); end if;
  -- La date de constitution ne peut pas suivre le premier mouvement du lot ni sa clôture
  select min(date_mouvement) into v_premier from public.mouvements_effectif
  where annule_le is null and p_lot_id in (source_lot_id, dest_lot_id);
  if v_date > least(v_premier, v_lot.date_cloture) then
    perform lepus.erreur('DATE_APRES_MOUVEMENT',
      format('le lot a des mouvements depuis le %s : la constitution ne peut pas être plus tard',
             lepus.jj_mm_aaaa(least(v_premier, v_lot.date_cloture))));
  end if;

  update public.lots set
    code = v_code,
    date_constitution = v_date,
    objectif = coalesce(p_modifs ->> 'objectif', objectif),
    race_id = case when p_modifs ? 'race_id' then (p_modifs ->> 'race_id')::uuid else race_id end,
    observations = case when p_modifs ? 'observations' then nullif(btrim(p_modifs ->> 'observations'), '') else observations end
  where id = p_lot_id;

  return jsonb_build_object('lot_id', p_lot_id, 'code', v_code);
end;
$$;

-- ---------------------------------------------------------------------
-- Clôturer un lot (propriétaire, administrateur)
-- S'il reste des lapins comptés, le motif est obligatoire : ils sortent en écart d'inventaire.
-- ---------------------------------------------------------------------
create or replace function public.rpc_cloturer_lot(p_operation_id uuid, p_lot_id uuid, p_date date, p_motif text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_lot public.lots; v_reste int; v_dernier date;
  v_date date := coalesce(p_date, current_date); v_motif text := nullif(btrim(p_motif), '');
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  v_lot := lepus.exiger_gestion_lot(p_lot_id);
  if v_lot.statut = 'cloture' then perform lepus.erreur('LOT_CLOTURE', 'ce lot est déjà clôturé'); end if;
  if v_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date ne peut pas être dans le futur'); end if;
  if v_date < v_lot.date_constitution then
    perform lepus.erreur('DATE_AVANT_GROUPE', format('le lot n''existe que depuis le %s', lepus.jj_mm_aaaa(v_lot.date_constitution)));
  end if;
  select max(date_mouvement) into v_dernier from public.mouvements_effectif
  where annule_le is null and p_lot_id in (source_lot_id, dest_lot_id);
  if v_date < v_dernier then
    perform lepus.erreur('DATE_AVANT_MOUVEMENT', format('le lot a un mouvement le %s : clôturez-le à cette date ou après',
                                                         lepus.jj_mm_aaaa(v_dernier)));
  end if;

  v_reste := lepus.effectif('lot', p_lot_id, null);
  if v_reste > 0 then
    if v_motif is null then
      perform lepus.erreur('MOTIF_REQUIS', format('il reste %s lapin(s) dans ce lot : indiquez le motif de l''écart', v_reste));
    end if;
    insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_lot_id, motif)
    values (v_lot.ferme_id, v_date, 'ajustement_inventaire', v_reste, p_lot_id, 'Clôture du lot : ' || v_motif);
  end if;

  update public.lots set statut = 'cloture', date_cloture = v_date,
         observations = case when v_motif is null then observations
                             else concat_ws(E'\n', observations, 'Clôture : ' || v_motif) end
  where id = p_lot_id;
  perform lepus.liberer_cage('lot', p_lot_id, v_date);
  update public.taches set statut = 'annulee'
  where objet_type = 'lot' and objet_id = p_lot_id and statut = 'a_faire';

  return lepus.terminer_operation(p_operation_id, 'rpc_cloturer_lot',
    jsonb_build_object('lot_id', p_lot_id, 'ecart', v_reste));
end;
$$;

-- ---------------------------------------------------------------------
-- Supprimer un lot créé par erreur (propriétaire, administrateur)
-- Seulement s'il n'a aucun historique (pesée, mortalité, vente, abattage, soin, aliment, sortie).
-- Ses entrées sont annulées : les lapins retournent aux lots ou portées d'origine.
-- ---------------------------------------------------------------------
create or replace function public.rpc_supprimer_lot(p_operation_id uuid, p_lot_id uuid, p_motif text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_lot public.lots; v_m record; v_motif text := nullif(btrim(p_motif), '');
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  v_lot := lepus.exiger_gestion_lot(p_lot_id);
  if v_motif is null then perform lepus.erreur('MOTIF_REQUIS', 'indiquez pourquoi le lot est supprimé'); end if;

  if exists (select 1 from public.mouvements_effectif where source_lot_id = p_lot_id and annule_le is null)
     or exists (select 1 from public.pesees where lot_id = p_lot_id and annule_le is null)
     or exists (select 1 from public.mortalites where lot_id = p_lot_id and annule_le is null)
     or exists (select 1 from public.vente_lignes where lot_id = p_lot_id and annule_le is null)
     or exists (select 1 from public.abattages where lot_id = p_lot_id and annule_le is null)
     or exists (select 1 from public.interventions_sanitaires where lot_id = p_lot_id and annule_le is null)
     or exists (select 1 from public.mouvements_stock where lot_id = p_lot_id and annule_le is null)
     or exists (select 1 from public.depense_lignes where lot_id = p_lot_id and annule_le is null)
     or exists (select 1 from public.investigations_mortalite where lot_id = p_lot_id and annule_le is null) then
    perform lepus.erreur('LOT_AVEC_HISTORIQUE',
      'ce lot a déjà un historique (pesée, mortalité, vente, sortie…) : clôturez-le plutôt');
  end if;

  -- Les entrées du lot sont annulées : retour aux lots ou portées d'origine
  for v_m in select * from public.mouvements_effectif where dest_lot_id = p_lot_id and annule_le is null for update loop
    update public.mouvements_effectif set annule_le = now(), annule_par = lepus.utilisateur(),
           motif_annulation = 'Suppression du lot ' || v_lot.code || ' : ' || v_motif
    where id = v_m.id;
    if v_m.source_lot_id is not null and lepus.effectif('lot', v_m.source_lot_id, null) > 0 then
      update public.lots set statut = 'actif', date_cloture = null where id = v_m.source_lot_id and statut = 'cloture';
    elsif v_m.source_portee_id is not null and lepus.effectif('portee', v_m.source_portee_id, null) > 0 then
      update public.portees set statut = 'allaitement', date_sevrage = null
      where id = v_m.source_portee_id and statut = 'sevree';
    end if;
  end loop;

  update public.affectations_cage set annule_le = now(), annule_par = lepus.utilisateur(),
         motif_annulation = 'Suppression du lot ' || v_lot.code
  where lot_id = p_lot_id and annule_le is null;
  update public.taches set statut = 'annulee' where objet_type = 'lot' and objet_id = p_lot_id and statut = 'a_faire';
  update public.alertes set statut = 'resolue', resolue_le = now(), resolue_par = lepus.utilisateur()
  where objet_type = 'lot' and objet_id = p_lot_id and statut <> 'resolue';
  update public.lots set annule_le = now(), annule_par = lepus.utilisateur(), motif_annulation = v_motif where id = p_lot_id;

  return lepus.terminer_operation(p_operation_id, 'rpc_supprimer_lot', jsonb_build_object('lot_id', p_lot_id, 'code', v_lot.code));
end;
$$;

revoke execute on function lepus.exiger_gestion_lot(uuid) from public, anon, authenticated;
revoke execute on function public.rpc_constituer_lot(uuid, uuid, jsonb) from public, anon;
revoke execute on function public.rpc_modifier_lot(uuid, jsonb) from public, anon;
revoke execute on function public.rpc_cloturer_lot(uuid, uuid, date, text) from public, anon;
revoke execute on function public.rpc_supprimer_lot(uuid, uuid, text) from public, anon;
grant execute on function public.rpc_constituer_lot(uuid, uuid, jsonb) to authenticated;
grant execute on function public.rpc_modifier_lot(uuid, jsonb) to authenticated;
grant execute on function public.rpc_cloturer_lot(uuid, uuid, date, text) to authenticated;
grant execute on function public.rpc_supprimer_lot(uuid, uuid, text) to authenticated;
