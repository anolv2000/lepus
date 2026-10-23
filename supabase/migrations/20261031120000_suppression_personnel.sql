-- =====================================================================
-- LEPUS 2 — Suppression d'une fiche du personnel
--   * Une fiche saisie par erreur (ou d'une personne jamais employée) se
--     supprime : elle est annulée (annule_le + motif), jamais effacée.
--   * Une fiche qui a un historique (paie, avances, soins, visites,
--     mortalités constatées, investigations, actions) ne se supprime pas :
--     on enregistre son départ (date de fin), l'historique reste juste.
--   * Ses tâches à faire sont désassignées ; sur demande, son accès à
--     l'application (compte relié) est retiré en même temps.
-- =====================================================================
create or replace function public.rpc_supprimer_personnel(p_operation_id uuid, p_ferme_id uuid, p_personnel_id uuid,
                                                          p_motif text, p_retirer_acces boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_p public.personnel%rowtype; v_utilise text; v_role text; v_acces boolean := false;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, array['proprietaire', 'administrateur']);
  if nullif(btrim(p_motif), '') is null then perform lepus.erreur('MOTIF_REQUIS', 'indiquez pourquoi la fiche est supprimée'); end if;

  select * into v_p from public.personnel where id = p_personnel_id and ferme_id = p_ferme_id and annule_le is null for update;
  if v_p.id is null then perform lepus.erreur('PERSONNEL_INTROUVABLE', 'fiche introuvable ou déjà supprimée'); end if;

  select string_agg(libelle, ', ') into v_utilise from (
    select 'paie' as libelle where exists (select 1 from public.bulletins_paie where personnel_id = v_p.id)
    union all select 'avances' where exists (select 1 from public.avances_personnel where personnel_id = v_p.id)
    union all select 'soins' where exists (select 1 from public.interventions_sanitaires where intervenant_id = v_p.id)
    union all select 'visites vétérinaires' where exists (select 1 from public.visites_veterinaires where veterinaire_id = v_p.id)
    union all select 'mortalités constatées' where exists (select 1 from public.mortalites where constate_par = v_p.id)
    union all select 'investigations' where exists (select 1 from public.investigations_mortalite where responsable_id = v_p.id)
    union all select 'actions correctives' where exists (select 1 from public.actions_correctives where responsable_id = v_p.id)
  ) x;
  if v_utilise is not null then
    perform lepus.erreur('PERSONNEL_UTILISE',
      'cette personne a un historique (' || v_utilise || ') : enregistrez plutôt son départ (Modifier › date de fin)');
  end if;

  if coalesce(p_retirer_acces, false) and v_p.profil_id is not null then
    select role into v_role from public.membres_ferme
    where ferme_id = p_ferme_id and profil_id = v_p.profil_id and actif and annule_le is null;
    if v_role = 'proprietaire' then
      perform lepus.erreur('ACCES_PROPRIETAIRE', 'le compte d''un propriétaire ne se retire pas ici');
    end if;
    update public.membres_ferme set actif = false
    where ferme_id = p_ferme_id and profil_id = v_p.profil_id and actif and annule_le is null;
    v_acces := found;
  end if;

  update public.taches set assigne_a = null where assigne_a = v_p.id and statut = 'a_faire';
  update public.personnel
  set annule_le = now(), annule_par = lepus.utilisateur(), motif_annulation = btrim(p_motif), actif = false
  where id = v_p.id;

  return lepus.terminer_operation(p_operation_id, 'rpc_supprimer_personnel',
    jsonb_build_object('personnel_id', v_p.id, 'acces_retire', v_acces));
end;
$$;

revoke execute on function public.rpc_supprimer_personnel(uuid, uuid, uuid, text, boolean) from public, anon;
grant execute on function public.rpc_supprimer_personnel(uuid, uuid, uuid, text, boolean) to authenticated;
