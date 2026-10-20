-- =====================================================================
-- LEPUS 2 — Migration 5 : contrôle quotidien (alertes et tâches)
-- Phase 2, étape 5.
--
-- Chaque matin (06:00 heure du Bénin) et à la demande depuis l'application,
-- pour chaque ferme :
--   * les alertes « d'état » sont recalculées : créées si la situation
--     l'exige, mises à jour si elle évolue, RÉSOLUES automatiquement quand
--     elle est corrigée (palpation saisie, stock réapprovisionné…) ;
--   * les tâches de l'animalier manquantes sont créées (palpation, mise bas,
--     pesées, sevrage), y compris pour les données reprises de Sheets.
-- Les alertes d'événement (mortalité anormale, morts-nés, écart de comptage,
-- gestation hors fenêtre) restent créées par les fonctions de saisie et ne
-- sont jamais résolues automatiquement.
-- Toutes les durées viennent de la table « parametres » (modifiables par ferme).
-- =====================================================================

-- Nouveau type d'alerte : sevrage non enregistré à l'âge prévu
alter table public.alertes drop constraint alertes_type_check;
alter table public.alertes add constraint alertes_type_check check (type in (
  'mortalite_anormale','mortalite_naissance','ecart_comptage','stock_bas','peremption','delai_attente',
  'rappel_soin','retard_palpation','retard_mise_bas','pesee_manquee','croissance_faible',
  'gestation_hors_fenetre','action_corrective_retard','sevrage_retard'));

-- Âge maximal des pesées prises en compte pour l'alerte de croissance
insert into public.parametres (ferme_id, cle, valeur, unite, libelle) values
  (null, 'fraicheur_pesee_croissance', 14, 'jours', 'Comparer à la courbe seulement les pesées de moins de ce nombre de jours')
on conflict do nothing;

-- ---------------------------------------------------------------------
-- Poids attendu à un âge donné (interpolation linéaire de la courbe).
-- Courbe de l'organisation si elle en a une pour cette race, sinon courbe
-- standard. Null hors de la plage de la courbe.
-- ---------------------------------------------------------------------
create or replace function lepus.poids_attendu(p_organisation_id uuid, p_race_id uuid, p_age integer)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  with source as (
    select case when exists (select 1 from public.courbes_croissance x
                             where x.race_id = p_race_id and x.organisation_id = p_organisation_id
                               and x.annule_le is null)
                then p_organisation_id end as org
  ), c as (
    select cc.age_jours, cc.poids_attendu_kg
    from public.courbes_croissance cc, source
    where cc.race_id = p_race_id and cc.annule_le is null
      and cc.organisation_id is not distinct from source.org
  ), bas as (
    select * from c where age_jours <= p_age order by age_jours desc limit 1
  ), haut as (
    select * from c where age_jours >= p_age order by age_jours limit 1
  )
  select case when bas.age_jours = haut.age_jours then bas.poids_attendu_kg
              else round(bas.poids_attendu_kg + (haut.poids_attendu_kg - bas.poids_attendu_kg)
                         * (p_age - bas.age_jours)::numeric / (haut.age_jours - bas.age_jours), 3) end
  from bas, haut
$$;

