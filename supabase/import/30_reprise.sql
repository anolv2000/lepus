-- =====================================================================
-- LEPUS 2 — Reprise de l'historique Google Sheets (phase 2, étape 4)
-- Fichier 30 : TRANSFORMATION vers les tables de l'application
--
-- Prérequis : 10_donnees_sheets.sql (données brutes) et 20_decisions.sql.
-- Tout s'exécute en UNE transaction : à la moindre incohérence, rien n'est
-- écrit. Rien n'est jamais supprimé ; chaque ligne reprise porte l'identifiant
-- Sheets dans « ancien_id » et la mention « Reprise Sheets » dans ses observations.
--
-- La reprise passe par les mêmes contrôles que l'application (déclencheurs,
-- contraintes) mais ne crée ni tâches ni alertes pour le passé.
-- =====================================================================
\set ON_ERROR_STOP on
begin;

-- ---------------------------------------------------------------------
-- 0. Organisation, ferme, contrôle « pas deux fois »
-- ---------------------------------------------------------------------
insert into public.organisations (nom)
select import.decision('ferme_organisation')
where not exists (select 1 from public.organisations where nom = import.decision('ferme_organisation'));

insert into public.fermes (organisation_id, nom, localite)
select o.id, import.decision('ferme_nom'), import.decision('ferme_localite')
from public.organisations o
where o.nom = import.decision('ferme_organisation')
on conflict (organisation_id, nom) do nothing;

create temp table ctx on commit drop as
select f.id as ferme_id, f.organisation_id, import.decision('date_reprise')::date as date_reprise
from public.fermes f join public.organisations o on o.id = f.organisation_id
where o.nom = import.decision('ferme_organisation') and f.nom = import.decision('ferme_nom');

do $$
begin
  if (select count(*) from ctx) <> 1 then
    raise exception 'REPRISE: ferme introuvable ou en double';
  end if;
  if exists (select 1 from public.animaux a join ctx on a.ferme_id = ctx.ferme_id where a.ancien_id is not null) then
    raise exception 'REPRISE_DEJA_FAITE: cette ferme contient déjà des données reprises de Sheets. '
      'La reprise se lance une seule fois, sur une base vide (supabase db reset).';
  end if;
end $$;

-- Le propriétaire, s'il a déjà un compte LEPUS (profil créé à partir du compte au besoin)
insert into public.profils (id, nom, prenom, telephone, email)
select u.id,
       coalesce(nullif(btrim(u.raw_user_meta_data ->> 'nom'), ''), 'À compléter'),
       coalesce(nullif(btrim(u.raw_user_meta_data ->> 'prenom'), ''), 'À compléter'),
       nullif(btrim(u.raw_user_meta_data ->> 'telephone'), ''),
       lower(u.email)
from auth.users u
where lower(u.email) = lower(import.decision('email_proprietaire'))
on conflict (id) do nothing;

insert into public.membres_ferme (ferme_id, profil_id, role)
select ctx.ferme_id, p.id, 'proprietaire'
from ctx join public.profils p on lower(p.email) = lower(import.decision('email_proprietaire'))
on conflict (ferme_id, profil_id) do nothing;

-- Raccourcis de lecture des correspondances
create temp table liste on commit drop as select * from import.correspondance_listes;

-- ---------------------------------------------------------------------
-- 1. Couleurs de boucle de la ferme
-- ---------------------------------------------------------------------
insert into public.couleurs_boucle (ferme_id, nom, couleur_affichage, race_id, observations)
select ctx.ferme_id, c.couleur, c.couleur_affichage, r.id, 'Reprise Sheets (onglet 01_Listes_Parametres)'
from ctx cross join import.correspondance_couleurs c
join public.races r on r.code = c.race_code and r.organisation_id is null;

-- ---------------------------------------------------------------------
-- 2. Fournisseurs (tiers) : noms distincts des onglets 04 et 10
-- ---------------------------------------------------------------------
insert into public.tiers (organisation_id, nom, est_fournisseur, observations)
select ctx.organisation_id, min(s.nom), true, 'Reprise Sheets'
from ctx cross join (
  select btrim(fournisseur) as nom from import.v1_10_depenses where fournisseur is not null
  union all
  select btrim(fournisseur_origine) from import.v1_04_reproducteurs
  where fournisseur_origine is not null and lower(fournisseur_origine) not in ('né sur la ferme', 'née sur la ferme')
) s
group by ctx.organisation_id, lepus.normaliser(s.nom);

create temp table fournisseur on commit drop as
select lepus.normaliser(t.nom) as cle, t.id
from public.tiers t join ctx on t.organisation_id = ctx.organisation_id;

