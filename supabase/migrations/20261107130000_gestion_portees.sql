-- =====================================================================
-- LEPUS 2 — Modifier ou supprimer une portée (propriétaire, administrateur)
--
--   * modifier : date de mise bas, nés vivants, morts-nés, code, observations ;
--     les tâches automatiques (pesées, sevrage) suivent la nouvelle date ;
--   * supprimer : mise bas enregistrée par erreur, sans historique ;
--     la saillie redevient en attente de mise bas (elle peut être ressaisie).
-- =====================================================================

-- Une portée supprimée (annulée) ne bloque ni sa saillie ni son code
alter table public.portees drop constraint if exists portees_saillie_id_key;
alter table public.portees drop constraint if exists portees_ferme_id_code_key;
create unique index if not exists portees_saillie_uk on public.portees (saillie_id) where annule_le is null;
create unique index if not exists portees_code_uk on public.portees (ferme_id, code) where annule_le is null;

create or replace function lepus.exiger_gestion_portee(p_portee_id uuid)
returns public.portees
language plpgsql
security definer
set search_path = ''
as $$
declare v_p public.portees;
begin
  select * into v_p from public.portees where id = p_portee_id and annule_le is null for update;
  if v_p.id is null then perform lepus.erreur('PORTEE_INTROUVABLE', 'portée introuvable'); end if;
  perform lepus.exiger_role(v_p.ferme_id, array['proprietaire', 'administrateur']);
  return v_p;
end;
$$;