-- ---------------------------------------------------------------------
-- Situations qui justifient une alerte à la date p_date
-- (une ligne = une alerte active attendue)
-- ---------------------------------------------------------------------
create or replace function lepus.situations_alerte(p_ferme_id uuid, p_date date)
returns table (type text, gravite text, objet_type text, objet_id uuid, message text)
language sql
stable
security definer
set search_path = ''
as $$
  with p as (
    select coalesce(public.f_parametre(p_ferme_id, 'delai_palpation'), 12)::int            as palpation,
           coalesce(public.f_parametre(p_ferme_id, 'fenetre_mise_bas_max'), 35)::int       as fenetre_max,
           coalesce(public.f_parametre(p_ferme_id, 'age_sevrage'), 30)::int                as sevrage,
           coalesce(public.f_parametre(p_ferme_id, 'intervalle_pesee_portee'), 7)::int     as intervalle_pesee,
           coalesce(public.f_parametre(p_ferme_id, 'delai_relance_tache'), 2)::int         as relance,
           coalesce(public.f_parametre(p_ferme_id, 'tolerance_ecart_poids'), 0.10)         as tolerance,
           coalesce(public.f_parametre(p_ferme_id, 'delai_alerte_rappel_soin'), 7)::int    as rappel,
           coalesce(public.f_parametre(p_ferme_id, 'delai_alerte_peremption'), 30)::int    as peremption,
           coalesce(public.f_parametre(p_ferme_id, 'fraicheur_pesee_croissance'), 14)::int as fraicheur,
           (select organisation_id from public.fermes where id = p_ferme_id)               as organisation_id
  ),
  -- Dernière saillie de chaque femelle active, sans mise bas ni palpation négative
  derniere_saillie as (
    select distinct on (s.femelle_id) s.id, s.date_saillie, s.resultat_palpation, a.code
    from public.saillies s
    join public.animaux a on a.id = s.femelle_id
    where s.ferme_id = p_ferme_id and s.annule_le is null and s.date_saillie <= p_date
      and a.statut = 'actif' and a.annule_le is null
    order by s.femelle_id, s.date_saillie desc, s.cree_le desc
  ),
  en_attente as (
    select d.* from derniere_saillie d
    where coalesce(d.resultat_palpation, '') <> 'negative'
      and not exists (select 1 from public.portees po where po.saillie_id = d.id and po.annule_le is null)
  ),
  portee_active as (
    select po.id, po.code, po.date_naissance, p_date - po.date_naissance as age, a.race_id,
           lepus.effectif('portee', po.id, p_date) as effectif,
           (select max(pe.date_pesee) from public.pesees pe
            where pe.portee_id = po.id and pe.annule_le is null and pe.date_pesee <= p_date) as derniere_pesee
    from public.portees po
    join public.animaux a on a.id = po.mere_id
    where po.ferme_id = p_ferme_id and po.annule_le is null and po.statut = 'allaitement'
      and po.date_naissance <= p_date
  ),
  derniere_pesee as (
    select distinct on (coalesce(pe.animal_id, pe.portee_id, pe.lot_id))
           pe.id, pe.animal_id, pe.portee_id, pe.lot_id, pe.date_pesee, pe.poids_moyen_kg,
           coalesce(pe.age_jours, case when pe.animal_id is not null
                                       then pe.date_pesee - (select date_naissance from public.animaux where id = pe.animal_id)
                                       when pe.portee_id is not null
                                       then pe.date_pesee - (select date_naissance from public.portees where id = pe.portee_id) end) as age
    from public.pesees pe
    where pe.ferme_id = p_ferme_id and pe.annule_le is null and pe.date_pesee <= p_date
    order by coalesce(pe.animal_id, pe.portee_id, pe.lot_id), pe.date_pesee desc, pe.cree_le desc
  ),
  croissance as (
    select dp.*,
           case when dp.animal_id is not null then 'animal' when dp.portee_id is not null then 'portee' else 'lot' end as sujet_type,
           coalesce(dp.animal_id, dp.portee_id, dp.lot_id) as sujet_id,
           lepus.poids_attendu(p.organisation_id,
             coalesce((select race_id from public.animaux where id = dp.animal_id),
                      (select a.race_id from public.portees po join public.animaux a on a.id = po.mere_id where po.id = dp.portee_id),
                      (select race_id from public.lots where id = dp.lot_id)),
             dp.age) as attendu
    from derniere_pesee dp, p
    where dp.date_pesee > p_date - p.fraicheur and dp.age is not null
      and (dp.animal_id is null or exists (select 1 from public.animaux a where a.id = dp.animal_id and a.statut = 'actif'))
      and (dp.portee_id is null or exists (select 1 from public.portees po where po.id = dp.portee_id and po.statut = 'allaitement'))
      and (dp.lot_id is null or exists (select 1 from public.lots l where l.id = dp.lot_id and l.statut = 'actif'))
  )

  -- 1. Palpation en retard (rappel à l'animalier dès J+délai, alerte après la relance)
  select 'retard_palpation', 'attention', 'saillie', e.id,
         format('Palpation de %s non enregistrée : prévue le %s (saillie du %s)', e.code,
                lepus.jj_mm_aaaa(e.date_saillie + p.palpation), lepus.jj_mm_aaaa(e.date_saillie))
  from en_attente e, p
  where e.resultat_palpation is null
    and p_date > e.date_saillie + p.palpation + p.relance
    and p_date <= e.date_saillie + p.fenetre_max

  union all
  -- 2. Mise bas non enregistrée après la fenêtre de gestation
  select 'retard_mise_bas', 'attention', 'saillie', e.id,
         format('%s : aucune mise bas enregistrée %s jours après la saillie du %s. Saisissez la mise bas, ou une palpation négative si la femelle est vide.',
                e.code, p_date - e.date_saillie, lepus.jj_mm_aaaa(e.date_saillie))
  from en_attente e, p
  where p_date > e.date_saillie + p.fenetre_max

  union all
  -- 3. Pesée hebdomadaire de portée manquée
  select 'pesee_manquee', 'attention', 'portee', pa.id,
         format('Portée %s (%s jours) : pas de pesée depuis le %s', pa.code, pa.age,
                lepus.jj_mm_aaaa(coalesce(pa.derniere_pesee, pa.date_naissance)))
  from portee_active pa, p
  where pa.effectif > 0 and pa.age < p.sevrage
    and p_date > coalesce(pa.derniere_pesee, pa.date_naissance) + p.intervalle_pesee + p.relance

  union all
  -- 4. Sevrage non enregistré à l'âge prévu
  select 'sevrage_retard', 'attention', 'portee', pa.id,
         format('Portée %s : %s lapereaux de %s jours encore sous la mère (sevrage prévu à %s jours). Enregistrez le sevrage vers un lot.',
                pa.code, pa.effectif, pa.age, p.sevrage)
  from portee_active pa, p
  where pa.effectif > 0 and pa.age > p.sevrage + p.relance

  union all
  -- 5. Stock sous le seuil ou couverture insuffisante
  select 'stock_bas', case when v.quantite <= 0 then 'critique' else 'attention' end, 'produit', v.produit_id,
         format('Stock de « %s » : %s %s (seuil %s)%s', v.nom, trim_scale(v.quantite), v.unite_stock, trim_scale(v.seuil_min),
                case when v.jours_restants is not null then format(', environ %s jour(s) de consommation', v.jours_restants) else '' end)
  from public.v_stock v
  join public.produits pr on pr.id = v.produit_id and pr.actif
  where v.ferme_id = p_ferme_id
    and (v.quantite < v.seuil_min or (v.jours_stock_min is not null and v.jours_restants < v.jours_stock_min))

  union all
  -- 6. Péremption proche ou dépassée (lots encore en stock)
  select 'peremption', case when sl.date_peremption < p_date then 'critique' else 'attention' end,
         'lot_fabrication', sl.lot_fabrication_id,
         case when sl.date_peremption < p_date
              then format('« %s », lot %s : périmé depuis le %s (%s %s en stock). Enregistrez la perte.',
                          pr.nom, sl.numero_lot, lepus.jj_mm_aaaa(sl.date_peremption), trim_scale(sl.quantite), pr.unite_stock)
              else format('« %s », lot %s : périme le %s (%s %s en stock)',
                          pr.nom, sl.numero_lot, lepus.jj_mm_aaaa(sl.date_peremption), trim_scale(sl.quantite), pr.unite_stock) end
  from public.v_stock_lots sl
  join public.produits pr on pr.id = sl.produit_id
  cross join p
  where sl.ferme_id = p_ferme_id and sl.quantite > 0 and sl.date_peremption is not null
    and sl.date_peremption <= p_date + p.peremption

  union all
  -- 7. Rappel de soin à venir ou dépassé
  select 'rappel_soin', case when i.date_rappel < p_date then 'attention' else 'info' end, 'intervention', i.id,
         format('Rappel « %s » pour %s : %s le %s', coalesce(pr.nom, tv.libelle, i.type_code),
                coalesce(lepus.libelle_sujet(case when i.animal_id is not null then 'animal'
                                                  when i.portee_id is not null then 'portee'
                                                  when i.lot_id is not null then 'lot' end,
                                             coalesce(i.animal_id, i.portee_id, i.lot_id)), 'la ferme'),
                case when i.date_rappel < p_date then 'en retard depuis' else 'prévu' end, lepus.jj_mm_aaaa(i.date_rappel))
  from public.interventions_sanitaires i
  left join public.produits pr on pr.id = i.produit_id
  left join public.listes_valeurs tv on tv.liste = 'type_intervention' and tv.code = i.type_code and tv.organisation_id is null
  cross join p
  where i.ferme_id = p_ferme_id and i.annule_le is null and i.date_rappel is not null and not i.rappel_fait
    and i.date_rappel - p.rappel <= p_date

  union all
  -- 8. Délai d'attente en cours (vente pour la consommation interdite)
  select 'delai_attente', 'info', x.sujet_type, x.sujet_id,
         format('%s : vente pour la consommation interdite jusqu''au %s (traitement)',
                initcap(lepus.libelle_sujet(x.sujet_type, x.sujet_id)), lepus.jj_mm_aaaa(x.fin))
  from (
    select case when i.animal_id is not null then 'animal' when i.portee_id is not null then 'portee' else 'lot' end as sujet_type,
           coalesce(i.animal_id, i.portee_id, i.lot_id) as sujet_id, max(i.fin_delai_attente) as fin
    from public.interventions_sanitaires i
    where i.ferme_id = p_ferme_id and i.annule_le is null and i.fin_delai_attente >= p_date
      and coalesce(i.animal_id, i.portee_id, i.lot_id) is not null
    group by 1, 2
  ) x

  union all
  -- 9. Croissance sous la courbe (dernière pesée récente, tolérance paramétrée)
  select 'croissance_faible', 'attention', c.sujet_type, c.sujet_id,
         format('%s : %s kg en moyenne à %s jours, %s kg attendus (−%s %%)',
                initcap(lepus.libelle_sujet(c.sujet_type, c.sujet_id)), trim_scale(c.poids_moyen_kg), c.age,
                trim_scale(c.attendu), round((1 - c.poids_moyen_kg / c.attendu) * 100))
  from croissance c, p
  where c.attendu is not null and c.poids_moyen_kg < c.attendu * (1 - p.tolerance)

  union all
  -- 10. Action corrective d'investigation en retard
  select 'action_corrective_retard', 'attention', 'action_corrective', ac.id,
         format('Action corrective en retard depuis le %s : %s (investigation %s)',
                lepus.jj_mm_aaaa(ac.echeance), ac.description, im.code)
  from public.actions_correctives ac
  join public.investigations_mortalite im on im.id = ac.investigation_id
  where ac.ferme_id = p_ferme_id and ac.annule_le is null and ac.statut in ('a_faire', 'en_cours')
    and ac.echeance < p_date
$$;

-- ---------------------------------------------------------------------
-- Contrôle quotidien d'une ferme
-- ---------------------------------------------------------------------
create or replace function lepus.controle_quotidien(p_ferme_id uuid, p_date date default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_date date := coalesce(p_date, (select (now() at time zone fuseau_horaire)::date from public.fermes where id = p_ferme_id));
  v_types constant text[] := array['retard_palpation','retard_mise_bas','pesee_manquee','sevrage_retard','stock_bas',
                                   'peremption','rappel_soin','delai_attente','croissance_faible','action_corrective_retard'];
  v_s record; v_a record; v_cles text[] := '{}';
  v_nouvelles int := 0; v_maj int := 0; v_resolues int := 0; v_taches_avant int; v_taches int;
  v_palpation int; v_gestation int; v_fenetre int; v_sevrage int; v_intervalle int; r record; v_sem int;
begin
  if v_date is null then perform lepus.erreur('FERME_INTROUVABLE', 'ferme introuvable'); end if;

  -- 1. Alertes d'état : créer, mettre à jour, résoudre
  for v_s in select * from lepus.situations_alerte(p_ferme_id, v_date) loop
    v_cles := v_cles || (v_s.type || '|' || coalesce(v_s.objet_type, '') || '|' || coalesce(v_s.objet_id::text, ''));
    select id, message, gravite into v_a
    from public.alertes
    where ferme_id = p_ferme_id and type = v_s.type and statut in ('active', 'vue')
      and objet_type is not distinct from v_s.objet_type and objet_id is not distinct from v_s.objet_id
    order by cree_le desc limit 1;
    if v_a.id is null then
      insert into public.alertes (ferme_id, type, gravite, objet_type, objet_id, message)
      values (p_ferme_id, v_s.type, v_s.gravite, v_s.objet_type, v_s.objet_id, v_s.message);
      v_nouvelles := v_nouvelles + 1;
    elsif (v_a.message, v_a.gravite) is distinct from (v_s.message, v_s.gravite) then
      -- Une alerte qui s'aggrave redevient « active » pour être revue
      update public.alertes
      set message = v_s.message, gravite = v_s.gravite,
          statut = case when v_s.gravite <> v_a.gravite then 'active' else statut end
      where id = v_a.id;
      v_maj := v_maj + 1;
    end if;
  end loop;

  update public.alertes a
  set statut = 'resolue', resolue_le = now(), resolue_par = null
  where a.ferme_id = p_ferme_id and a.statut in ('active', 'vue') and a.type = any (v_types)
    and not ((a.type || '|' || coalesce(a.objet_type, '') || '|' || coalesce(a.objet_id::text, '')) = any (v_cles));
  get diagnostics v_resolues = row_count;

  -- 2. Tâches manquantes de l'animalier (y compris pour les données reprises)
  select count(*) into v_taches_avant from public.taches where ferme_id = p_ferme_id;
  v_palpation  := coalesce(public.f_parametre(p_ferme_id, 'delai_palpation'), 12)::int;
  v_gestation  := coalesce(public.f_parametre(p_ferme_id, 'duree_gestation'), 31)::int;
  v_fenetre    := coalesce(public.f_parametre(p_ferme_id, 'fenetre_mise_bas_max'), 35)::int;
  v_sevrage    := coalesce(public.f_parametre(p_ferme_id, 'age_sevrage'), 30)::int;
  v_intervalle := coalesce(public.f_parametre(p_ferme_id, 'intervalle_pesee_portee'), 7)::int;

  for r in
    select distinct on (s.femelle_id) s.id, s.date_saillie, s.resultat_palpation, a.code
    from public.saillies s join public.animaux a on a.id = s.femelle_id
    where s.ferme_id = p_ferme_id and s.annule_le is null and a.statut = 'actif' and a.annule_le is null
      and s.date_saillie <= v_date
    order by s.femelle_id, s.date_saillie desc, s.cree_le desc
  loop
    continue when r.resultat_palpation = 'negative'
               or v_date > r.date_saillie + v_fenetre
               or exists (select 1 from public.portees po where po.saillie_id = r.id and po.annule_le is null);
    if r.resultat_palpation is null
       and not exists (select 1 from public.taches t where t.objet_id = r.id and t.type = 'palpation' and t.statut <> 'annulee') then
      perform lepus.creer_tache(p_ferme_id, 'Palpation de ' || r.code, 'palpation', r.date_saillie + v_palpation, 'saillie', r.id);
    elsif r.resultat_palpation in ('positive', 'douteuse')
       and not exists (select 1 from public.taches t where t.objet_id = r.id and t.type = 'mise_bas' and t.statut <> 'annulee') then
      perform lepus.creer_tache(p_ferme_id, 'Mise bas attendue de ' || r.code || ' (préparer la boîte à nid)',
                                'mise_bas', r.date_saillie + v_gestation, 'saillie', r.id);
    end if;
  end loop;

  for r in
    select po.id, po.code, po.date_naissance from public.portees po
    where po.ferme_id = p_ferme_id and po.annule_le is null and po.statut = 'allaitement'
      and lepus.effectif('portee', po.id, v_date) > 0
  loop
    if not exists (select 1 from public.taches t where t.objet_id = r.id and t.type = 'sevrage' and t.statut <> 'annulee') then
      perform lepus.creer_tache(p_ferme_id, 'Sevrage de la portée ' || r.code, 'sevrage', r.date_naissance + v_sevrage, 'portee', r.id);
    end if;
    -- Pesées hebdomadaires à venir seulement (le passé est couvert par l'alerte « pesée manquée »)
    v_sem := v_intervalle;
    while v_sem < v_sevrage loop
      if r.date_naissance + v_sem >= v_date then
        perform lepus.creer_tache(p_ferme_id, format('Pesée de la portée %s (J+%s)', r.code, v_sem),
                                  'pesee', r.date_naissance + v_sem, 'portee', r.id);
      end if;
      v_sem := v_sem + v_intervalle;
    end loop;
  end loop;
  select count(*) - v_taches_avant into v_taches from public.taches where ferme_id = p_ferme_id;

  return jsonb_build_object('ferme_id', p_ferme_id, 'date', v_date, 'alertes_nouvelles', v_nouvelles,
                            'alertes_mises_a_jour', v_maj, 'alertes_resolues', v_resolues, 'taches_creees', v_taches);
end;
$$;

-- Toutes les fermes actives (appelé chaque matin par pg_cron).
-- Une ferme en erreur n'empêche pas le contrôle des autres.
create or replace function lepus.controle_quotidien_toutes_fermes()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare f record; v_res jsonb := '[]';
begin
  for f in select id, nom from public.fermes where actif and annule_le is null order by nom loop
    begin
      v_res := v_res || lepus.controle_quotidien(f.id);
    exception when others then
      raise warning 'Contrôle quotidien de « % » en erreur : %', f.nom, sqlerrm;
      v_res := v_res || jsonb_build_object('ferme_id', f.id, 'erreur', sqlerrm);
    end;
  end loop;
  return v_res;
end;
$$;

-- ---------------------------------------------------------------------
-- Actualisation à la demande depuis l'application (tout membre de la ferme)
-- ---------------------------------------------------------------------
create or replace function public.rpc_actualiser_alertes(p_ferme_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform lepus.exiger_role(p_ferme_id, array['proprietaire','administrateur','responsable_elevage','animalier',
                                              'agent_sante','comptable','consultation']);
  return lepus.controle_quotidien(p_ferme_id);
end;
$$;

-- ---------------------------------------------------------------------
-- Liste de travail de l'animalier : tâches à faire, en retard d'abord
-- ---------------------------------------------------------------------
create view public.v_taches_a_faire
with (security_invoker = true) as
select t.ferme_id, t.id as tache_id, t.titre, t.type, t.echeance,
       greatest(current_date - t.echeance, 0) as jours_de_retard,
       case when t.echeance < current_date then 'en_retard'
            when t.echeance = current_date then 'aujourd_hui'
            else 'a_venir' end as urgence,
       t.objet_type, t.objet_id, t.assigne_a,
       pe.prenom || ' ' || pe.nom as assigne_nom
from public.taches t
left join public.personnel pe on pe.id = t.assigne_a
where t.statut = 'a_faire' and t.annule_le is null;

grant select on public.v_taches_a_faire to authenticated;

-- ---------------------------------------------------------------------
-- Droits : seule la fonction RPC est appelable par l'application
-- ---------------------------------------------------------------------
revoke execute on function lepus.poids_attendu(uuid, uuid, integer),
                           lepus.situations_alerte(uuid, date),
                           lepus.controle_quotidien(uuid, date),
                           lepus.controle_quotidien_toutes_fermes()
  from public, anon, authenticated;
revoke execute on function public.rpc_actualiser_alertes(uuid) from public, anon;
grant execute on function public.rpc_actualiser_alertes(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- Planification : tous les jours à 05:00 UTC = 06:00 au Bénin.
-- pg_cron est fourni par Supabase ; ailleurs, la planification est ignorée.
-- ---------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron with schema pg_catalog;
    if exists (select 1 from cron.job where jobname = 'lepus-controle-quotidien') then
      perform cron.unschedule('lepus-controle-quotidien');
    end if;
    perform cron.schedule('lepus-controle-quotidien', '0 5 * * *',
                          'select lepus.controle_quotidien_toutes_fermes()');
  else
    raise notice 'pg_cron indisponible : contrôle quotidien non planifié (appeler lepus.controle_quotidien_toutes_fermes())';
  end if;
end;
$$;