-- ---------------------------------------------------------------------
-- 3. Personnel (salaire de base = dernier bulletin de l'onglet 20_Paie)
-- ---------------------------------------------------------------------
insert into public.personnel (ferme_id, profil_id, nom, prenom, fonction_code, telephone, email, adresse,
                              type_contrat_code, date_debut, date_fin, salaire_base, observations, ancien_id)
select ctx.ferme_id, pr.id, p.nom, p.prenom,
       coalesce(lf.code, 'autre'), p.telephone, p.email, p.adresse,
       coalesce(lc.code, 'autre'), p.date_debut::date, p.date_fin::date,
       (select pa.salaire_base::numeric from import.v1_20_paie pa
        where pa.id_personnel = p.id_personnel and pa.id_paie is not null
        order by pa.periode_debut::date desc limit 1),
       concat_ws(' ', 'Reprise Sheets (03_Personnel, ligne ' || p._ligne || ').',
                 'Tâches : ' || p.taches_responsabilites || '.', p.observations),
       p.id_personnel
from ctx cross join import.v1_03_personnel p
left join liste lf on lf.liste = 'fonction' and lf.libelle = p.fonction
left join liste lc on lc.liste = 'type_contrat' and lc.libelle = p.type_contrat
left join public.profils pr on p.email is not null and lower(pr.email) = lower(p.email)
where p.id_personnel is not null;

-- ---------------------------------------------------------------------
-- 4. Reproducteurs
-- ---------------------------------------------------------------------
create temp table t_animal on commit drop as
with base as (
  select r.*, upper(replace(r.id_animal, ' ', '')) as code,
         r.date_naissance::date as date_sheets,
         ls.code as sexe_code, lo.code as origine,
         exists (select 1 from import.achats_date_estimee e where e.code_sheets = r.id_animal) as estimee
  from import.v1_04_reproducteurs r
  left join liste ls on ls.liste = 'sexe' and ls.libelle = r.sexe
  left join liste lo on lo.liste = 'source' and lo.libelle = r.source
  where r.id_animal is not null
),
activite as (  -- première date où l'animal apparaît dans Sheets (saillie ou pesée)
  select code, min(d) as premiere
  from (
    select upper(replace(id_femelle, ' ', '')) as code, date_saillie::date as d from import.v1_05_reproduction
    union all select upper(replace(id_male, ' ', '')), date_saillie::date from import.v1_05_reproduction
    union all select upper(replace(id_animal_ou_lot, ' ', '')), date_pesee::date from import.v1_06_croissance
  ) x group by code
)
select b.*, gen_random_uuid() as id,
       case when b.estimee
            then (b.date_sheets - make_interval(months => import.decision('q4_age_estime_mois')::int))::date
            else b.date_sheets end as date_naissance_retenue,
       case when b.origine = 'ne_ferme' then b.date_sheets
            when b.estimee then b.date_sheets
            else greatest(b.date_sheets, least(a.premiere, (select date_reprise from ctx))) end as date_entree,
       (b.origine = 'achete' and not b.estimee) as entree_inconnue,
       pp.code_lepus as pere_code, pm.code_lepus as mere_code,
       pp.confirme is not true and lower(coalesce(b.id_pere, 'inconnu')) not in ('inconnu', 'inconnue') as pere_non_relie,
       pm.confirme is not true and lower(coalesce(b.id_mere, 'inconnue')) not in ('inconnu', 'inconnue') as mere_non_reliee
from base b
left join activite a on a.code = b.code
left join import.correspondance_parents pp on pp.texte_sheets = upper(replace(b.id_pere, ' ', '')) and pp.confirme
left join import.correspondance_parents pm on pm.texte_sheets = upper(replace(b.id_mere, ' ', '')) and pm.confirme;

do $$
declare v text;
begin
  select string_agg(id_animal, ', ') into v from t_animal where sexe_code is null or origine is null;
  if v is not null then raise exception 'REPRISE: sexe ou source non reconnu pour %', v; end if;
  select string_agg(code, ', ') into v from (select code from t_animal group by code having count(*) > 1) d;
  if v is not null then raise exception 'REPRISE: numéro de lapin en double après normalisation : %', v; end if;
  select string_agg(t.id_animal, ', ') into v from t_animal t
  where not exists (select 1 from import.correspondance_couleurs c where c.couleur = t.couleur);
  if v is not null then raise exception 'REPRISE: couleur de boucle sans race pour %', v; end if;
end $$;

insert into public.animaux (id, ferme_id, code, couleur_boucle_id, sexe, race_id, date_naissance,
                            date_naissance_estimee, origine, fournisseur_id, date_entree, categorie, robe,
                            observations, ancien_id)
select t.id, ctx.ferme_id, t.code, cb.id, t.sexe_code, cb.race_id, t.date_naissance_retenue,
       t.estimee, t.origine,
       case when t.origine = 'achete' then f.id end,
       t.date_entree, 'reproducteur', t.robe_particularites,
       concat_ws(' ',
         'Reprise Sheets (04_Reproducteurs, ligne ' || t._ligne || ').',
         case when t.id_animal <> t.code then 'Numéro Sheets : « ' || t.id_animal || ' ».' end,
         case when t.observations is not null then 'Ancien numéro : ' || t.observations || '.' end,
         case when t.estimee then format('Date saisie dans Sheets (%s) = date d''achat ; naissance estimée %s mois plus tôt.',
                                         to_char(t.date_sheets, 'DD/MM/YYYY'), import.decision('q4_age_estime_mois')) end,
         case when t.entree_inconnue then 'Date d''entrée inconnue : première activité connue (saillie ou pesée).' end,
         case when t.pere_non_relie then 'Père noté « ' || t.id_pere || ' » dans Sheets (non relié).' end,
         case when t.mere_non_reliee then 'Mère notée « ' || t.id_mere || ' » dans Sheets (non reliée).' end,
         case when t.poids_actuel_kg is not null then 'Poids noté dans Sheets : ' || t.poids_actuel_kg || ' kg.' end),
       t.id_animal
from t_animal t
cross join ctx
join public.couleurs_boucle cb on cb.ferme_id = ctx.ferme_id and cb.nom = t.couleur
left join fournisseur f on f.cle = lepus.normaliser(t.fournisseur_origine);

-- Parents confirmés (question 5) : contrôlés par le déclencheur (sexe, âge)
update public.animaux a
set pere_id = (select a2.id from public.animaux a2 where a2.ferme_id = a.ferme_id and a2.code = t.pere_code),
    mere_id = (select a2.id from public.animaux a2 where a2.ferme_id = a.ferme_id and a2.code = t.mere_code)
from t_animal t
where a.id = t.id and (t.pere_code is not null or t.mere_code is not null);

-- Entrée de chaque reproducteur dans le registre des effectifs
insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, dest_animal_id, motif, observations)
select ctx.ferme_id, t.date_entree,
       case when t.origine = 'achete' then 'achat' else 'reprise_historique' end, 1, t.id,
       case when t.origine = 'ne_ferme' then 'Reproducteur né sur la ferme ; portée d''origine non saisie dans Sheets' end,
       'Reprise Sheets'
