-- =====================================================================
-- LEPUS 2 — Reprise de l'historique Google Sheets (phase 2, étape 4)
-- Fichier 40 : CONTRÔLE DE LA REPRISE (lecture seule)
--
-- Partie A : rapprochements chiffrés. Chaque total LEPUS est recalculé
--            depuis les données brutes de Sheets ; un écart arrête le script.
-- Partie B : points à vérifier (rien n'est bloquant) : ce que Sheets ne
--            disait pas, ou disait de façon incohérente.
-- Tout se passe dans une transaction annulée : aucune trace.
-- =====================================================================
\set ON_ERROR_STOP on
\pset footer off
begin;

create or replace function pg_temp.verifier(p_ok boolean, p_libelle text) returns void
language plpgsql as $$
begin
  if not coalesce(p_ok, false) then raise exception 'ÉCHEC : %', p_libelle; end if;
  raise notice 'OK  %', p_libelle;
end $$;

create temp table ctx as
select r.ferme_id, f.organisation_id
from import.reprises r join public.fermes f on f.id = r.ferme_id
order by r.id desc limit 1;

\o /dev/null
select pg_temp.verifier((select count(*) from ctx) = 1, 'Une reprise a bien été faite');
\o

\echo
\echo '=== A. RAPPROCHEMENTS AVEC SHEETS (une ligne « OK » par contrôle) ==='
\o /dev/null

-- Reproducteurs
select pg_temp.verifier(
  (select count(*) from public.animaux a join ctx using (ferme_id) where a.ancien_id is not null)
  = (select count(*) from import.v1_04_reproducteurs where id_animal is not null),
  'Reproducteurs : un lapin LEPUS par ligne de 04_Reproducteurs');
select pg_temp.verifier(
  (select males_reproducteurs from public.v_effectifs_ferme join ctx using (ferme_id))
  = (select count(*) from import.v1_04_reproducteurs where sexe = 'Mâle' and statut = 'Reproducteur actif'),
  'Mâles reproducteurs actifs = Sheets');
select pg_temp.verifier(
  (select femelles_reproductrices from public.v_effectifs_ferme join ctx using (ferme_id))
  = (select count(*) from import.v1_04_reproducteurs where sexe = 'Femelle' and statut = 'Reproducteur actif'),
  'Femelles reproductrices actives = Sheets');
select pg_temp.verifier(
  (select count(*) from public.mouvements_effectif m join ctx using (ferme_id)
   where m.dest_animal_id is not null and m.annule_le is null)
  = (select count(*) from public.animaux a join ctx using (ferme_id)),
  'Chaque reproducteur a son entrée au registre des effectifs');

-- Saillies et mises bas
select pg_temp.verifier(
  (select count(*) from public.saillies s join ctx using (ferme_id))
  = (select count(*) from import.v1_05_reproduction where id_saillie is not null),
  'Saillies : toutes les lignes de 05_Reproduction reprises (doublons compris, annulés)');
select pg_temp.verifier(
  (select count(*) from public.portees p join ctx using (ferme_id))
  = (select count(*) from import.v1_05_reproduction where date_misebas_reelle is not null),
  'Portées : une par mise bas réelle');
select pg_temp.verifier(
  (select sum(nes_vivants) from public.portees p join ctx using (ferme_id))
  = (select sum(coalesce(nb_nes_vivants::int, 0)) from import.v1_05_reproduction where date_misebas_reelle is not null),
  'Nés vivants = Sheets');
select pg_temp.verifier(
  (select sum(nes_morts) from public.portees p join ctx using (ferme_id))
  = (select sum(coalesce(nb_nes_morts::int, 0)) from import.v1_05_reproduction where date_misebas_reelle is not null),
  'Morts-nés = Sheets');
select pg_temp.verifier(
  (select sum(entrees_naissance) from public.v_effectif_portee join ctx using (ferme_id))
  = (select sum(nes_vivants) from public.portees p join ctx using (ferme_id)),
  'Registre des effectifs : naissances = nés vivants');

-- Lots
select pg_temp.verifier(
  (select count(*) from public.lots l join ctx using (ferme_id))
  = (select count(*) from import.v1_07_lots_engraissement where id_lot is not null),
  'Lots d''engraissement = Sheets');
select pg_temp.verifier(
  (select sum(entrees) from public.v_effectif_lot join ctx using (ferme_id))
  = (select sum(effectif_initial::int) from import.v1_07_lots_engraissement where id_lot is not null),
  'Effectif initial des lots = Sheets');
select pg_temp.verifier(
  (select sum(morts) from public.v_effectif_lot join ctx using (ferme_id))
  = (select coalesce(sum(quantite::int), 0) from import.v1_09_mortalites where type_sujet = 'Lot engraissement'),
  'Morts en lot = 09_Mortalites');
select pg_temp.verifier(
  (select lapins_engraissement from public.v_effectifs_ferme join ctx using (ferme_id))
  = (select sum(effectif_initial::int) from import.v1_07_lots_engraissement where id_lot is not null)
    - (select coalesce(sum(quantite::int), 0) from import.v1_09_mortalites where type_sujet = 'Lot engraissement'),
  'Lapins en engraissement = entrées − morts');

-- Effectifs jamais négatifs
select pg_temp.verifier(
  not exists (select 1 from public.v_mouvements_effectif_signes s join ctx using (ferme_id)
              group by s.sujet_type, s.sujet_id having sum(s.delta) < 0),
  'Aucun groupe (portée, lot) avec un effectif négatif');

-- Contrôles et pesées
select pg_temp.verifier(
  (select count(*) from public.controles_portees c join ctx using (ferme_id))
  = (select count(*) from import.v1_06a_suivi_portees where id_suivi is not null),
  'Contrôles de portée : un par ligne de 06a_Suivi_Portees');
select pg_temp.verifier(
  (select count(*) from public.pesees p join ctx using (ferme_id))
  = (select count(*) from import.v1_06a_suivi_portees where poids_total_kg::numeric > 0 and nb_vivants_controle::int > 0)
    + (select count(*) from import.v1_06_croissance where poids_kg::numeric > 0),
  'Pesées : portées (06a) + reproducteurs (06)');

-- Dépenses
select pg_temp.verifier(
  (select count(*) from public.depense_lignes d join ctx using (ferme_id) where d.paiement_salaire_id is null)
  = (select count(*) from import.v1_10_depenses where id_depense is not null),
  'Dépenses : une ligne par ligne de 10_Depenses');
select pg_temp.verifier(
  (select sum(montant) from public.depense_lignes d join ctx using (ferme_id) where d.paiement_salaire_id is null)
  = (select sum(d.montant::numeric) + sum(coalesce(c.montant_retenu - d.montant::numeric, 0))
     from import.v1_10_depenses d left join import.correspondance_depenses c using (id_depense)
     where d.id_depense is not null),
  'Total des dépenses = Sheets + corrections décidées (question 7)');

-- Stocks
select pg_temp.verifier(
  (select count(*) from public.mouvements_stock m join ctx using (ferme_id))
  = (select count(*) from import.v1_12_stocks_mouvements where id_mouvement is not null),
  'Mouvements de stock : un par ligne de 12_Stocks_Mouvements');
select pg_temp.verifier(
  not exists (
    select 1
    from (select coalesce(cp.produit_code, import.decision('q8_produit_mvt_114')) as code,
                 sum(case when m.type_mouvement = 'Entrée' then 1 else -1 end * m.quantite::numeric) as qte
          from import.v1_12_stocks_mouvements m
          left join import.correspondance_produits cp on cp.libelle_sheets = m.produit
          group by 1) s
    join public.produits p on p.ancien_id = s.code
    join ctx on ctx.ferme_id = p.ferme_id
    join public.v_stock v on v.produit_id = p.id
    where v.quantite <> s.qte),
  'Stock final de chaque produit = somme des mouvements Sheets');

-- Paie
select pg_temp.verifier(
  not exists (select 1 from import.v1_20_paie pa
              left join public.bulletins_paie b on b.ancien_id = pa.id_paie
              where pa.id_paie is not null and (b.id is null or b.net_a_payer <> pa.net_a_payer_auto::numeric)),
  'Bulletins de paie : net à payer = Sheets');
select pg_temp.verifier(
  (select coalesce(sum(montant), 0) from public.paiements_salaire p join ctx using (ferme_id))
  = (select coalesce(sum(net_a_payer_auto::numeric), 0) from import.v1_20_paie where statut = 'Payé'),
  'Salaires payés = Sheets');

-- Traçabilité
select pg_temp.verifier(
  not exists (select 1 from public.animaux a join ctx using (ferme_id) where a.ancien_id is null or a.observations not like 'Reprise Sheets%')
  and not exists (select 1 from public.saillies s join ctx using (ferme_id) where s.ancien_id is null)
  and not exists (select 1 from public.depenses d join ctx using (ferme_id) where d.ancien_id is null)
  and not exists (select 1 from public.mouvements_stock m join ctx using (ferme_id) where m.ancien_id is null),
  'Chaque donnée reprise porte son identifiant Sheets');
select pg_temp.verifier(
  (select count(*) from public.journal_audit j join ctx using (ferme_id) where j.action = 'insert') > 0,
  'La reprise est inscrite au journal d''audit');

\o
\echo
\echo '=== B. POINTS À VÉRIFIER (rien de bloquant) ==='

\echo
\echo '--- B1. Effectifs : Sheets (14_Effectifs) comparé à LEPUS ---'
select x.indicateur, x.sheets, x.lepus, x.explication
from ctx
join public.v_effectifs_ferme v using (ferme_id)
cross join import.v1_14_effectifs e
cross join lateral (values
  (1, 'Mâles reproducteurs', e.males_reproducteurs_actifs::int, v.males_reproducteurs, ''),
  (2, 'Femelles reproductrices', e.femelles_reproductrices_actives::int, v.femelles_reproductrices, ''),
  (3, 'Femelles gestantes', e.femelles_gestantes::int, v.femelles_gestantes,
      'LEPUS déduit le statut des saillies et des portées ; une femelle qui allaite compte comme allaitante'),
  (4, 'Femelles allaitantes', e.femelles_allaitantes::int, v.femelles_allaitantes,
      'Sheets ne compte que le statut saisi à la main ; LEPUS compte les femelles ayant une portée non sevrée'),
  (5, 'Femelles vides ou saillies', e.femelles_vides::int, v.femelles_vides_ou_saillies, ''),
  (6, 'Lapereaux sous la mère', e.lapereaux_sous_meres::int, v.lapereaux_sous_mere,
      'Sheets « oublie » les portées de plus de 30 jours ; aucun sevrage saisi pour elles (question 3)'),
  (7, 'Lapins en engraissement', e.lapereaux_engraissement::int, v.lapins_engraissement,
      'MORT-001 (2 morts) n''était pas déduit dans Sheets (lot « 004 » inexistant)'),
  (8, 'Effectif total', e.effectif_total_general::int, v.effectif_total, 'Somme des lignes ci-dessus')
) as x(ordre, indicateur, sheets, lepus, explication)
order by x.ordre;

\echo
\echo '--- B2. Portées de plus de l''âge de sevrage encore sous la mère (aucun sevrage saisi) ---'
select ep.code as portee, to_char(ep.date_naissance, 'DD/MM/YYYY') as nee_le, ep.age_jours, ep.effectif as lapereaux
from public.v_effectif_portee ep join ctx using (ferme_id)
where ep.statut = 'allaitement'
  and ep.age_jours > coalesce(public.f_parametre(ctx.ferme_id, 'age_sevrage'), 30)
order by ep.date_naissance, ep.code;
select count(*) as portees, sum(ep.effectif) as lapereaux_a_localiser
from public.v_effectif_portee ep join ctx using (ferme_id)
where ep.statut = 'allaitement'
  and ep.age_jours > coalesce(public.f_parametre(ctx.ferme_id, 'age_sevrage'), 30);

\echo
\echo '--- B3. Saillies positives sans mise bas, au-delà de la fenêtre (échec ou mise bas non saisie) ---'
select s.ancien_id as saillie, a.code as femelle, to_char(s.date_saillie, 'DD/MM/YYYY') as saillie_le,
       current_date - s.date_saillie as jours
from public.v_saillies v
join public.saillies s on s.id = v.saillie_id
join public.animaux a on a.id = s.femelle_id
join ctx on ctx.ferme_id = s.ferme_id
where v.issue = 'echec' and s.resultat_palpation = 'positive'
order by s.date_saillie;

\echo
\echo '--- B4. Saillies annulées comme doublons (question 11) ---'
select s.ancien_id as saillie, s.motif_annulation
from public.saillies s join ctx using (ferme_id) where s.annule_le is not null;

\echo
\echo '--- B5. Saillies de femelles plus jeunes que l''âge minimal (paramètre age_min_saillie_femelle) ---'
select s.ancien_id as saillie, a.code as femelle, to_char(a.date_naissance, 'DD/MM/YYYY') as nee_le,
       s.date_saillie - a.date_naissance as age_jours, a.date_naissance_estimee as naissance_estimee
from public.saillies s
join public.animaux a on a.id = s.femelle_id
join ctx on ctx.ferme_id = s.ferme_id
where s.annule_le is null
  and s.date_saillie - a.date_naissance < coalesce(public.f_parametre(ctx.ferme_id, 'age_min_saillie_femelle'), 150)
order by age_jours;

\echo
\echo '--- B6. Mises bas hors de la fenêtre de gestation (dérogation posée, question 6) ---'
select p.code as portee, s.ancien_id as saillie, p.date_naissance - s.date_saillie as jours_de_gestation
from public.portees p join public.saillies s on s.id = p.saillie_id join ctx on ctx.ferme_id = p.ferme_id
where p.motif_derogation is not null;

\echo
\echo '--- B7. Reproducteurs : données estimées ou non reliées ---'
select
  count(*) filter (where date_naissance_estimee) as naissance_estimee_q4,
  count(*) filter (where observations like '%Date d''entrée inconnue%') as entree_inconnue,
  count(*) filter (where observations like '%(non relié)%') as pere_non_relie_q5,
  count(*) filter (where observations like '%(non reliée)%') as mere_non_reliee_q5,
  count(*) filter (where origine = 'ne_ferme' and portee_origine_id is null) as nes_ferme_sans_portee
from public.animaux a join ctx using (ferme_id);

\echo
\echo '--- B8. Stock : entrées sans achat correspondant ---'
select m.ancien_id as mouvement, to_char(m.date_mouvement, 'DD/MM/YYYY') as date, p.nom as produit, m.quantite,
       m.cout_unitaire as cout_estime
from public.mouvements_stock m join public.produits p on p.id = m.produit_id join ctx on ctx.ferme_id = m.ferme_id
where m.type = 'entree' and m.depense_ligne_id is null
order by m.date_mouvement;

\echo
\echo '--- B9. Stock : achats de granulés sans entrée en stock (depuis le début du suivi de stock) ---'
select d.ancien_id as depense, to_char(dp.date_depense, 'DD/MM/YYYY') as date, p.nom as produit,
       d.quantite, d.unite, d.montant
from public.depense_lignes d
join public.depenses dp on dp.id = d.depense_id
join public.produits p on p.id = d.produit_id
join ctx on ctx.ferme_id = d.ferme_id
where not exists (select 1 from public.mouvements_stock m where m.depense_ligne_id = d.id)
  and dp.date_depense >= (select min(date_mouvement) from public.mouvements_stock m2 where m2.ferme_id = ctx.ferme_id)
order by dp.date_depense;

\echo
\echo '--- B10. Stock : périodes où le stock calculé est négatif (sorties saisies avant les entrées) ---'
with jour as (
  select m.produit_id, m.date_mouvement,
         sum(case when m.type in ('entree','ajustement_plus') then m.quantite else -m.quantite end) as delta
  from public.mouvements_stock m join ctx using (ferme_id)
  where m.annule_le is null
  group by m.produit_id, m.date_mouvement
), cumul as (
  select produit_id, date_mouvement,
         sum(delta) over (partition by produit_id order by date_mouvement) as stock_fin_de_jour
  from jour
)
select p.nom as produit, to_char(min(c.date_mouvement), 'DD/MM/YYYY') as du, to_char(max(c.date_mouvement), 'DD/MM/YYYY') as au,
       min(c.stock_fin_de_jour) as stock_le_plus_bas
from cumul c join public.produits p on p.id = c.produit_id
where c.stock_fin_de_jour < 0
group by p.nom;

\echo
\echo '--- B11. Stock final : Sheets (13_Stocks_Actuel) comparé à LEPUS ---'
select ip.libelle_sheets as produit_sheets, sa.stock_actuel as sheets, v.quantite as lepus,
       case when sa.stock_actuel::numeric <> v.quantite
            then 'Sheets ignore MVT-114 (sortie sans produit, attribuée selon la question 8)' else '' end as explication
from import.produits ip
join public.produits p on p.ancien_id = ip.code
join ctx on ctx.ferme_id = p.ferme_id
join public.v_stock v on v.produit_id = p.id
left join import.v1_13_stocks_actuel sa on sa.produit = ip.libelle_sheets
order by ip.code;
select produit as non_repris, stock_actuel, observations
from import.v1_13_stocks_actuel
where produit not in (select libelle_sheets from import.produits);

\echo
\echo '--- B12. Dépenses à classer (catégorie « autres » faute d''indice) ou sans lien produit ---'
select c.id_depense, d.montant, d.type_produit_service, d.observations, c.regle
from import.correspondance_depenses c join import.v1_10_depenses d using (id_depense)
where c.regle like '%à vérifier%' or c.regle like '%ambigu%'
order by c.id_depense;

\echo
\echo '--- B13. Dépenses par catégorie LEPUS ---'
select d.categorie_code, d.nature, count(*) as lignes, sum(d.montant) as total_fcfa
from public.depense_lignes d join ctx using (ferme_id)
group by rollup ((d.categorie_code, d.nature))
order by d.categorie_code nulls last;

\echo
\echo '--- B14. Contrôles de portée avec un écart de comptage ---'
select p.code as portee, to_char(c.date_controle, 'DD/MM/YYYY') as date, c.vivants_comptes, c.ecart_effectif
from public.controles_portees c join public.portees p on p.id = c.portee_id join ctx on ctx.ferme_id = c.ferme_id
where c.ecart_effectif <> 0;

rollback;
