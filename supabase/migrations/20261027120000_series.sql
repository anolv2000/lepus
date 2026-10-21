-- =====================================================================
-- LEPUS 2 — Migration 11 : séries pour les graphiques (phase 3, étape 6a bis)
--
-- rpc_series(ferme, début, fin, pas) : une ligne par semaine ou par mois
-- (pas choisi automatiquement : semaine jusqu'à ~3 mois, sinon mois) avec
--   * l'effectif en fin de période (reproducteurs, sous la mère, engraissement),
--   * naissances, sevrages, morts par groupe, entrées de jeunes (pour le taux
--     de mortalité), aliments servis,
--   * ventes, lapins vendus, encaissements, charges : seulement pour les
--     rôles qui lisent les finances.
-- Lecture seule ; aucune table n'est modifiée.
-- =====================================================================

create or replace function public.rpc_series(p_ferme_id uuid, p_debut date, p_fin date, p_pas text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_pas text := coalesce(p_pas, case when p_fin - p_debut <= 100 then 'semaine' else 'mois' end);
  v_finances boolean;
  v_points jsonb;
begin
  if not lepus.est_membre(p_ferme_id) then perform lepus.erreur('ACCES_REFUSE', 'vous n''êtes pas membre de cette ferme'); end if;
  if p_debut is null or p_fin is null or p_fin < p_debut then perform lepus.erreur('PERIODE_INVALIDE', 'période invalide'); end if;
  if v_pas not in ('semaine', 'mois') then perform lepus.erreur('PAS_INVALIDE', 'pas attendu : semaine ou mois'); end if;
  if (v_pas = 'semaine' and p_fin - p_debut > 7 * 120) or (v_pas = 'mois' and p_fin - p_debut > 31 * 120) then
    perform lepus.erreur('PERIODE_TROP_LONGUE', 'période trop longue pour ce pas (120 points au plus)');
  end if;
  v_finances := lepus.a_role(p_ferme_id, array['proprietaire','administrateur','responsable_elevage','comptable','consultation']);

  with periodes as (
    select greatest(g::date, p_debut) as debut,
           least((g + case v_pas when 'semaine' then interval '7 days' else interval '1 month' end)::date - 1, p_fin) as fin
    from generate_series(date_trunc(case v_pas when 'semaine' then 'week' else 'month' end, p_debut)::date, p_fin,
                         case v_pas when 'semaine' then interval '7 days' else interval '1 month' end) g
  ),
  mvt as (
    select s.* from public.v_mouvements_effectif_signes s where s.ferme_id = p_ferme_id
  )
  select jsonb_agg(jsonb_build_object(
           'debut', p.debut, 'fin', p.fin,
           'reproducteurs', (select count(*) from public.animaux a
                             where a.ferme_id = p_ferme_id and a.annule_le is null
                               and a.categorie in ('reproducteur','futur_reproducteur')
                               and a.date_entree <= p.fin and (a.date_sortie is null or a.date_sortie > p.fin)),
           'sous_la_mere', (select coalesce(sum(m.delta), 0) from mvt m where m.sujet_type = 'portee' and m.date_mouvement <= p.fin),
           'engraissement', (select coalesce(sum(m.delta), 0) from mvt m where m.sujet_type = 'lot' and m.date_mouvement <= p.fin),
           'jeunes_debut', (select coalesce(sum(m.delta), 0) from mvt m
                            where m.sujet_type in ('portee','lot') and m.date_mouvement < p.debut),
           'entrees_jeunes', (select coalesce(sum(me.quantite), 0) from public.mouvements_effectif me
                              where me.ferme_id = p_ferme_id and me.annule_le is null
                                and me.type in ('naissance','achat','reprise_historique')
                                and num_nonnulls(me.dest_portee_id, me.dest_lot_id) = 1
                                and me.date_mouvement between p.debut and p.fin),
           'naissances', (select coalesce(sum(po.nes_vivants), 0) from public.portees po
                          where po.ferme_id = p_ferme_id and po.annule_le is null and po.date_naissance between p.debut and p.fin),
           'mises_bas', (select count(*) from public.portees po
                         where po.ferme_id = p_ferme_id and po.annule_le is null and po.date_naissance between p.debut and p.fin),
           'sevres', (select coalesce(sum(me.quantite), 0) from public.mouvements_effectif me
                      where me.ferme_id = p_ferme_id and me.annule_le is null and me.type = 'sevrage'
                        and me.date_mouvement between p.debut and p.fin),
           'morts_sous_la_mere', (select coalesce(sum(mo.quantite), 0) from public.mortalites mo
                                  where mo.ferme_id = p_ferme_id and mo.annule_le is null and mo.portee_id is not null
                                    and mo.date_deces between p.debut and p.fin),
           'morts_engraissement', (select coalesce(sum(mo.quantite), 0) from public.mortalites mo
                                   where mo.ferme_id = p_ferme_id and mo.annule_le is null and mo.lot_id is not null
                                     and mo.date_deces between p.debut and p.fin),
           'morts_reproducteurs', (select coalesce(sum(mo.quantite), 0) from public.mortalites mo
                                   where mo.ferme_id = p_ferme_id and mo.annule_le is null and mo.animal_id is not null
                                     and mo.date_deces between p.debut and p.fin),
           'aliments_kg', (select coalesce(sum(ms.quantite), 0) from public.mouvements_stock ms
                           join public.produits pr on pr.id = ms.produit_id
                           where ms.ferme_id = p_ferme_id and ms.annule_le is null and ms.type = 'distribution'
                             and pr.categorie = 'aliment' and pr.unite_stock = 'kg'
                             and ms.date_mouvement between p.debut and p.fin)
         ) || case when not v_finances then '{}'::jsonb else jsonb_build_object(
           'ventes', (select coalesce(sum(vl.montant), 0) from public.ventes v
                      join public.vente_lignes vl on vl.vente_id = v.id and vl.annule_le is null
                      where v.ferme_id = p_ferme_id and v.statut = 'validee' and v.date_vente between p.debut and p.fin),
           'lapins_vendus', (select coalesce(sum(vl.quantite), 0)::int from public.ventes v
                             join public.vente_lignes vl on vl.vente_id = v.id and vl.annule_le is null
                             where v.ferme_id = p_ferme_id and v.statut = 'validee' and v.date_vente between p.debut and p.fin
                               and vl.type_produit in ('lapin_vif','reproducteur','carcasse')),
           'encaisse', (select coalesce(sum(e.montant), 0) from public.encaissements e
                        where e.ferme_id = p_ferme_id and e.annule_le is null and e.date_encaissement between p.debut and p.fin),
           'charges', (select coalesce(sum(dl.montant), 0) from public.depenses d
                       join public.depense_lignes dl on dl.depense_id = d.id and dl.annule_le is null
                       where d.ferme_id = p_ferme_id and d.annule_le is null and dl.nature = 'charge'
                         and d.date_depense between p.debut and p.fin)) end
         order by p.debut)
    into v_points
  from periodes p;

  return jsonb_build_object('pas', v_pas, 'finances', v_finances, 'points', coalesce(v_points, '[]'));
end;
$$;

revoke execute on function public.rpc_series(uuid, date, date, text) from public, anon;
grant execute on function public.rpc_series(uuid, date, date, text) to authenticated;