from t_animal t cross join ctx;

-- ---------------------------------------------------------------------
-- 5. Saillies (question 11 : doublons ; question 6 : saillies exclues)
-- ---------------------------------------------------------------------
create temp table t_saillie on commit drop as
select s.*, gen_random_uuid() as id,
       fe.id as femelle_id, ma.id as male_id,
       s.date_saillie::date as d_saillie,
       lr.code as resultat,
       s.date_misebas_reelle::date as d_mise_bas,
       first_value(s.id_saillie) over w as premiere_saisie,
       row_number() over w as rang
from import.v1_05_reproduction s
cross join ctx
left join public.animaux fe on fe.ferme_id = ctx.ferme_id and fe.code = upper(replace(s.id_femelle, ' ', ''))
left join public.animaux ma on ma.ferme_id = ctx.ferme_id and ma.code = upper(replace(s.id_male, ' ', ''))
left join liste lr on lr.liste = 'resultat_palpation' and lr.libelle = s.resultat_palpation
where s.id_saillie is not null
window w as (partition by upper(replace(s.id_femelle, ' ', '')), upper(replace(s.id_male, ' ', '')), s.date_saillie
             order by (s.date_misebas_reelle is null), s._ligne);

-- Décisions du 23/10/2026 : doublons supprimés (non repris), saillies exclues (question 6).
-- Leurs portées ne sont pas reprises non plus (une portée est toujours liée à sa saillie).
delete from t_saillie
where (rang > 1 and import.decision('q11_saillies_doublons') = 'supprimer')
   or id_saillie in (select e.id_saillie from import.saillies_exclues e);

do $$
declare v text;
begin
  select string_agg(id_saillie, ', ') into v from t_saillie where femelle_id is null or male_id is null;
  if v is not null then raise exception 'REPRISE: saillie avec un lapin inconnu : %', v; end if;
  select string_agg(id_saillie || ' (' || resultat_palpation || ')', ', ') into v from t_saillie
  where resultat is null and resultat_palpation is not null and resultat_palpation <> 'Non effectuée';
  if v is not null then raise exception 'REPRISE: résultat de palpation non reconnu : %', v; end if;
  select string_agg(id_saillie, ', ') into v from t_saillie where rang > 1 and d_mise_bas is not null;
  if v is not null then raise exception 'REPRISE: deux mises bas pour la même saillie : %', v; end if;
end $$;

insert into public.saillies (id, ferme_id, femelle_id, male_id, date_saillie, date_palpation, resultat_palpation,
                             annule_le, motif_annulation, observations, ancien_id)
select t.id, ctx.ferme_id, t.femelle_id, t.male_id, t.d_saillie,
       case when t.resultat is not null then t.date_palpation_prevue::date end,
       t.resultat,
       case when t.rang > 1 and import.decision('q11_saillies_doublons') = 'annuler' then now() end,
       case when t.rang > 1 and import.decision('q11_saillies_doublons') = 'annuler'
            then 'Doublon de ' || t.premiere_saisie || ' (même femelle, même mâle, même jour) — reprise Sheets' end,
       concat_ws(' ', 'Reprise Sheets (05_Reproduction, ligne ' || t._ligne || ', RecordID ' || t.recordid || ').',
                 case when t.resultat is not null then 'Date de palpation = date prévue dans Sheets.' end,
                 case when t.resultat_palpation = 'Non effectuée' then 'Palpation « Non effectuée » dans Sheets.' end,
                 nullif(t.observations, 'None')),
       t.id_saillie
from t_saillie t cross join ctx;

-- ---------------------------------------------------------------------
-- 6. Portées (mises bas réelles) et naissances
-- ---------------------------------------------------------------------
create temp table t_portee on commit drop as
select t.*, gen_random_uuid() as portee_id,
       coalesce(t.nb_nes_vivants::int, 0) as vivants,
       coalesce(t.nb_nes_morts::int, 0) as morts,
       a.code as code_mere,
       (t.d_mise_bas - t.d_saillie) as gestation
from t_saillie t join public.animaux a on a.id = t.femelle_id
where t.d_mise_bas is not null;

insert into public.portees (id, ferme_id, saillie_id, mere_id, code, date_naissance, nes_vivants, nes_morts,
                            statut, motif_derogation, observations, ancien_id)
select p.portee_id, ctx.ferme_id, p.id, p.femelle_id,
       'P-' || p.code_mere || '-' || to_char(p.d_mise_bas, 'YYMMDD')
         || repeat('b', (row_number() over (partition by p.code_mere, p.d_mise_bas order by p._ligne))::int - 1),
       p.d_mise_bas, p.vivants, p.morts,
       case when p.vivants = 0 then 'perdue' else 'allaitement' end,
       case when p.gestation not between coalesce(public.f_parametre(ctx.ferme_id, 'fenetre_mise_bas_min'), 28)
                                     and coalesce(public.f_parametre(ctx.ferme_id, 'fenetre_mise_bas_max'), 35)
            then import.decision('q6_motif_hors_fenetre') end,
       'Reprise Sheets : mise bas de ' || p.id_saillie || '.',
       p.recordid