-- ---------------------------------------------------------------------
-- Modifier une portée
-- p_modifs : date_naissance, nes_vivants, nes_morts, code, observations (champs présents seulement)
-- ---------------------------------------------------------------------
create or replace function public.rpc_modifier_portee(p_portee_id uuid, p_modifs jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_p public.portees; v_saillie date; v_date date; v_vivants int; v_morts int; v_code text;
  v_premier date; v_effectif int; v_apres int; v_ecart int;
begin
  v_p := lepus.exiger_gestion_portee(p_portee_id);
  select date_saillie into v_saillie from public.saillies where id = v_p.saillie_id;
  v_date := coalesce((p_modifs ->> 'date_naissance')::date, v_p.date_naissance);
  v_vivants := coalesce((p_modifs ->> 'nes_vivants')::int, v_p.nes_vivants);
  v_morts := coalesce((p_modifs ->> 'nes_morts')::int, v_p.nes_morts);
  v_code := coalesce(upper(btrim(p_modifs ->> 'code')), v_p.code);

  if v_code = '' then perform lepus.erreur('CODE_REQUIS', 'indiquez le code de la portée'); end if;
  if v_code <> v_p.code and exists (select 1 from public.portees where ferme_id = v_p.ferme_id and code = v_code
                                    and annule_le is null and id <> p_portee_id) then
    perform lepus.erreur('PORTEE_EXISTE', format('la portée %s existe déjà', v_code));
  end if;
  if v_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date de mise bas ne peut pas être dans le futur'); end if;
  if v_date < v_saillie then
    perform lepus.erreur('DATE_AVANT_SAILLIE', format('la saillie date du %s : la mise bas ne peut pas être avant', lepus.jj_mm_aaaa(v_saillie)));
  end if;
  if v_vivants < 0 or v_morts < 0 or v_vivants + v_morts = 0 then
    perform lepus.erreur('NOMBRES_INVALIDES', 'indiquez le nombre de nés vivants et de morts-nés (au moins un lapereau)');
  end if;

  -- La date ne peut pas suivre un mouvement, une pesée ou un contrôle de la portée
  select min(d) into v_premier from (
    select date_mouvement as d from public.mouvements_effectif
    where annule_le is null and type <> 'naissance' and p_portee_id in (source_portee_id, dest_portee_id)
    union all select date_pesee from public.pesees where portee_id = p_portee_id and annule_le is null
    union all select date_controle from public.controles_portees where portee_id = p_portee_id and annule_le is null
    union all select date_sevrage from public.portees where id = p_portee_id
  ) x;
  if v_date > v_premier then
    perform lepus.erreur('DATE_APRES_SUIVI',
      format('la portée a un suivi depuis le %s : la mise bas ne peut pas être plus tard', lepus.jj_mm_aaaa(v_premier)));
  end if;

  -- Nés vivants : l'effectif actuel suit l'écart ; il doit rester cohérent avec le statut
  v_ecart := v_vivants - v_p.nes_vivants;
  if v_ecart <> 0 then
    if v_p.nes_vivants = 0 or v_vivants = 0 then
      perform lepus.erreur('PORTEE_A_RESSAISIR',
        'passer de 0 né vivant à plusieurs (ou l''inverse) change toute la portée : supprimez-la et ressaisissez la mise bas');
    end if;
    v_effectif := lepus.effectif('portee', p_portee_id, null);
    v_apres := v_effectif + v_ecart;
    if v_apres < 0 or (v_p.statut = 'allaitement' and v_apres = 0) then
      perform lepus.erreur('NES_VIVANTS_TROP_BAS',
        format('%s lapereau(x) sont déjà sortis de la portée (sevrage, mortalité, adoption…) : pas moins de %s nés vivants',
               v_p.nes_vivants - v_effectif, v_p.nes_vivants - v_effectif + case when v_p.statut = 'allaitement' then 1 else 0 end));
    end if;
    if v_p.statut <> 'allaitement' and v_apres <> 0 then
      perform lepus.erreur('PORTEE_SEVREE',
        'la portée est déjà sevrée ou perdue : son nombre de nés vivants ne peut plus changer');
    end if;
    update public.mouvements_effectif set quantite = v_vivants
    where dest_portee_id = p_portee_id and type = 'naissance' and annule_le is null;
  end if;

  update public.mouvements_effectif set date_mouvement = v_date
  where dest_portee_id = p_portee_id and type = 'naissance' and annule_le is null;
  update public.affectations_cage set debut = v_date
  where portee_id = p_portee_id and annule_le is null and debut = v_p.date_naissance;
  -- Tâches automatiques (pesées, sevrage) décalées avec la date
  if v_date <> v_p.date_naissance then
    update public.taches set echeance = echeance + (v_date - v_p.date_naissance)
    where objet_type = 'portee' and objet_id = p_portee_id and statut = 'a_faire' and source = 'auto';
  end if;

  update public.portees set
    code = v_code, date_naissance = v_date, nes_vivants = v_vivants, nes_morts = v_morts,
    observations = case when p_modifs ? 'observations' then nullif(btrim(p_modifs ->> 'observations'), '') else observations end
  where id = p_portee_id;

  return jsonb_build_object('portee_id', p_portee_id, 'code', v_code, 'effectif', lepus.effectif('portee', p_portee_id, null));
end;
$$;

-- ---------------------------------------------------------------------
-- Supprimer une portée (mise bas enregistrée par erreur)
-- ---------------------------------------------------------------------
create or replace function public.rpc_supprimer_portee(p_operation_id uuid, p_portee_id uuid, p_motif text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_p public.portees; v_motif text := nullif(btrim(p_motif), '');
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  v_p := lepus.exiger_gestion_portee(p_portee_id);
  if v_motif is null then perform lepus.erreur('MOTIF_REQUIS', 'indiquez pourquoi la portée est supprimée'); end if;

  if exists (select 1 from public.mouvements_effectif where annule_le is null and type <> 'naissance'
             and p_portee_id in (source_portee_id, dest_portee_id))
     or exists (select 1 from public.pesees where portee_id = p_portee_id and annule_le is null)
     or exists (select 1 from public.controles_portees where portee_id = p_portee_id and annule_le is null)
     or exists (select 1 from public.mortalites where portee_id = p_portee_id and annule_le is null)
     or exists (select 1 from public.interventions_sanitaires where portee_id = p_portee_id and annule_le is null)
     or exists (select 1 from public.vente_lignes where portee_id = p_portee_id and annule_le is null)
     or exists (select 1 from public.investigations_mortalite where portee_id = p_portee_id and annule_le is null)
     or exists (select 1 from public.animaux where portee_origine_id = p_portee_id and annule_le is null) then
    perform lepus.erreur('PORTEE_AVEC_HISTORIQUE',
      'cette portée a déjà un suivi (contrôle, pesée, sevrage, mortalité, adoption…) : corrigez-la plutôt avec « Modifier »');
  end if;

  update public.mouvements_effectif set annule_le = now(), annule_par = lepus.utilisateur(),
         motif_annulation = 'Suppression de la portée ' || v_p.code || ' : ' || v_motif
  where dest_portee_id = p_portee_id and annule_le is null;
  update public.affectations_cage set annule_le = now(), annule_par = lepus.utilisateur(),
         motif_annulation = 'Suppression de la portée ' || v_p.code
  where portee_id = p_portee_id and annule_le is null;
  update public.taches set statut = 'annulee' where objet_type = 'portee' and objet_id = p_portee_id and statut = 'a_faire';
  update public.alertes set statut = 'resolue', resolue_le = now(), resolue_par = lepus.utilisateur()
  where objet_type = 'portee' and objet_id = p_portee_id and statut <> 'resolue';
  update public.portees set annule_le = now(), annule_par = lepus.utilisateur(), motif_annulation = v_motif where id = p_portee_id;
  -- La saillie attend de nouveau sa mise bas (et sa palpation si elle n'a pas été faite)
  update public.taches t set statut = 'a_faire'
  where t.objet_type = 'saillie' and t.objet_id = v_p.saillie_id and t.statut = 'faite' and t.source = 'auto'
    and (t.type = 'mise_bas'
         or (t.type = 'palpation' and (select resultat_palpation from public.saillies where id = v_p.saillie_id) is null));

  return lepus.terminer_operation(p_operation_id, 'rpc_supprimer_portee',
    jsonb_build_object('portee_id', p_portee_id, 'code', v_p.code, 'saillie_id', v_p.saillie_id));
end;
$$;

revoke execute on function lepus.exiger_gestion_portee(uuid) from public, anon, authenticated;
revoke execute on function public.rpc_modifier_portee(uuid, jsonb) from public, anon;
revoke execute on function public.rpc_supprimer_portee(uuid, uuid, text) from public, anon;
grant execute on function public.rpc_modifier_portee(uuid, jsonb) to authenticated;
grant execute on function public.rpc_supprimer_portee(uuid, uuid, text) to authenticated;
