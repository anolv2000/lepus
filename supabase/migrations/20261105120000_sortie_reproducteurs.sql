-- =====================================================================
-- LEPUS 2 — Sortie d'un reproducteur (mort, réforme, consommation, don)
--
-- Les saisies existent déjà côté base (rpc_enregistrer_mortalite avec un animal,
-- rpc_sortir_animal) ; l'application les propose maintenant depuis la fiche.
-- Ce complément range ce qui restait en suspens quand un reproducteur quitte
-- le cheptel : ses tâches automatiques encore à faire (palpation, mise bas
-- attendue de ses saillies, rappels de soin) sont annulées.
-- =====================================================================

create or replace function lepus.tg_animaux_sortie()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.statut = 'actif' and new.statut <> 'actif' then
    update public.taches t set statut = 'annulee'
    where t.ferme_id = new.ferme_id and t.statut = 'a_faire' and t.source = 'auto'
      and (   (t.objet_type = 'animal' and t.objet_id = new.id)
           or (t.objet_type = 'saillie' and t.type in ('palpation', 'mise_bas')
               and t.objet_id in (select s.id from public.saillies s where s.femelle_id = new.id)));
  end if;
  return null;
end;
$$;

drop trigger if exists tg_animaux_sortie on public.animaux;
create trigger tg_animaux_sortie after update of statut on public.animaux
  for each row execute function lepus.tg_animaux_sortie();

revoke execute on function lepus.tg_animaux_sortie() from public, anon, authenticated;