from t_portee p cross join ctx;

insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, dest_portee_id, observations)
select ctx.ferme_id, p.d_mise_bas, 'naissance', p.vivants, p.portee_id, 'Reprise Sheets'
from t_portee p cross join ctx
where p.vivants > 0;

-- ---------------------------------------------------------------------
-- 7. Contrôles et pesées des portées (06a_Suivi_Portees)
--    Poids > 50 « kg » = grammes saisis en kilos : divisés par 1 000.
--    Enregistrés avant les sevrages : l'écart est calculé sur l'effectif
--    présent sous la mère le jour du contrôle.
-- ---------------------------------------------------------------------
create temp table t_controle on commit drop as
select c.*, p.portee_id, p.d_mise_bas, gen_random_uuid() as pesee_id,
       c.date_controle::date as d_controle,
       c.nb_vivants_controle::int as vivants,
       nullif(c.poids_total_kg, '')::numeric as poids_saisi,
       case when c.poids_total_kg::numeric > 50 then round(c.poids_total_kg::numeric / 1000, 3)
            else c.poids_total_kg::numeric end as poids_kg
from import.v1_06a_suivi_portees c
join t_portee p on p.recordid = c.id_suivi;

insert into public.pesees (id, ferme_id, portee_id, date_pesee, nb_individus, poids_total_kg, age_jours,
                           observations, ancien_id)
select c.pesee_id, ctx.ferme_id, c.portee_id, c.d_controle, c.vivants, c.poids_kg, c.d_controle - c.d_mise_bas,
       concat_ws(' ', 'Reprise Sheets (06a_Suivi_Portees, ligne ' || c._ligne || ').',
                 case when c.poids_saisi > 50 then 'Saisi ' || c.poids_total_kg || ' (grammes) : converti en kg.' end),
       c.recordid
from t_controle c cross join ctx
where c.poids_kg > 0 and c.vivants > 0;

insert into public.controles_portees (ferme_id, portee_id, date_controle, vivants_comptes, ecart_effectif, etat,
                                      pesee_id, observations, ancien_id)
select ctx.ferme_id, c.portee_id, c.d_controle, c.vivants,
       c.vivants - public.f_effectif('portee', c.portee_id, c.d_controle),
       coalesce(le.code, 'normal'),
       case when c.poids_kg > 0 and c.vivants > 0 then c.pesee_id end,
       concat_ws(' ', 'Reprise Sheets (06a_Suivi_Portees, ligne ' || c._ligne || ').',
                 'Stade : ' || c.stade || ' ; état : ' || c.etat_portee || '.', c.observations),
       c.recordid
from t_controle c cross join ctx
left join liste le on le.liste = 'etat_portee' and le.libelle = c.etat_portee;

-- ---------------------------------------------------------------------
-- 8. Lots d'engraissement et leur effectif initial
--    Portée d'origine née avant la constitution du lot → sevrage de cette portée.
--    Sinon (lots 001–003, question 2) → effectif repris de Sheets sans portée.
-- ---------------------------------------------------------------------
create temp table t_lot on commit drop as
select l.*, gen_random_uuid() as lot_id, l.date_constitution::date as d_constitution,
       l.effectif_initial::int as effectif, p.portee_id as portee_origine_id, p.id_saillie as saillie_origine
from import.v1_07_lots_engraissement l
left join t_portee p on p.recordid = l.origine_saillie and p.d_mise_bas <= l.date_constitution::date
where l.id_lot is not null;

insert into public.lots (id, ferme_id, code, date_constitution, race_id, objectif, observations, ancien_id)
select l.lot_id, ctx.ferme_id, l.id_lot, l.d_constitution,
       (select r.id from public.races r join liste lr on lr.code = r.code
        where lr.liste = 'race_lot' and lr.libelle = l.race_souche and r.organisation_id is null),
       'engraissement',
       concat_ws(' ', 'Reprise Sheets (07_Lots_Engraissement, ligne ' || l._ligne || ').', l.observations,
                 case when l.portee_origine_id is null and l.origine_saillie is not null
                      then 'Origine notée « ' || l.origine_saillie || ' » dans Sheets : portée née après la constitution du lot, non reliée.' end),
       l.id_lot
from t_lot l cross join ctx;

insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_portee_id, dest_lot_id,
                                        motif, observations)
select ctx.ferme_id, l.d_constitution,
       case when l.portee_origine_id is not null then 'sevrage' else 'reprise_historique' end,
       l.effectif, l.portee_origine_id, l.lot_id,
       case when l.portee_origine_id is null then 'Effectif initial du lot repris de Sheets (portée d''origine non identifiable)' end,
       'Reprise Sheets'
from t_lot l cross join ctx
where l.effectif > 0;

-- Portées entièrement sevrées
update public.portees p
set statut = 'sevree', date_sevrage = l.d_constitution
from t_lot l
where p.id = l.portee_origine_id and p.statut = 'allaitement'
  and public.f_effectif('portee', p.id, l.d_constitution) = 0;

