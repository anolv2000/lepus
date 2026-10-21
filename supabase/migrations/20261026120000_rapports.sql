-- =====================================================================
-- LEPUS 2 — Migration 10 : rapports et exports (phase 3, étape 6a)
--
--   * Avances sur salaire (décision du 21/10/2026, choix A) : une avance
--     devient une dépense « personnel » le jour où elle est versée ; le
--     paiement du bulletin reste le net payé. Les dépenses suivent ainsi
--     l'argent réellement sorti. Les avances déjà saisies reçoivent leur
--     dépense (rattrapage, rien n'est supprimé).
--   * Tableau de bord d'une période, calculé par la base (rpc_tableau_de_bord) :
--     effectifs, reproduction, mortalité, alimentation, santé ; finances
--     pour les rôles qui lisent les finances.
--   * Exports CSV supplémentaires : ventes, mortalités, soins.
--   * Stockage privé « exports » : le fichier CSV d'un export y est déposé
--     par l'application puis téléchargé par un lien temporaire.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Avance = dépense « personnel »
-- ---------------------------------------------------------------------
alter table public.depense_lignes add column if not exists avance_id uuid unique;
alter table public.depense_lignes
  add constraint depense_lignes_avance_fk foreign key (ferme_id, avance_id) references public.avances_personnel(ferme_id, id);

-- RG-19 élargie : la catégorie « personnel » vient de la paie (paiement d'un bulletin ou avance), jamais d'une saisie libre
alter table public.depense_lignes drop constraint depense_lignes_check2;
alter table public.depense_lignes add constraint depense_lignes_personnel_ck
  check ((categorie_code = 'personnel') = (num_nonnulls(paiement_salaire_id, avance_id) = 1)
         and num_nonnulls(paiement_salaire_id, avance_id) <= 1);

-- Crée la dépense d'une avance (si elle n'existe pas déjà)
create or replace function lepus.depense_avance(p_avance_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare v_a record; v_dep uuid; v_nom text;
begin
  select a.*, p.prenom || ' ' || p.nom as nom_complet into v_a
  from public.avances_personnel a join public.personnel p on p.id = a.personnel_id
  where a.id = p_avance_id and a.annule_le is null;
  if v_a.id is null then return null; end if;
  if exists (select 1 from public.depense_lignes where avance_id = p_avance_id) then
    return (select depense_id from public.depense_lignes where avance_id = p_avance_id);
  end if;
  insert into public.depenses (ferme_id, date_depense, mode_paiement_code, statut_paiement)
  values (v_a.ferme_id, v_a.date_avance, v_a.mode_paiement_code, 'payee')
  returning id into v_dep;
  insert into public.depense_lignes (ferme_id, depense_id, categorie_code, nature, description, montant, avance_id)
  values (v_a.ferme_id, v_dep, 'personnel', 'charge', 'Avance sur salaire — ' || v_a.nom_complet, v_a.montant, v_a.id);
  return v_dep;
end;
$$;

create or replace function public.rpc_enregistrer_avance(
  p_operation_id uuid, p_ferme_id uuid, p_personnel_id uuid, p_montant numeric, p_mode_paiement_code text,
  p_date date default null, p_observations text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_id uuid; v_date date := coalesce(p_date, current_date);
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, lepus.roles('paie'));
  if not exists (select 1 from public.personnel where id = p_personnel_id and ferme_id = p_ferme_id and annule_le is null) then
    perform lepus.erreur('PERSONNEL_INTROUVABLE', 'fiche introuvable dans cette ferme');
  end if;
  if coalesce(p_montant, 0) <= 0 then perform lepus.erreur('MONTANT_INVALIDE', 'le montant doit être positif'); end if;
  if v_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date ne peut pas être dans le futur'); end if;
  if not exists (select 1 from public.listes_valeurs where liste = 'mode_paiement' and code = p_mode_paiement_code and actif) then
    perform lepus.erreur('MODE_PAIEMENT_INVALIDE', 'mode de paiement inconnu');
  end if;
  insert into public.avances_personnel (ferme_id, personnel_id, date_avance, montant, mode_paiement_code, observations)
  values (p_ferme_id, p_personnel_id, v_date, round(p_montant), p_mode_paiement_code, nullif(btrim(p_observations), ''))
  returning id into v_id;
  return lepus.terminer_operation(p_operation_id, 'rpc_enregistrer_avance',
    jsonb_build_object('avance_id', v_id, 'depense_id', lepus.depense_avance(v_id)));
end;
$$;

-- Rattrapage : avances déjà saisies sans dépense
do $$
declare v uuid;
begin
  for v in select a.id from public.avances_personnel a
           where a.annule_le is null and not exists (select 1 from public.depense_lignes dl where dl.avance_id = a.id) loop
    perform lepus.depense_avance(v);
  end loop;
end;
$$;

-- Vue des lignes de dépense : avance_id ajoutée en fin
create or replace view public.v_depense_lignes with (security_invoker = true) as
select d.ferme_id, l.id as ligne_id, d.id as depense_id, d.date_depense, d.fournisseur_id,
       t.nom as fournisseur_nom, d.reference_facture, d.mode_paiement_code, d.statut_paiement,
       l.categorie_code, l.nature, l.description, l.quantite, l.unite, l.prix_unitaire, l.montant,
       l.produit_id, l.paiement_salaire_id, d.cree_le, l.avance_id
from public.depenses d
join public.depense_lignes l on l.depense_id = d.id and l.annule_le is null
left join public.tiers t on t.id = d.fournisseur_id
where d.annule_le is null;

-- ---------------------------------------------------------------------
-- 2. Tableau de bord d'une période
-- ---------------------------------------------------------------------
create or replace function lepus.libelle_liste(p_ferme_id uuid, p_liste text, p_code text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select lv.libelle from public.listes_valeurs lv
                   where lv.liste = p_liste and lv.code = p_code
                     and (lv.organisation_id is null
                          or lv.organisation_id = (select organisation_id from public.fermes where id = p_ferme_id))
                   order by lv.organisation_id nulls last limit 1), p_code)
$$;

create or replace function public.rpc_tableau_de_bord(p_ferme_id uuid, p_debut date, p_fin date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  r jsonb := '{}';
  v_palp int; v_pos int; v_portees int; v_vivants int; v_morts_nes int; v_ventes numeric; v_charges numeric;
begin
  if not lepus.est_membre(p_ferme_id) then perform lepus.erreur('ACCES_REFUSE', 'vous n''êtes pas membre de cette ferme'); end if;
  if p_debut is null or p_fin is null or p_fin < p_debut then
    perform lepus.erreur('PERIODE_INVALIDE', 'période invalide');
  end if;

  r := r || jsonb_build_object('periode', jsonb_build_object('debut', p_debut, 'fin', p_fin));

  -- Effectifs actuels
  r := r || jsonb_build_object('effectifs', (select to_jsonb(e) - 'ferme_id' from public.v_effectifs_ferme e where e.ferme_id = p_ferme_id));

  -- Reproduction
  select count(*) filter (where date_palpation between p_debut and p_fin),
         count(*) filter (where date_palpation between p_debut and p_fin and resultat_palpation = 'positive')
    into v_palp, v_pos
  from public.saillies where ferme_id = p_ferme_id and annule_le is null;
  select count(*), coalesce(sum(nes_vivants), 0), coalesce(sum(nes_morts), 0) into v_portees, v_vivants, v_morts_nes
  from public.portees where ferme_id = p_ferme_id and annule_le is null and date_naissance between p_debut and p_fin;
  r := r || jsonb_build_object('reproduction', jsonb_build_object(
    'saillies', (select count(*) from public.saillies where ferme_id = p_ferme_id and annule_le is null
                   and date_saillie between p_debut and p_fin),
    'palpations', v_palp,
    'palpations_positives', v_pos,
    'taux_palpation_positive', case when v_palp > 0 then round(v_pos::numeric / v_palp, 3) end,
    'mises_bas', v_portees,
    'nes_vivants', v_vivants,
    'nes_morts', v_morts_nes,
    'nes_vivants_par_portee', case when v_portees > 0 then round(v_vivants::numeric / v_portees, 1) end,
    'taux_mortinatalite', case when v_vivants + v_morts_nes > 0 then round(v_morts_nes::numeric / (v_vivants + v_morts_nes), 3) end,
    'sevres', (select coalesce(sum(quantite), 0) from public.mouvements_effectif where ferme_id = p_ferme_id
                 and annule_le is null and type = 'sevrage' and date_mouvement between p_debut and p_fin)));

  -- Mortalité
  r := r || jsonb_build_object('mortalite', jsonb_build_object(
    'total', (select coalesce(sum(quantite), 0) from public.mortalites where ferme_id = p_ferme_id and annule_le is null
                and date_deces between p_debut and p_fin),
    'reproducteurs', (select coalesce(sum(quantite), 0) from public.mortalites where ferme_id = p_ferme_id and annule_le is null
                        and date_deces between p_debut and p_fin and animal_id is not null),
    'sous_la_mere', (select coalesce(sum(quantite), 0) from public.mortalites where ferme_id = p_ferme_id and annule_le is null
                       and date_deces between p_debut and p_fin and portee_id is not null),
    'engraissement', (select coalesce(sum(quantite), 0) from public.mortalites where ferme_id = p_ferme_id and annule_le is null
                        and date_deces between p_debut and p_fin and lot_id is not null),
    'par_cause', coalesce((select jsonb_agg(jsonb_build_object('code', c.cause_code,
                                              'libelle', lepus.libelle_liste(p_ferme_id, 'cause_mortalite', c.cause_code),
                                              'quantite', c.q) order by c.q desc)
                           from (select cause_code, sum(quantite) as q from public.mortalites
                                 where ferme_id = p_ferme_id and annule_le is null and date_deces between p_debut and p_fin
                                 group by cause_code) c), '[]')));

  -- Alimentation (aliments servis)
  r := r || jsonb_build_object('alimentation', coalesce((
    select jsonb_agg(jsonb_build_object('produit', a.nom, 'unite', a.unite_stock, 'quantite', a.q, 'valeur', a.v) order by a.q desc)
    from (select p.nom, p.unite_stock, sum(ms.quantite) as q, coalesce(sum(ms.valeur), 0) as v
          from public.mouvements_stock ms join public.produits p on p.id = ms.produit_id
          where ms.ferme_id = p_ferme_id and ms.annule_le is null and ms.type = 'distribution'
            and ms.date_mouvement between p_debut and p_fin
          group by p.id) a), '[]'));

  -- Santé
  r := r || jsonb_build_object('sante', (
    select jsonb_build_object('soins', count(*), 'sujets', coalesce(sum(nb_sujets), 0), 'cout', coalesce(sum(cout), 0))
    from public.interventions_sanitaires
    where ferme_id = p_ferme_id and annule_le is null and date_intervention between p_debut and p_fin));

  -- Finances : seulement pour les rôles qui lisent les finances
  if lepus.a_role(p_ferme_id, array['proprietaire','administrateur','responsable_elevage','comptable','consultation']) then
    select coalesce(sum(vl.montant), 0) into v_ventes
    from public.ventes v join public.vente_lignes vl on vl.vente_id = v.id and vl.annule_le is null
    where v.ferme_id = p_ferme_id and v.statut = 'validee' and v.date_vente between p_debut and p_fin;
    select coalesce(sum(dl.montant), 0) into v_charges
    from public.depenses d join public.depense_lignes dl on dl.depense_id = d.id and dl.annule_le is null
    where d.ferme_id = p_ferme_id and d.annule_le is null and dl.nature = 'charge' and d.date_depense between p_debut and p_fin;

    r := r || jsonb_build_object('finances', jsonb_build_object(
      'ventes', v_ventes,
      'nb_ventes', (select count(*) from public.ventes where ferme_id = p_ferme_id and statut = 'validee'
                      and date_vente between p_debut and p_fin),
      'lapins_vendus', (select coalesce(sum(vl.quantite), 0)::int from public.ventes v
                        join public.vente_lignes vl on vl.vente_id = v.id and vl.annule_le is null
                        where v.ferme_id = p_ferme_id and v.statut = 'validee' and v.date_vente between p_debut and p_fin
                          and vl.type_produit in ('lapin_vif','reproducteur','carcasse')),
      'encaisse', (select coalesce(sum(montant), 0) from public.encaissements where ferme_id = p_ferme_id and annule_le is null
                     and date_encaissement between p_debut and p_fin),
      'charges', v_charges,
      'investissements', (select coalesce(sum(dl.montant), 0)
                          from public.depenses d join public.depense_lignes dl on dl.depense_id = d.id and dl.annule_le is null
                          where d.ferme_id = p_ferme_id and d.annule_le is null and dl.nature = 'investissement'
                            and d.date_depense between p_debut and p_fin),
      'resultat', v_ventes - v_charges,
      'depenses_par_categorie', coalesce((
        select jsonb_agg(jsonb_build_object('code', c.categorie_code,
                                            'libelle', lepus.libelle_liste(p_ferme_id, 'categorie_depense', c.categorie_code),
                                            'montant', c.m) order by c.m desc)
        from (select dl.categorie_code, sum(dl.montant) as m
              from public.depenses d join public.depense_lignes dl on dl.depense_id = d.id and dl.annule_le is null
              where d.ferme_id = p_ferme_id and d.annule_le is null and d.date_depense between p_debut and p_fin
              group by dl.categorie_code) c), '[]'),
      'reste_a_encaisser', (select coalesce(sum(reste_du), 0) from public.v_ventes where ferme_id = p_ferme_id),
      'reste_a_payer', (select coalesce(sum(dl.montant), 0)
                        from public.depenses d join public.depense_lignes dl on dl.depense_id = d.id and dl.annule_le is null
                        where d.ferme_id = p_ferme_id and d.annule_le is null and d.statut_paiement = 'a_payer'),
      'par_mois', (
        select jsonb_agg(jsonb_build_object(
                 'mois', to_char(m, 'YYYY-MM'),
                 'ventes', (select coalesce(sum(vl.montant), 0) from public.ventes v
                            join public.vente_lignes vl on vl.vente_id = v.id and vl.annule_le is null
                            where v.ferme_id = p_ferme_id and v.statut = 'validee'
                              and date_trunc('month', v.date_vente) = m),
                 'depenses', (select coalesce(sum(dl.montant), 0) from public.depenses d
                              join public.depense_lignes dl on dl.depense_id = d.id and dl.annule_le is null
                              where d.ferme_id = p_ferme_id and d.annule_le is null and dl.nature = 'charge'
                                and date_trunc('month', d.date_depense) = m)) order by m)
        from generate_series(date_trunc('month', p_debut), date_trunc('month', p_fin), interval '1 month') m)));
  end if;

  return r;
end;
$$;

-- ---------------------------------------------------------------------
-- 3. Exports supplémentaires : ventes, mortalités, soins
-- ---------------------------------------------------------------------
create view public.v_export_ventes with (security_invoker = true) as
select v.ferme_id, v.code as "Vente", to_char(v.date_vente, 'DD/MM/YYYY') as "Date", t.nom as "Client",
       case vl.type_produit when 'lapin_vif' then 'Lapins vivants' when 'reproducteur' then 'Reproducteur'
            when 'carcasse' then 'Carcasses' when 'fumier' then 'Fumier' when 'peau' then 'Peaux' else 'Autre' end as "Produit",
       coalesce('Lot ' || lo.code, po.code, an.code) as "Origine", vl.quantite as "Quantité",
       vl.poids_total_kg as "Poids (kg)", vl.prix_unitaire as "Prix unitaire", vl.montant as "Montant (FCFA)",
       case v.statut when 'validee' then 'Validée' when 'annulee' then 'Annulée' else 'Brouillon' end as "Statut"
from public.ventes v
join public.vente_lignes vl on vl.vente_id = v.id and vl.annule_le is null
left join public.tiers t on t.id = v.client_id
left join public.lots lo on lo.id = vl.lot_id
left join public.portees po on po.id = vl.portee_id
left join public.animaux an on an.id = vl.animal_id;

create view public.v_export_mortalites with (security_invoker = true) as
select m.ferme_id, to_char(m.date_deces, 'DD/MM/YYYY') as "Date",
       coalesce('Lot ' || lo.code, 'Portée ' || po.code, an.code) as "Sujet",
       case when m.animal_id is not null then 'Reproducteur' when m.portee_id is not null then 'Sous la mère' else 'Engraissement' end as "Groupe",
       m.quantite as "Morts", coalesce(lv.libelle, m.cause_code) as "Cause présumée", m.age_jours as "Âge (jours)",
       m.observations as "Observations"
from public.mortalites m
left join public.lots lo on lo.id = m.lot_id
left join public.portees po on po.id = m.portee_id
left join public.animaux an on an.id = m.animal_id
left join public.listes_valeurs lv on lv.liste = 'cause_mortalite' and lv.code = m.cause_code and lv.organisation_id is null
where m.annule_le is null;

create view public.v_export_soins with (security_invoker = true) as
select i.ferme_id, to_char(i.date_intervention, 'DD/MM/YYYY') as "Date", coalesce(lv.libelle, i.type_code) as "Type",
       coalesce('Lot ' || lo.code, 'Portée ' || po.code, an.code, b.nom, 'Ferme') as "Sujet", i.nb_sujets as "Lapins",
       p.nom as "Produit", i.quantite_produit as "Quantité", p.unite_stock as "Unité", i.dose as "Dose",
       i.symptomes as "Symptômes", i.diagnostic as "Diagnostic", i.cout as "Coût (FCFA)",
       to_char(i.fin_delai_attente, 'DD/MM/YYYY') as "Vente interdite jusqu'au", to_char(i.date_rappel, 'DD/MM/YYYY') as "Rappel",
       pe.prenom || ' ' || pe.nom as "Intervenant"
from public.interventions_sanitaires i
left join public.lots lo on lo.id = i.lot_id
left join public.portees po on po.id = i.portee_id
left join public.animaux an on an.id = i.animal_id
left join public.batiments b on b.id = i.batiment_id
left join public.produits p on p.id = i.produit_id
left join public.personnel pe on pe.id = i.intervenant_id
left join public.listes_valeurs lv on lv.liste = 'type_intervention' and lv.code = i.type_code and lv.organisation_id is null
where i.annule_le is null;

revoke all on public.v_export_ventes, public.v_export_mortalites, public.v_export_soins from anon;
grant select on public.v_export_ventes, public.v_export_mortalites, public.v_export_soins to authenticated;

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
                           when 'stock' then 'v_export_stock' when 'ventes' then 'v_export_ventes'
                           when 'mortalites' then 'v_export_mortalites' when 'soins' then 'v_export_soins' end;
  v_cols text[]; v_lignes text;
begin
  if v_vue is null then
    raise exception 'JEU_INVALIDE: export attendu : reproducteurs, portees, lots, depenses, stock, ventes, mortalites ou soins'
      using errcode = 'P0001';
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
-- 4. Stockage privé des exports : <ferme_id>/<fichier>.csv
--    Dépôt et lecture par les membres de la ferme (le contenu a déjà été
--    filtré par leurs droits lors de l'export).
-- ---------------------------------------------------------------------
do $$
begin
  if to_regclass('storage.buckets') is not null then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('exports', 'exports', false, 10485760, array['text/csv'])
    on conflict (id) do nothing;
    execute $p$
      create policy exports_depot on storage.objects for insert to authenticated
      with check (bucket_id = 'exports' and lepus.est_membre(((storage.foldername(name))[1])::uuid))$p$;
    execute $p$
      create policy exports_lecture on storage.objects for select to authenticated
      using (bucket_id = 'exports' and lepus.est_membre(((storage.foldername(name))[1])::uuid))$p$;
  else
    raise notice 'Supabase Storage absent : stockage des exports non créé';
  end if;
end;
$$;

-- ---------------------------------------------------------------------
-- 5. Droits
-- ---------------------------------------------------------------------
revoke execute on function lepus.depense_avance(uuid), lepus.libelle_liste(uuid, text, text) from public, anon, authenticated;
revoke execute on function public.rpc_tableau_de_bord(uuid, date, date) from public, anon;
grant execute on function public.rpc_tableau_de_bord(uuid, date, date) to authenticated;
