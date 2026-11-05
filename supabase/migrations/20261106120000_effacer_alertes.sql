-- =====================================================================
-- LEPUS 2 — Effacer les alertes (propriétaire, administrateur)
--
-- « Effacer » passe une alerte active au statut « vue » (qui existait déjà) :
--   * elle disparaît de la liste et de la pastille de l'application ;
--   * le contrôle quotidien la garde telle quelle tant que la situation dure
--     (pas de doublon) et la résout quand la situation disparaît ;
--   * elle redevient active, avec une nouvelle notification, si sa gravité change ;
--   * une alerte d'événement (mortalité, écart de comptage) reste effacée.
-- =====================================================================

alter table public.alertes
  add column if not exists vue_le timestamptz,
  add column if not exists vue_par uuid;

-- p_alerte_ids : les alertes à effacer ; null = toutes les alertes actives de la ferme
create or replace function public.rpc_effacer_alertes(p_ferme_id uuid, p_alerte_ids uuid[] default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_n int;
begin
  perform lepus.exiger_role(p_ferme_id, array['proprietaire', 'administrateur']);
  update public.alertes
  set statut = 'vue', vue_le = now(), vue_par = lepus.utilisateur()
  where ferme_id = p_ferme_id and statut = 'active'
    and (p_alerte_ids is null or id = any (p_alerte_ids));
  get diagnostics v_n = row_count;
  return jsonb_build_object('ferme_id', p_ferme_id, 'effacees', v_n);
end;
$$;

revoke execute on function public.rpc_effacer_alertes(uuid, uuid[]) from public, anon;
grant execute on function public.rpc_effacer_alertes(uuid, uuid[]) to authenticated;