-- ---------------------------------------------------------------------
-- 8b. Question 3 (23/10/2026) : les portées sont sevrées à 4 semaines, mais
--     le sevrage n'était pas saisi dans Sheets. Chaque portée encore sous la
--     mère qui a atteint l'âge de sevrage à la date de reprise est sevrée à
--     cet âge, vers un lot créé pour la reprise (un par vague de sevrage :
--     sevrages à moins de 3 jours d'écart ; ou un seul lot). Le comptage physique de bascule corrigera les effectifs.
-- ---------------------------------------------------------------------
create temp table t_sevrage on commit drop as
select p.id as portee_id, p.code, p.date_naissance,
       p.date_naissance + import.decision('q3_age_sevrage_jours')::int as d_sevrage,
       public.f_effectif('portee', p.id, p.date_naissance + import.decision('q3_age_sevrage_jours')::int) as effectif
from public.portees p cross join ctx
where p.ferme_id = ctx.ferme_id and p.statut = 'allaitement' and p.annule_le is null
  and p.date_naissance + import.decision('q3_age_sevrage_jours')::int <= ctx.date_reprise;

-- Vagues de sevrage : une nouvelle vague dès que 3 jours ou plus séparent deux sevrages
create temp table t_vague on commit drop as
select x.portee_id,
       case when import.decision('q3_regroupement') = 'unique' then 1
            else sum(x.nouvelle) over (order by x.d_sevrage, x.code) end as groupe
from (select s.portee_id, s.d_sevrage, s.code,
             case when s.d_sevrage - lag(s.d_sevrage) over (order by s.d_sevrage, s.code) <= 2 then 0 else 1 end as nouvelle
      from t_sevrage s where s.effectif > 0) x;

create temp table t_lot_sevrage on commit drop as
select g.groupe, gen_random_uuid() as lot_id, g.d_constitution, g.nb_portees, g.lapereaux,
       lpad((coalesce((select max(l.code::int) from public.lots l cross join ctx
                       where l.ferme_id = ctx.ferme_id and l.code ~ '^[0-9]+$'), 0)
             + row_number() over (order by g.groupe))::text, 3, '0') as code
from (select v.groupe, min(s.d_sevrage) as d_constitution, count(*) as nb_portees, sum(s.effectif) as lapereaux
      from t_sevrage s join t_vague v on v.portee_id = s.portee_id group by v.groupe) g;

insert into public.lots (id, ferme_id, code, date_constitution, race_id, objectif, observations, ancien_id)
select l.lot_id, ctx.ferme_id, l.code, l.d_constitution, null, 'engraissement',
       format('Lot créé à la reprise Sheets : sevrage non saisi de %s portée(s), %s lapereaux, à %s jours (question 3). '
              'Effectif à confirmer au comptage physique.', l.nb_portees, l.lapereaux, import.decision('q3_age_sevrage_jours')),
       'REPRISE-SEVRAGE-' || l.code
from t_lot_sevrage l cross join ctx;

insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_portee_id, dest_lot_id,
                                        motif, observations)
select ctx.ferme_id, s.d_sevrage, 'sevrage', s.effectif, s.portee_id, l.lot_id,
       'Sevrage à ' || import.decision('q3_age_sevrage_jours') || ' jours non saisi dans Sheets (question 3)',
       'Reprise Sheets'
from t_sevrage s
cross join ctx
join t_vague v on v.portee_id = s.portee_id
join t_lot_sevrage l on l.groupe = v.groupe
where s.effectif > 0;

update public.portees p
set statut = 'sevree', date_sevrage = s.d_sevrage
from t_sevrage s
where p.id = s.portee_id and public.f_effectif('portee', p.id, s.d_sevrage) = 0;

-- ---------------------------------------------------------------------
-- 9. Pesées individuelles (06_Croissance)
-- ---------------------------------------------------------------------
insert into public.pesees (ferme_id, animal_id, date_pesee, nb_individus, poids_total_kg, age_jours, observations, ancien_id)
select ctx.ferme_id, a.id, w.date_pesee::date, 1, w.poids_kg::numeric, w.date_pesee::date - a.date_naissance,
       concat_ws(' ', 'Reprise Sheets (06_Croissance, ligne ' || w._ligne || ').', w.observations), w.id_pesee
from import.v1_06_croissance w
cross join ctx
join public.animaux a on a.ferme_id = ctx.ferme_id and a.code = upper(replace(w.id_animal_ou_lot, ' ', ''))
where w.type = 'Reproducteur' and w.poids_kg::numeric > 0;

-- ---------------------------------------------------------------------
-- 10. Mortalités (09_Mortalites)
--     Question 1 (23/10/2026) : les mortalités listées dans q1_mortalites_ignorees ne sont pas reprises.
-- ---------------------------------------------------------------------
create temp table t_mort on commit drop as
select m.*, gen_random_uuid() as mortalite_id, m.date_deces::date as d_deces, m.quantite::int as qte,
       lc.code as cause_code,
       lv.id as lot_id, lv.code as lot_code, false as lot_substitue
from import.v1_09_mortalites m
cross join ctx
left join liste lc on lc.liste = 'cause_mortalite' and lc.libelle = m.cause_presumee
left join public.lots lv on lv.ferme_id = ctx.ferme_id and lv.code = m.id_animal_ou_lot
                        and lv.date_constitution <= m.date_deces::date
where m.id_mortalite is not null and m.type_sujet = 'Lot engraissement'
  -- Question 1 (23/10/2026) : mortalités ignorées
  and m.id_mortalite <> all (string_to_array(replace(coalesce(import.decision('q1_mortalites_ignorees'), ''), ' ', ''), ','));

do $$
declare v text;
begin
  select string_agg(id_mortalite, ', ') into v from import.v1_09_mortalites
  where id_mortalite is not null and type_sujet <> 'Lot engraissement'
    and id_mortalite <> all (string_to_array(replace(coalesce(import.decision('q1_mortalites_ignorees'), ''), ' ', ''), ','));
  if v is not null then raise exception 'REPRISE: type de mortalité non prévu par la reprise : %', v; end if;
  select string_agg(id_mortalite, ', ') into v from t_mort where cause_code is null or lot_id is null;
  if v is not null then raise exception 'REPRISE: cause ou lot introuvable pour %', v; end if;
  select string_agg(id_mortalite, ', ') into v from t_mort
  where public.f_effectif('lot', lot_id, d_deces) < qte;
  if v is not null then raise exception 'REPRISE: effectif du lot insuffisant à la date du décès pour %', v; end if;
end $$;

insert into public.mortalites (id, ferme_id, date_deces, lot_id, quantite, cause_code, observations, ancien_id)
select m.mortalite_id, ctx.ferme_id, m.d_deces, m.lot_id, m.qte, m.cause_code,
       concat_ws(' ', 'Reprise Sheets (09_Mortalites, ligne ' || m._ligne || ').', m.observations,
                 case when m.lot_substitue then format('Lot « %s » noté dans Sheets (inexistant à cette date) : rattaché au lot %s, à confirmer.',
                                                       m.id_animal_ou_lot, m.lot_code) end),
       m.id_mortalite
from t_mort m cross join ctx;

insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_lot_id, mortalite_id, observations)
select ctx.ferme_id, m.d_deces, 'mortalite', m.qte, m.lot_id, m.mortalite_id, 'Reprise Sheets'
from t_mort m cross join ctx;

-- ---------------------------------------------------------------------
-- 11. Produits de la ferme
-- ---------------------------------------------------------------------
insert into public.produits (ferme_id, nom, categorie, destination, unite_stock, unite_achat, facteur_achat,
                             seuil_min, observations, ancien_id)
select ctx.ferme_id, p.nom, p.categorie, p.destination, p.unite_stock, p.unite_achat, p.facteur_achat,
       p.seuil_min, 'Reprise Sheets (13_Stocks_Actuel : « ' || p.libelle_sheets || ' »)', p.code
from import.produits p cross join ctx;

create temp table produit on commit drop as
select pr.ancien_id as code, pr.id, pr.unite_achat, pr.facteur_achat
from public.produits pr join ctx on pr.ferme_id = ctx.ferme_id
where pr.ancien_id is not null;

-- ---------------------------------------------------------------------
-- 12. Dépenses (une dépense d'une ligne par ligne de 10_Depenses)
--     Granulés : quantité ≤ 10 = sacs de 25 kg, sinon kilos.
-- ---------------------------------------------------------------------
create temp table t_depense on commit drop as
select d.*, gen_random_uuid() as depense_id, gen_random_uuid() as ligne_id,
       cd.categorie_code, cd.nature, cd.produit_code, cd.regle,
       coalesce(cd.montant_retenu, d.montant::numeric) as montant_retenu,
       d.date::date as d_depense,
       nullif(d.quantite, '')::numeric as qte,
       pr.id as produit_id,
       case when pr.id is not null then case when d.quantite::numeric <= 10 then pr.unite_achat else 'kg' end end as unite,
       case when pr.id is not null then case when d.quantite::numeric <= 10 then d.quantite::numeric * pr.facteur_achat
                                             else d.quantite::numeric end end as qte_kg
from import.v1_10_depenses d
left join import.correspondance_depenses cd on cd.id_depense = d.id_depense
left join produit pr on pr.code = cd.produit_code
where d.id_depense is not null;

do $$
declare v text;
begin
  select string_agg(id_depense, ', ') into v from t_depense where categorie_code is null;
  if v is not null then raise exception 'REPRISE: dépense sans catégorie dans 20_decisions.sql : %', v; end if;
  select string_agg(t.id_depense || ' → ' || t.categorie_code, ', ') into v from t_depense t
  where not exists (select 1 from public.listes_valeurs lv where lv.liste = 'categorie_depense'
                    and lv.code = t.categorie_code and lv.organisation_id is null)
     or t.categorie_code = 'personnel';
  if v is not null then raise exception 'REPRISE: catégorie de dépense invalide : %', v; end if;
  select string_agg(id_depense, ', ') into v from t_depense where coalesce(montant_retenu, 0) <= 0;
  if v is not null then raise exception 'REPRISE: dépense sans montant : %', v; end if;
end $$;

insert into public.depenses (id, ferme_id, date_depense, fournisseur_id, reference_facture, mode_paiement_code,
                             statut_paiement, observations, ancien_id)
select d.depense_id, ctx.ferme_id, d.d_depense, f.id, d.reference_facture,
       coalesce(lm.code, 'autre'), 'payee',
       concat_ws(' ', 'Reprise Sheets (10_Depenses, ligne ' || d._ligne || ').',
                 case when d.mode_paiement is null then 'Mode de paiement non renseigné dans Sheets.' end),
       d.id_depense
from t_depense d
cross join ctx
left join fournisseur f on f.cle = lepus.normaliser(d.fournisseur)
left join liste lm on lm.liste = 'mode_paiement' and lm.libelle = d.mode_paiement;

insert into public.depense_lignes (id, ferme_id, depense_id, categorie_code, nature, produit_id, description,
                                   quantite, unite, montant, observations, ancien_id)
select d.ligne_id, ctx.ferme_id, d.depense_id, d.categorie_code, d.nature, d.produit_id,
       concat_ws(' — ', d.type_produit_service, nullif(d.observations, 'RAS')),
       case when d.qte > 0 then d.qte end, d.unite, d.montant_retenu,
       concat_ws(' ', 'Classement : ' || d.regle || '.',
                 'Catégorie Sheets : ' || d.categorie || '.',
                 case when d.montant_retenu <> d.montant::numeric
                      then 'Montant saisi dans Sheets : ' || d.montant || ' FCFA.' end),
       d.id_depense
from t_depense d cross join ctx;

-- ---------------------------------------------------------------------
-- 13. Mouvements de stock (12_Stocks_Mouvements)
--     Entrée reliée à l'achat du même produit, même quantité, à ± 2 jours
--     (une entrée ↔ un achat). Coût unitaire = prix d'achat ; sans achat
--     correspondant : coût moyen des achats reliés (signalé).
--     Sortie = distribution ; valeur au coût moyen pondéré du jour.
-- ---------------------------------------------------------------------
create temp table t_stock on commit drop as
select m.*, gen_random_uuid() as mouvement_id, m.date::date as d_mvt, m.quantite::numeric as qte,
       coalesce(cp.produit_code, case when m.produit is null then import.decision('q8_produit_mvt_114') end) as produit_code,
       case m.type_mouvement when 'Entrée' then 'entree' when 'Sortie' then 'distribution' end as type_lepus,
       case when lower(m.observations) ~ 'matin' then 'matin'
            when lower(m.observations) ~ 'soir' then 'soir' else 'journee' end as moment
from import.v1_12_stocks_mouvements m
left join import.correspondance_produits cp on cp.libelle_sheets = m.produit
where m.id_mouvement is not null
  -- Question 13 (23/10/2026) : aucun mouvement repris, la ferme repart des entrées
  and import.decision('q13_stock') = 'reprendre';

do $$
declare v text;
begin
  select string_agg(id_mouvement, ', ') into v from t_stock where produit_code is null or type_lepus is null or qte <= 0;
  if v is not null then raise exception 'REPRISE: mouvement de stock non interprétable : %', v; end if;
end $$;

-- Rapprochement entrée ↔ achat (meilleure date d'abord, une seule fois de chaque côté)
create temp table t_lien_achat on commit drop as
with candidats as (
  select s.mouvement_id, d.ligne_id, d.montant_retenu, abs(s.d_mvt - d.d_depense) as ecart_jours,
         row_number() over (partition by s.mouvement_id order by abs(s.d_mvt - d.d_depense), d._ligne) as r_mvt,
         row_number() over (partition by d.ligne_id order by abs(s.d_mvt - d.d_depense), s._ligne) as r_dep
  from t_stock s
  join t_depense d on d.produit_code = s.produit_code and d.qte_kg = s.qte and abs(s.d_mvt - d.d_depense) <= 2
  where s.type_lepus = 'entree'
)
select mouvement_id, ligne_id, montant_retenu, ecart_jours from candidats where r_mvt = 1 and r_dep = 1;

create temp table t_cout_moyen on commit drop as
select s.produit_code, round(sum(l.montant_retenu) / sum(s.qte), 2) as cout
from t_stock s join t_lien_achat l on l.mouvement_id = s.mouvement_id
group by s.produit_code;

insert into public.mouvements_stock (id, ferme_id, date_mouvement, produit_id, type, quantite, cible, moment,
                                     cout_unitaire, valeur, depense_ligne_id, motif, observations, ancien_id)
select s.mouvement_id, ctx.ferme_id, s.d_mvt, pr.id, 'entree', s.qte, null, null,
       coalesce(round(l.montant_retenu / s.qte, 2), cm.cout),
       round(coalesce(l.montant_retenu, s.qte * cm.cout)),
       l.ligne_id,
       concat_ws(' — ', s.observations, s.fournisseur_ou_motif),
       concat_ws(' ', 'Reprise Sheets (12_Stocks_Mouvements, ligne ' || s._ligne || ').',
                 case when l.ligne_id is null then 'Aucun achat correspondant trouvé : coût moyen des achats appliqué.' end,
                 case when l.ecart_jours > 0 then 'Achat enregistré ' || l.ecart_jours || ' jour(s) d''écart.' end),
       s.id_mouvement
from t_stock s
cross join ctx
join produit pr on pr.code = s.produit_code
left join t_lien_achat l on l.mouvement_id = s.mouvement_id
left join t_cout_moyen cm on cm.produit_code = s.produit_code
where s.type_lepus = 'entree';

insert into public.mouvements_stock (id, ferme_id, date_mouvement, produit_id, type, quantite, cible, moment,
                                     valeur, motif, observations, ancien_id)
select s.mouvement_id, ctx.ferme_id, s.d_mvt, pr.id, 'distribution', s.qte,
       case s.produit_code when 'GE' then 'engraissement' else 'reproducteurs' end,
       s.moment,
       round(s.qte * coalesce((select sum(e.quantite * e.cout_unitaire) / sum(e.quantite)
                               from public.mouvements_stock e
                               where e.produit_id = pr.id and e.type = 'entree' and e.date_mouvement <= s.d_mvt), 0)),
       concat_ws(' — ', s.observations, s.fournisseur_ou_motif),
       concat_ws(' ', 'Reprise Sheets (12_Stocks_Mouvements, ligne ' || s._ligne || ').',
                 case when s.produit is null then 'Produit absent dans Sheets : attribué selon la question 8.' end),
       s.id_mouvement
from t_stock s
cross join ctx
join produit pr on pr.code = s.produit_code
where s.type_lepus = 'distribution';

-- ---------------------------------------------------------------------
-- 14. Paie (20_Paie) : bulletins payés de juin (question 10 pour la dépense)
-- ---------------------------------------------------------------------
create temp table t_paie on commit drop as
select pa.*, gen_random_uuid() as bulletin_id, gen_random_uuid() as paiement_id, pe.id as personnel_id,
       pe.prenom || ' ' || pe.nom as nom_complet,
       coalesce(pa.heures_supp::numeric, 0) as h_supp, coalesce(pa.taux_heure_supp::numeric, 0) as taux_supp,
       coalesce(pa.primes::numeric, 0) as prime, coalesce(pa.deductions::numeric, 0) as retenue,
       lm.code as mode_code
from import.v1_20_paie pa
cross join ctx
join public.personnel pe on pe.ferme_id = ctx.ferme_id and pe.ancien_id = pa.id_personnel
left join liste lm on lm.liste = 'mode_paiement' and lm.libelle = pa.mode_paiement
where pa.id_paie is not null
  -- Question 10 (23/10/2026) : aucune paie reprise
  and import.decision('q10_paie') = 'reprendre';

insert into public.bulletins_paie (id, ferme_id, code, personnel_id, periode_debut, periode_fin, salaire_base,
                                   observations, ancien_id)
select p.bulletin_id, ctx.ferme_id, p.id_paie, p.personnel_id, p.periode_debut::date, p.periode_fin::date,
       p.salaire_base::numeric,
       concat_ws(' ', 'Reprise Sheets (20_Paie, ligne ' || p._ligne || ').', p.observations), p.id_paie
from t_paie p cross join ctx;

insert into public.lignes_paie (ferme_id, bulletin_id, type, libelle, base, taux, montant, observations)
select ctx.ferme_id, p.bulletin_id, 'heures_supp', 'Heures supplémentaires', p.h_supp, p.taux_supp,
       round(p.h_supp * p.taux_supp), 'Reprise Sheets'
from t_paie p cross join ctx where p.h_supp * p.taux_supp > 0
union all
select ctx.ferme_id, p.bulletin_id, 'prime', 'Primes', null, null, p.prime, 'Reprise Sheets'
from t_paie p cross join ctx where p.prime > 0
union all
select ctx.ferme_id, p.bulletin_id, 'retenue', 'Déductions', null, null, -p.retenue, 'Reprise Sheets'
from t_paie p cross join ctx where p.retenue > 0;

update public.bulletins_paie b
set total_gains = x.gains, total_retenues = x.retenues, net_a_payer = b.salaire_base + x.gains - x.retenues
from (select p.bulletin_id,
             coalesce(sum(l.montant) filter (where l.montant > 0), 0) as gains,
             coalesce(-sum(l.montant) filter (where l.montant < 0), 0) as retenues
      from t_paie p left join public.lignes_paie l on l.bulletin_id = p.bulletin_id
      group by p.bulletin_id) x
where b.id = x.bulletin_id;

update public.bulletins_paie b
set statut = 'valide', valide_le = coalesce(p.date_paiement::date, p.periode_fin::date)::timestamptz
from t_paie p where b.id = p.bulletin_id and p.statut in ('Validé', 'Payé');

insert into public.paiements_salaire (id, ferme_id, bulletin_id, date_paiement, montant, mode_paiement_code, reference,
                                      observations, ancien_id)
select p.paiement_id, ctx.ferme_id, p.bulletin_id, p.date_paiement::date, b.net_a_payer, coalesce(p.mode_code, 'autre'),
       p.reference_paiement, 'Reprise Sheets', p.id_paie
from t_paie p cross join ctx join public.bulletins_paie b on b.id = p.bulletin_id
where p.statut = 'Payé';

update public.bulletins_paie b set statut = 'paye'
from t_paie p where b.id = p.bulletin_id and p.statut = 'Payé';

-- Question 10 : dépense « personnel » liée au paiement (si « oui »)
create temp table t_paie_dep on commit drop as
select p.*, gen_random_uuid() as depense_id from t_paie p
where p.statut = 'Payé' and import.decision('q10_paie_creer_depenses') = 'oui';

insert into public.depenses (id, ferme_id, date_depense, mode_paiement_code, reference_facture, observations, ancien_id)
select d.depense_id, ctx.ferme_id, d.date_paiement::date, coalesce(d.mode_code, 'autre'), d.id_paie,
       'Reprise Sheets : salaire payé (question 10)', d.id_paie
from t_paie_dep d cross join ctx;

insert into public.depense_lignes (ferme_id, depense_id, categorie_code, nature, description, montant,
                                   paiement_salaire_id, observations, ancien_id)
select ctx.ferme_id, d.depense_id, 'personnel', 'charge', 'Salaire ' || d.id_paie || ' — ' || d.nom_complet,
       ps.montant, d.paiement_id, 'Reprise Sheets', d.id_paie
from t_paie_dep d cross join ctx join public.paiements_salaire ps on ps.id = d.paiement_id;

-- ---------------------------------------------------------------------
-- 15. Trace de la reprise
-- ---------------------------------------------------------------------
create table if not exists import.reprises (
  id bigint generated always as identity primary key,
  ferme_id uuid not null,
  source_sha256 text,
  decisions jsonb not null,
  faite_le timestamptz not null default now()
);
insert into import.reprises (ferme_id, source_sha256, decisions)
select ctx.ferme_id, (select sha256 from import.sources order by id desc limit 1),
       (select jsonb_object_agg(cle, valeur) from import.decisions)
from ctx;

commit;

\echo 'Reprise terminée. Lancez maintenant 40_controle_reprise.sql.'
