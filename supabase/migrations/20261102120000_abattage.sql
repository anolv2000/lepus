-- =====================================================================
-- LEPUS 2 — Abattage, congélateur et vente des carcasses
--   * Un lot d'engraissement est « prêt pour l'abattage » quand sa dernière
--     pesée atteint le poids paramétré (poids_abattage, 2,5 kg vif par défaut) :
--     alerte d'information et tâche « Abattage du lot … ».
--   * L'abattage sort les lapins du lot (mouvement « abattage ») et met au
--     congélateur une carcasse par lapin, avec son poids et sa date limite
--     de conservation (conservation_carcasses, 180 jours par défaut).
--     Poids vif et poids des carcasses donnent le rendement ; le coût
--     (main-d'œuvre, sachets…) devient une dépense « Abattage et conditionnement ».
--     Un lot sous délai d'attente ne s'abat pas sans motif de dérogation.
--   * Vente « viande » : les carcasses sortent du congélateur à la validation,
--     la plus proche de sa date limite d'abord (jamais une carcasse périmée) ;
--     prix à la carcasse ou au kg. Une vente annulée remet les carcasses au congélateur.
--   * Pertes (carcasses abîmées ou périmées) et annulation d'un abattage
--     (tant qu'aucune de ses carcasses n'est sortie).
--   * Alertes de péremption des carcasses (même délai que les produits).
-- =====================================================================

insert into public.parametres (ferme_id, cle, valeur, unite, libelle) values
  (null, 'poids_abattage',          2.5, 'kg',    'Poids moyen vif à partir duquel un lot est prêt pour l''abattage'),
  (null, 'conservation_carcasses',  180, 'jours', 'Conservation des carcasses au congélateur (date limite)')
on conflict do nothing;

insert into public.listes_valeurs (organisation_id, liste, code, libelle, ordre) values
  (null, 'categorie_depense', 'abattage', 'Abattage et conditionnement', 9)
on conflict do nothing;

-- ---------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------
create table public.abattages (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  code text not null,
  date_abattage date not null,
  lot_id uuid not null,
  nombre smallint not null check (nombre > 0),
  poids_vif_kg numeric(9,3) check (poids_vif_kg > 0),
  poids_carcasses_kg numeric(9,3) not null check (poids_carcasses_kg > 0),
  date_limite date not null,
  cout numeric(14,0) check (cout >= 0),
  depense_id uuid,
  motif_derogation text,
  unique (ferme_id, id),
  unique (ferme_id, code),
  foreign key (ferme_id, lot_id) references public.lots(ferme_id, id),
  foreign key (ferme_id, depense_id) references public.depenses(ferme_id, id),
  check (poids_vif_kg is null or poids_vif_kg >= poids_carcasses_kg),
  check (date_limite >= date_abattage)
);
call lepus.ajouter_colonnes_communes('abattages');

create table public.carcasses (
  id uuid primary key default gen_random_uuid(),
  ferme_id uuid not null references public.fermes(id),
  abattage_id uuid not null,
  numero text not null,
  poids_kg numeric(7,3) not null check (poids_kg > 0),
  date_limite date not null,
  statut text not null default 'stock' check (statut in ('stock','vendue','perdue')),
  vente_ligne_id uuid,
  date_sortie date,
  motif_sortie text,
  unique (ferme_id, id),
  unique (ferme_id, numero),
  foreign key (ferme_id, abattage_id) references public.abattages(ferme_id, id),
  foreign key (ferme_id, vente_ligne_id) references public.vente_lignes(ferme_id, id),
  check ((statut = 'vendue') = (vente_ligne_id is not null)),
  check ((statut = 'stock') = (date_sortie is null))
);
call lepus.ajouter_colonnes_communes('carcasses');
create index carcasses_stock_idx on public.carcasses (ferme_id, date_limite) where statut = 'stock' and annule_le is null;
create index carcasses_vente_idx on public.carcasses (vente_ligne_id) where vente_ligne_id is not null;

alter table public.mouvements_effectif add column abattage_id uuid;
alter table public.mouvements_effectif
  add constraint mouvements_effectif_abattage_fk foreign key (ferme_id, abattage_id) references public.abattages(ferme_id, id);
alter table public.mouvements_effectif drop constraint mouvements_effectif_type_check;
alter table public.mouvements_effectif add constraint mouvements_effectif_type_check check (type in (
  'naissance','achat','sevrage','adoption','transfert','selection_reproducteur','mortalite','vente','reforme',
  'consommation','don','reprise_historique','ajustement_inventaire','abattage'));
alter table public.mouvements_effectif add constraint mouvements_effectif_abattage_ck
  check ((type = 'abattage') = (abattage_id is not null));

alter table public.vente_lignes drop constraint vente_lignes_type_produit_check;
alter table public.vente_lignes add constraint vente_lignes_type_produit_check check (type_produit in (
  'lapin_vif','reproducteur','carcasse','viande','fumier','peau','autre'));
alter table public.vente_lignes add column prix_au_kg boolean not null default false;
alter table public.vente_lignes add constraint vente_lignes_viande_ck
  check (type_produit <> 'viande' or quantite = trunc(quantite));

alter table public.taches drop constraint taches_type_check;
alter table public.taches add constraint taches_type_check check (type in (
  'palpation','mise_bas','controle_portee','pesee','sevrage','soin','stock','abattage','autre'));

alter table public.alertes drop constraint alertes_type_check;
alter table public.alertes add constraint alertes_type_check check (type in (
  'mortalite_anormale','mortalite_naissance','ecart_comptage','stock_bas','peremption','delai_attente',
  'rappel_soin','retard_palpation','retard_mise_bas','pesee_manquee','croissance_faible',
  'gestation_hors_fenetre','action_corrective_retard','sevrage_retard','pret_abattage','peremption_carcasses'));

-- Sécurité : lecture pour tous les membres, écriture par les fonctions seulement
alter table public.abattages enable row level security;
alter table public.carcasses enable row level security;
call lepus.politiques_ferme('abattages', array['proprietaire','administrateur','responsable_elevage','animalier',
                                               'agent_sante','comptable','consultation'], null);
call lepus.politiques_ferme('carcasses', array['proprietaire','administrateur','responsable_elevage','animalier',
                                               'agent_sante','comptable','consultation'], null);
revoke insert, update, delete, truncate on public.abattages, public.carcasses from authenticated;
grant select on public.abattages, public.carcasses to authenticated;
create trigger tg_abattages_journal after insert or update on public.abattages for each row execute function lepus.tg_journaliser();
create trigger tg_carcasses_journal after insert or update on public.carcasses for each row execute function lepus.tg_journaliser();
create trigger tg_abattages_sans_suppression before delete on public.abattages for each row execute function lepus.tg_interdire_suppression();
create trigger tg_carcasses_sans_suppression before delete on public.carcasses for each row execute function lepus.tg_interdire_suppression();

-- ---------------------------------------------------------------------
-- Vues
-- ---------------------------------------------------------------------
-- Effectif des lots : les lapins abattus (colonne ajoutée à la fin)
create or replace view public.v_effectif_lot
with (security_invoker = true) as
select l.ferme_id, l.id as lot_id, l.code, l.date_constitution, l.statut, l.objectif,
       coalesce(sum(s.delta) filter (where s.delta > 0), 0)::int                       as entrees,
       coalesce(-sum(s.delta) filter (where s.type = 'mortalite'), 0)::int            as morts,
       coalesce(-sum(s.delta) filter (where s.type = 'vente'), 0)::int                as vendus,
       coalesce(-sum(s.delta) filter (where s.type = 'transfert' and s.delta < 0), 0)::int as transferes,
       coalesce(-sum(s.delta) filter (where s.type = 'selection_reproducteur'), 0)::int as selectionnes,
       coalesce(-sum(s.delta) filter (where s.type in ('reforme','consommation','don')), 0)::int as autres_sorties,
       coalesce(sum(s.delta), 0)::int as effectif,
       case when coalesce(sum(s.delta) filter (where s.delta > 0), 0) = 0 then null
            else round(coalesce(-sum(s.delta) filter (where s.type = 'mortalite'), 0)::numeric
                       / sum(s.delta) filter (where s.delta > 0), 4) end as taux_mortalite,
       coalesce(-sum(s.delta) filter (where s.type = 'abattage'), 0)::int             as abattus
from public.lots l
left join public.v_mouvements_effectif_signes s on s.sujet_type = 'lot' and s.sujet_id = l.id
where l.annule_le is null
group by l.id;

-- Dernière pesée de chaque lot actif et seuil d'abattage
create view public.v_lots_abattage
with (security_invoker = true) as
select el.ferme_id, el.lot_id, el.code, el.effectif,
       dp.date_pesee as derniere_pesee, dp.poids_moyen_kg,
       coalesce(public.f_parametre(el.ferme_id, 'poids_abattage'), 2.5) as poids_abattage,
       coalesce(dp.poids_moyen_kg >= coalesce(public.f_parametre(el.ferme_id, 'poids_abattage'), 2.5), false) as pret
from public.v_effectif_lot el
left join lateral (
  select p.date_pesee, p.poids_moyen_kg from public.pesees p
  where p.lot_id = el.lot_id and p.annule_le is null
  order by p.date_pesee desc, p.cree_le desc limit 1
) dp on true
where el.statut = 'actif' and el.objectif = 'engraissement' and el.effectif > 0;

-- Abattages, avec rendement et carcasses restantes
create view public.v_abattages
with (security_invoker = true) as
select a.ferme_id, a.id as abattage_id, a.code, a.date_abattage, a.lot_id, l.code as lot_code, a.nombre,
       a.poids_vif_kg, a.poids_carcasses_kg,
       case when a.poids_vif_kg > 0 then round(a.poids_carcasses_kg / a.poids_vif_kg, 4) end as rendement,
       round(a.poids_carcasses_kg / a.nombre, 3) as poids_moyen_carcasse_kg,
       a.date_limite, a.cout, a.observations,
       count(c.id) filter (where c.statut = 'stock')::int as en_stock,
       coalesce(sum(c.poids_kg) filter (where c.statut = 'stock'), 0) as poids_en_stock_kg,
       count(c.id) filter (where c.statut = 'vendue')::int as vendues,
       count(c.id) filter (where c.statut = 'perdue')::int as perdues
from public.abattages a
join public.lots l on l.id = a.lot_id
left join public.carcasses c on c.abattage_id = a.id and c.annule_le is null
where a.annule_le is null
group by a.id, l.code;

-- Carcasses au congélateur, dans l'ordre de sortie (date limite la plus proche d'abord)
create view public.v_carcasses_stock
with (security_invoker = true) as
select c.ferme_id, c.id as carcasse_id, c.numero, c.poids_kg, c.date_limite, c.abattage_id, a.code as abattage_code,
       c.date_limite < current_date as perimee
from public.carcasses c
join public.abattages a on a.id = c.abattage_id
where c.statut = 'stock' and c.annule_le is null
order by c.date_limite, c.numero;

grant select on public.v_lots_abattage, public.v_abattages, public.v_carcasses_stock to authenticated;

-- ---------------------------------------------------------------------
-- Abattage d'un lot
--   p_abattage : {"lot_id", "date_abattage", "nombre", "poids_vif_kg"?,
--                 "poids_carcasses_kg"? | "poids_carcasses": [1.32, 1.28, …]?,
--                 "date_limite"?, "cout"?, "mode_paiement_code"?, "motif_derogation"?, "observations"?}
-- ---------------------------------------------------------------------
create or replace function public.rpc_enregistrer_abattage(p_operation_id uuid, p_ferme_id uuid, p_abattage jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_id uuid := gen_random_uuid(); v_lot record; v_code text; v_n int;
  v_date date := coalesce((p_abattage ->> 'date_abattage')::date, current_date);
  v_nombre int := (p_abattage ->> 'nombre')::int;
  v_vif numeric := nullif((p_abattage ->> 'poids_vif_kg')::numeric, 0);
  v_total numeric; v_poids numeric[]; v_limite date; v_cout numeric := coalesce((p_abattage ->> 'cout')::numeric, 0);
  v_mode text := coalesce(nullif(p_abattage ->> 'mode_paiement_code', ''), 'especes');
  v_derog text := nullif(btrim(p_abattage ->> 'motif_derogation'), ''); v_fin date; v_depense uuid; i int;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, lepus.roles('elevage_s'));

  select * into v_lot from public.lots where id = (p_abattage ->> 'lot_id')::uuid and ferme_id = p_ferme_id and annule_le is null;
  if v_lot.id is null then perform lepus.erreur('LOT_INTROUVABLE', 'lot introuvable dans cette ferme'); end if;
  if v_lot.statut <> 'actif' then perform lepus.erreur('LOT_CLOTURE', 'ce lot est clôturé ; créez un nouveau lot'); end if;
  if v_nombre is null or v_nombre < 1 then
    perform lepus.erreur('NOMBRE_INVALIDE', 'indiquez le nombre de lapins abattus');
  end if;

  -- Poids des carcasses : un poids par carcasse, ou le total réparti
  if jsonb_typeof(p_abattage -> 'poids_carcasses') = 'array' and jsonb_array_length(p_abattage -> 'poids_carcasses') > 0 then
    select array_agg(x::numeric) into v_poids from jsonb_array_elements_text(p_abattage -> 'poids_carcasses') x;
    if array_length(v_poids, 1) <> v_nombre then
      perform lepus.erreur('POIDS_CARCASSES', format('indiquez un poids pour chacune des %s carcasses', v_nombre));
    end if;
    if exists (select 1 from unnest(v_poids) p where p is null or p <= 0 or p > 10) then
      perform lepus.erreur('POIDS_CARCASSES', 'poids de carcasse invalide (en kg, entre 0 et 10)');
    end if;
    select sum(p) into v_total from unnest(v_poids) p;
  else
    v_total := (p_abattage ->> 'poids_carcasses_kg')::numeric;
    if v_total is null or v_total <= 0 then
      perform lepus.erreur('POIDS_CARCASSES', 'indiquez le poids total des carcasses (kg)');
    end if;
    v_poids := array_fill(round(v_total / v_nombre, 3), array[v_nombre]);
    v_poids[v_nombre] := v_total - round(v_total / v_nombre, 3) * (v_nombre - 1);
    if v_total / v_nombre > 10 then
      perform lepus.erreur('POIDS_CARCASSES', 'poids de carcasse invalide (en kg, entre 0 et 10)');
    end if;
  end if;
  if v_vif is not null and v_vif < v_total then
    perform lepus.erreur('POIDS_INCOHERENT', 'le poids vif doit être supérieur au poids des carcasses');
  end if;
  if v_cout < 0 then perform lepus.erreur('MONTANT_INVALIDE', 'le coût ne peut pas être négatif'); end if;
  if v_cout > 0 and not exists (select 1 from public.listes_valeurs where liste = 'mode_paiement' and code = v_mode and actif) then
    perform lepus.erreur('MODE_PAIEMENT_INCONNU', 'mode de paiement inconnu');
  end if;

  -- Délai d'attente d'un traitement : pas de viande pour la consommation
  select max(fin_delai_attente) into v_fin from public.interventions_sanitaires
  where annule_le is null and lot_id = v_lot.id and fin_delai_attente > v_date;
  if v_fin is not null then
    if v_derog is null then
      perform lepus.erreur('DELAI_ATTENTE',
        format('le lot %s a été traité : abattage pour la consommation interdit jusqu''au %s', v_lot.code, lepus.jj_mm_aaaa(v_fin)));
    end if;
    perform lepus.exiger_role(p_ferme_id, lepus.roles('elevage_v'));
  end if;

  perform lepus.reserver_effectif('lot', v_lot.id, v_date, v_nombre);
  v_limite := coalesce((p_abattage ->> 'date_limite')::date,
                       v_date + coalesce(public.f_parametre(p_ferme_id, 'conservation_carcasses'), 180)::int);
  if v_limite < v_date then perform lepus.erreur('DATE_LIMITE', 'la date limite précède la date d''abattage'); end if;

  -- Numéro AB-AAAA-NNN
  perform pg_advisory_xact_lock(hashtext('lepus_abattage_' || p_ferme_id::text));
  select coalesce(max(substring(code from '^AB-\d{4}-(\d+)$')::int), 0) + 1 into v_n
  from public.abattages where ferme_id = p_ferme_id and code like 'AB-' || to_char(v_date, 'YYYY') || '-%';
  v_code := format('AB-%s-%s', to_char(v_date, 'YYYY'), lpad(v_n::text, 3, '0'));

  if v_cout > 0 then
    insert into public.depenses (ferme_id, date_depense, mode_paiement_code, statut_paiement)
    values (p_ferme_id, v_date, v_mode, 'payee') returning id into v_depense;
    insert into public.depense_lignes (ferme_id, depense_id, categorie_code, nature, description, montant, lot_id)
    values (p_ferme_id, v_depense, 'abattage', 'charge',
            format('Abattage %s (lot %s, %s lapin(s))', v_code, v_lot.code, v_nombre), round(v_cout), v_lot.id);
  end if;

  insert into public.abattages (id, ferme_id, code, date_abattage, lot_id, nombre, poids_vif_kg, poids_carcasses_kg,
                                date_limite, cout, depense_id, motif_derogation, observations)
  values (v_id, p_ferme_id, v_code, v_date, v_lot.id, v_nombre, v_vif, v_total, v_limite,
          nullif(round(v_cout), 0), v_depense, v_derog, nullif(btrim(p_abattage ->> 'observations'), ''));
  insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_lot_id, abattage_id, motif)
  values (p_ferme_id, v_date, 'abattage', v_nombre, v_lot.id, v_id, v_derog);
  for i in 1 .. v_nombre loop
    insert into public.carcasses (ferme_id, abattage_id, numero, poids_kg, date_limite)
    values (p_ferme_id, v_id, format('%s-%s', v_code, lpad(i::text, 2, '0')), v_poids[i], v_limite);
  end loop;

  perform lepus.cloturer_lot_si_vide(v_lot.id, v_date);
  perform lepus.clore_taches('lot', v_lot.id, array['abattage']);
  update public.alertes set statut = 'resolue', resolue_le = now(), resolue_par = lepus.utilisateur()
  where ferme_id = p_ferme_id and type = 'pret_abattage' and objet_id = v_lot.id and statut in ('active', 'vue')
    and lepus.effectif('lot', v_lot.id, null) = 0;

  return lepus.terminer_operation(p_operation_id, 'rpc_enregistrer_abattage',
    jsonb_build_object('abattage_id', v_id, 'code', v_code, 'carcasses', v_nombre, 'poids_carcasses_kg', v_total,
                       'rendement', case when v_vif > 0 then round(v_total / v_vif, 4) end, 'date_limite', v_limite,
                       'reste_lot', lepus.effectif('lot', v_lot.id, null)));
end;
$$;

-- ---------------------------------------------------------------------
-- Carcasses abîmées ou périmées : sortie du congélateur (les plus anciennes d'abord)
-- ---------------------------------------------------------------------
create or replace function public.rpc_perte_carcasses(
  p_operation_id uuid, p_abattage_id uuid, p_nombre integer, p_motif text, p_date date default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_a record; v_dispo int; v_date date := coalesce(p_date, current_date);
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  select * into v_a from public.abattages where id = p_abattage_id and annule_le is null;
  if v_a.id is null then perform lepus.erreur('ABATTAGE_INTROUVABLE', 'abattage introuvable'); end if;
  perform lepus.exiger_role(v_a.ferme_id, lepus.roles('stock_s'));
  if nullif(btrim(p_motif), '') is null then perform lepus.erreur('MOTIF_REQUIS', 'le motif de la perte est obligatoire'); end if;
  if v_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date ne peut pas être dans le futur'); end if;
  select count(*) into v_dispo from public.carcasses where abattage_id = p_abattage_id and statut = 'stock' and annule_le is null;
  if p_nombre is null or p_nombre < 1 or p_nombre > v_dispo then
    perform lepus.erreur('NOMBRE_INVALIDE', format('il reste %s carcasse(s) de cet abattage au congélateur', v_dispo));
  end if;
  update public.carcasses set statut = 'perdue', date_sortie = v_date, motif_sortie = btrim(p_motif)
  where id in (select id from public.carcasses where abattage_id = p_abattage_id and statut = 'stock' and annule_le is null
               order by date_limite, numero limit p_nombre);
  return lepus.terminer_operation(p_operation_id, 'rpc_perte_carcasses',
    jsonb_build_object('abattage_id', p_abattage_id, 'perdues', p_nombre, 'reste', v_dispo - p_nombre));
end;
$$;

-- ---------------------------------------------------------------------
-- Annulation d'un abattage saisi par erreur (aucune carcasse sortie)
-- ---------------------------------------------------------------------
create or replace function public.rpc_annuler_abattage(p_operation_id uuid, p_abattage_id uuid, p_motif text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_a record;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  select * into v_a from public.abattages where id = p_abattage_id and annule_le is null for update;
  if v_a.id is null then perform lepus.erreur('ABATTAGE_INTROUVABLE', 'abattage introuvable ou déjà annulé'); end if;
  perform lepus.exiger_role(v_a.ferme_id, lepus.roles('elevage_v'));
  if nullif(btrim(p_motif), '') is null then perform lepus.erreur('MOTIF_REQUIS', 'le motif d''annulation est obligatoire'); end if;
  if exists (select 1 from public.carcasses where abattage_id = p_abattage_id and statut <> 'stock' and annule_le is null) then
    perform lepus.erreur('CARCASSES_SORTIES',
      'des carcasses de cet abattage sont déjà vendues ou perdues : annulez d''abord ces ventes');
  end if;

  update public.carcasses set annule_le = now(), annule_par = lepus.utilisateur(), motif_annulation = btrim(p_motif)
  where abattage_id = p_abattage_id and annule_le is null;
  update public.mouvements_effectif set annule_le = now(), annule_par = lepus.utilisateur(), motif_annulation = btrim(p_motif)
  where abattage_id = p_abattage_id and annule_le is null;
  if v_a.depense_id is not null then
    update public.depense_lignes set annule_le = now(), annule_par = lepus.utilisateur(), motif_annulation = btrim(p_motif)
    where depense_id = v_a.depense_id and annule_le is null;
    update public.depenses set annule_le = now(), annule_par = lepus.utilisateur(), motif_annulation = btrim(p_motif)
    where id = v_a.depense_id and annule_le is null;
  end if;
  update public.abattages set annule_le = now(), annule_par = lepus.utilisateur(), motif_annulation = btrim(p_motif)
  where id = p_abattage_id;
  update public.lots set statut = 'actif', date_cloture = null
  where id = v_a.lot_id and statut = 'cloture' and lepus.effectif('lot', v_a.lot_id, null) > 0;

  return lepus.terminer_operation(p_operation_id, 'rpc_annuler_abattage',
    jsonb_build_object('abattage_id', p_abattage_id, 'lapins_revenus', v_a.nombre));
end;
$$;

revoke execute on function public.rpc_enregistrer_abattage(uuid, uuid, jsonb),
                           public.rpc_perte_carcasses(uuid, uuid, integer, text, date),
                           public.rpc_annuler_abattage(uuid, uuid, text) from public, anon;
grant execute on function public.rpc_enregistrer_abattage(uuid, uuid, jsonb),
                          public.rpc_perte_carcasses(uuid, uuid, integer, text, date),
                          public.rpc_annuler_abattage(uuid, uuid, text) to authenticated;

-- ---------------------------------------------------------------------
-- Fonctions existantes complétées (copie de leur dernière version)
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
           coalesce(public.f_parametre(p_ferme_id, 'poids_abattage'), 2.5)                 as poids_abattage,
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

  union all
  -- 11. Lot prêt pour l'abattage (dernière pesée au poids paramétré)
  select 'pret_abattage', 'info', 'lot', la.lot_id,
         format('Lot %s : %s kg en moyenne le %s (seuil %s kg), %s lapin(s) prêts pour l''abattage',
                la.code, trim_scale(la.poids_moyen_kg), lepus.jj_mm_aaaa(la.derniere_pesee), trim_scale(la.poids_abattage), la.effectif)
  from public.v_lots_abattage la
  where la.ferme_id = p_ferme_id and la.pret

  union all
  -- 12. Carcasses au congélateur proches de leur date limite ou périmées
  select 'peremption_carcasses', case when c.date_limite < p_date then 'critique' else 'attention' end, 'abattage', c.abattage_id,
         case when c.date_limite < p_date
              then format('Congélateur : %s carcasse(s) de l''abattage %s périmée(s) depuis le %s. Enregistrez la perte.',
                          count(*), a.code, lepus.jj_mm_aaaa(c.date_limite))
              else format('Congélateur : %s carcasse(s) de l''abattage %s à vendre avant le %s',
                          count(*), a.code, lepus.jj_mm_aaaa(c.date_limite)) end
  from public.carcasses c
  join public.abattages a on a.id = c.abattage_id
  cross join p
  where c.ferme_id = p_ferme_id and c.statut = 'stock' and c.annule_le is null
    and c.date_limite <= p_date + p.peremption
  group by c.abattage_id, a.code, c.date_limite
$$;

create or replace function lepus.controle_quotidien(p_ferme_id uuid, p_date date default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_date date := coalesce(p_date, (select (now() at time zone fuseau_horaire)::date from public.fermes where id = p_ferme_id));
  v_types constant text[] := array['retard_palpation','retard_mise_bas','pesee_manquee','sevrage_retard','stock_bas',
                                   'peremption','rappel_soin','delai_attente','croissance_faible','action_corrective_retard',
                                   'pret_abattage','peremption_carcasses'];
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
  -- Lots prêts pour l'abattage
  for r in select la.lot_id, la.code from public.v_lots_abattage la where la.ferme_id = p_ferme_id and la.pret loop
    if not exists (select 1 from public.taches t where t.objet_id = r.lot_id and t.type = 'abattage' and t.statut = 'a_faire') then
      perform lepus.creer_tache(p_ferme_id, 'Abattage du lot ' || r.code, 'abattage', v_date, 'lot', r.lot_id);
    end if;
  end loop;
  select count(*) - v_taches_avant into v_taches from public.taches where ferme_id = p_ferme_id;

  return jsonb_build_object('ferme_id', p_ferme_id, 'date', v_date, 'alertes_nouvelles', v_nouvelles,
                            'alertes_mises_a_jour', v_maj, 'alertes_resolues', v_resolues, 'taches_creees', v_taches);
end;
$$;

create or replace function public.rpc_modifier_parametre(p_ferme_id uuid, p_cle text, p_valeur numeric)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_defaut record; v_valeur numeric;
begin
  perform lepus.exiger_role(p_ferme_id, array['proprietaire','administrateur']);
  select * into v_defaut from public.parametres where ferme_id is null and cle = p_cle;
  if v_defaut.id is null then perform lepus.erreur('PARAMETRE_INCONNU', 'paramètre inconnu : ' || coalesce(p_cle, '')); end if;
  v_valeur := coalesce(p_valeur, v_defaut.valeur);   -- null = revenir à la valeur standard

  if v_defaut.unite = 'jours' and (v_valeur <> trunc(v_valeur) or v_valeur < 1 or v_valeur > 730) then
    perform lepus.erreur('VALEUR_INVALIDE', 'nombre de jours entier attendu, entre 1 et 730');
  elsif v_defaut.unite = 'lapins' and (v_valeur <> trunc(v_valeur) or v_valeur < 1 or v_valeur > 1000) then
    perform lepus.erreur('VALEUR_INVALIDE', 'nombre de lapins entier attendu, entre 1 et 1000');
  elsif v_defaut.unite = 'kg' and (v_valeur <= 0 or v_valeur > 20) then
    perform lepus.erreur('VALEUR_INVALIDE', 'poids attendu en kg, supérieur à 0 et jusqu''à 20');
  elsif v_defaut.unite = 'ratio' and (v_valeur < 0 or v_valeur >= 1
                                      or (v_valeur = 0 and p_cle not in ('taux_cotisation_salariale', 'taux_impot_salaire'))) then
    perform lepus.erreur('VALEUR_INVALIDE', 'pourcentage attendu, supérieur à 0 et inférieur à 100 %');
  end if;

  insert into public.parametres (ferme_id, cle, valeur, unite, libelle)
  values (p_ferme_id, p_cle, v_valeur, v_defaut.unite, v_defaut.libelle)
  on conflict (ferme_id, cle) do update set valeur = excluded.valeur;

  -- Cohérence : la durée de gestation est dans la fenêtre de mise bas
  if public.f_parametre(p_ferme_id, 'fenetre_mise_bas_min') > public.f_parametre(p_ferme_id, 'duree_gestation')
     or public.f_parametre(p_ferme_id, 'duree_gestation') > public.f_parametre(p_ferme_id, 'fenetre_mise_bas_max') then
    perform lepus.erreur('PARAMETRES_INCOHERENTS',
      format('la durée de gestation (%s j) doit être comprise dans la fenêtre de mise bas (%s à %s j)',
             public.f_parametre(p_ferme_id, 'duree_gestation'), public.f_parametre(p_ferme_id, 'fenetre_mise_bas_min'),
             public.f_parametre(p_ferme_id, 'fenetre_mise_bas_max')));
  end if;

  return jsonb_build_object('cle', p_cle, 'valeur', v_valeur, 'standard', v_valeur = v_defaut.valeur);
end;
$$;

create or replace function public.rpc_enregistrer_vente(p_operation_id uuid, p_ferme_id uuid, p_vente jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_id uuid := gen_random_uuid(); v_code text; v_n int; v_client uuid; v_l jsonb; v_montant numeric;
  v_date date := coalesce((p_vente ->> 'date_vente')::date, current_date);
  v_valider boolean := coalesce((p_vente ->> 'valider')::boolean, true);
  v_validation jsonb; v_enc jsonb := p_vente -> 'encaissement'; v_total numeric; v_encaisse numeric := 0;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, lepus.roles('finance_s'));
  if v_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date ne peut pas être dans le futur'); end if;
  if jsonb_typeof(p_vente -> 'lignes') is distinct from 'array' or jsonb_array_length(p_vente -> 'lignes') = 0 then
    perform lepus.erreur('LIGNES_REQUISES', 'une vente doit avoir au moins une ligne');
  end if;

  if p_vente ? 'client_id' then
    select id into v_client from public.tiers
    where id = (p_vente ->> 'client_id')::uuid
      and organisation_id = (select organisation_id from public.fermes where id = p_ferme_id);
    if v_client is null then perform lepus.erreur('CLIENT_INTROUVABLE', 'client introuvable'); end if;
  elsif nullif(btrim(p_vente ->> 'client_nom'), '') is not null then
    v_client := lepus.tiers_par_nom((select organisation_id from public.fermes where id = p_ferme_id),
                                    p_vente ->> 'client_nom', p_vente ->> 'client_telephone', true, false);
  end if;

  -- Numéro V-AAAA-NNNN : suivant de l'année (annulées comprises, un numéro n'est jamais réutilisé)
  perform pg_advisory_xact_lock(hashtext('lepus_vente_' || p_ferme_id::text));
  select coalesce(max(substring(code from '^V-\d{4}-(\d+)$')::int), 0) + 1 into v_n
  from public.ventes where ferme_id = p_ferme_id and code like 'V-' || to_char(v_date, 'YYYY') || '-%';
  v_code := format('V-%s-%s', to_char(v_date, 'YYYY'), lpad(v_n::text, 4, '0'));

  insert into public.ventes (id, ferme_id, code, date_vente, client_id, observations)
  values (v_id, p_ferme_id, v_code, v_date, v_client, nullif(btrim(p_vente ->> 'observations'), ''));

  for v_l in select * from jsonb_array_elements(p_vente -> 'lignes') loop
    v_montant := coalesce((v_l ->> 'montant')::numeric,
                          round((v_l ->> 'quantite')::numeric * (v_l ->> 'prix_unitaire')::numeric));
    if v_montant is null then
      perform lepus.erreur('MONTANT_REQUIS', 'indiquez le prix ou le montant de chaque ligne');
    end if;
    insert into public.vente_lignes (ferme_id, vente_id, type_produit, lot_id, portee_id, animal_id, quantite,
                                     poids_total_kg, prix_unitaire, montant, prix_au_kg)
    values (p_ferme_id, v_id, v_l ->> 'type_produit', (v_l ->> 'lot_id')::uuid, (v_l ->> 'portee_id')::uuid,
            (v_l ->> 'animal_id')::uuid, (v_l ->> 'quantite')::numeric, (v_l ->> 'poids_total_kg')::numeric,
            (v_l ->> 'prix_unitaire')::numeric, round(v_montant), coalesce((v_l ->> 'prix_au_kg')::boolean, false));
  end loop;
  if v_valider then
    v_validation := public.rpc_valider_vente(gen_random_uuid(), v_id, p_vente ->> 'motif_derogation');
    if coalesce((v_enc ->> 'montant')::numeric, 0) > 0 then
      perform public.rpc_encaisser(gen_random_uuid(), p_ferme_id, (v_enc ->> 'montant')::numeric,
                                   coalesce(v_enc ->> 'mode_paiement_code', 'especes'), v_date, v_id, 'vente',
                                   null, v_enc ->> 'reference');
      v_encaisse := (v_enc ->> 'montant')::numeric;
    end if;
  elsif coalesce((v_enc ->> 'montant')::numeric, 0) > 0 then
    perform lepus.erreur('VENTE_NON_VALIDEE', 'une vente en brouillon ne peut pas être encaissée');
  end if;
  -- Total après validation : le poids réel des carcasses fixe le montant d'une ligne au kg
  select sum(montant) into v_total from public.vente_lignes where vente_id = v_id and annule_le is null;

  return lepus.terminer_operation(p_operation_id, 'rpc_enregistrer_vente',
    jsonb_build_object('vente_id', v_id, 'code', v_code, 'montant', v_total,
                       'statut', case when v_valider then 'validee' else 'brouillon' end,
                       'lapins_sortis', coalesce((v_validation ->> 'lapins_sortis')::int, 0),
                       'encaisse', v_encaisse, 'reste_du', case when v_valider then v_total - v_encaisse end));
end;
$$;

create or replace function public.rpc_valider_vente(
  p_operation_id uuid, p_vente_id uuid, p_motif_derogation text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_v record; v_l record; v_type text; v_sujet uuid; v_fin date; v_n int := 0;
        v_dispo int; v_poids numeric; v_carcasses int := 0;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  select * into v_v from public.ventes where id = p_vente_id and annule_le is null for update;
  if v_v.id is null then perform lepus.erreur('VENTE_INTROUVABLE', 'vente introuvable'); end if;
  perform lepus.exiger_role(v_v.ferme_id, lepus.roles('finance_s'));
  if v_v.statut <> 'brouillon' then perform lepus.erreur('VENTE_DEJA_TRAITEE', 'cette vente n''est plus en brouillon'); end if;
  if not exists (select 1 from public.vente_lignes where vente_id = p_vente_id and annule_le is null) then
    perform lepus.erreur('LIGNES_REQUISES', 'la vente ne contient aucune ligne');
  end if;
  if nullif(btrim(p_motif_derogation), '') is not null then
    perform lepus.exiger_role(v_v.ferme_id, lepus.roles('finance_v'));
  end if;

  for v_l in select * from public.vente_lignes where vente_id = p_vente_id and annule_le is null
             and type_produit in ('lapin_vif','reproducteur','carcasse') loop
    v_type := case when v_l.lot_id is not null then 'lot' when v_l.portee_id is not null then 'portee' else 'animal' end;
    v_sujet := coalesce(v_l.lot_id, v_l.portee_id, v_l.animal_id);
    -- Délai d'attente d'un médicament (vente pour la consommation)
    select max(fin_delai_attente) into v_fin from public.interventions_sanitaires
    where annule_le is null and fin_delai_attente > v_v.date_vente
      and (lot_id = v_sujet or portee_id = v_sujet or animal_id = v_sujet);
    if v_fin is not null and v_l.type_produit <> 'reproducteur' and nullif(btrim(p_motif_derogation), '') is null then
      perform lepus.erreur('DELAI_ATTENTE',
        format('%s a été traité(e) : vente pour la consommation interdite jusqu''au %s',
               lepus.libelle_sujet(v_type, v_sujet), lepus.jj_mm_aaaa(v_fin)));
    end if;
    perform lepus.reserver_effectif(v_type, v_sujet, v_v.date_vente, v_l.quantite::int);
    insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_lot_id, source_portee_id,
                                            source_animal_id, vente_ligne_id, motif)
    values (v_v.ferme_id, v_v.date_vente, 'vente', v_l.quantite::int, v_l.lot_id, v_l.portee_id, v_l.animal_id, v_l.id,
            nullif(btrim(p_motif_derogation), ''));
    if v_type = 'animal' then
      update public.animaux set statut = 'vendu', date_sortie = v_v.date_vente where id = v_sujet;
      perform lepus.liberer_cage('animal', v_sujet, v_v.date_vente);
    elsif v_type = 'lot' then
      perform lepus.cloturer_lot_si_vide(v_sujet, v_v.date_vente);
    end if;
    v_n := v_n + v_l.quantite::int;
  end loop;

  -- Viande : carcasses du congélateur, la plus proche de sa date limite d'abord (jamais périmée)
  for v_l in select * from public.vente_lignes where vente_id = p_vente_id and annule_le is null and type_produit = 'viande' loop
    select count(*) into v_dispo from public.carcasses
    where ferme_id = v_v.ferme_id and statut = 'stock' and annule_le is null and date_limite >= v_v.date_vente;
    if v_dispo < v_l.quantite then
      perform lepus.erreur('STOCK_CARCASSES', format('il ne reste que %s carcasse(s) au congélateur', v_dispo));
    end if;
    update public.carcasses set statut = 'vendue', vente_ligne_id = v_l.id, date_sortie = v_v.date_vente
    where id in (select id from public.carcasses
                 where ferme_id = v_v.ferme_id and statut = 'stock' and annule_le is null and date_limite >= v_v.date_vente
                 order by date_limite, numero limit v_l.quantite::int for update);
    select sum(poids_kg) into v_poids from public.carcasses where vente_ligne_id = v_l.id;
    update public.vente_lignes
    set poids_total_kg = v_poids,
        montant = case when prix_au_kg and prix_unitaire is not null then round(v_poids * prix_unitaire) else montant end
    where id = v_l.id;
    v_carcasses := v_carcasses + v_l.quantite::int;
  end loop;

  update public.ventes set statut = 'validee', valide_le = now(), valide_par = lepus.utilisateur() where id = p_vente_id;
  return lepus.terminer_operation(p_operation_id, 'rpc_valider_vente',
    jsonb_build_object('vente_id', p_vente_id, 'lapins_sortis', v_n, 'carcasses_sorties', v_carcasses,
                       'montant', (select sum(montant) from public.vente_lignes where vente_id = p_vente_id and annule_le is null)));
end;
$$;

create or replace function public.rpc_annuler_vente(p_operation_id uuid, p_vente_id uuid, p_motif text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_v record; v_encaisse numeric;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  select * into v_v from public.ventes where id = p_vente_id and annule_le is null for update;
  if v_v.id is null then perform lepus.erreur('VENTE_INTROUVABLE', 'vente introuvable'); end if;
  perform lepus.exiger_role(v_v.ferme_id, lepus.roles('finance_v'));
  if nullif(btrim(p_motif), '') is null then perform lepus.erreur('MOTIF_REQUIS', 'le motif d''annulation est obligatoire'); end if;

  update public.mouvements_effectif m set annule_le = now(), annule_par = lepus.utilisateur(), motif_annulation = p_motif
  from public.vente_lignes l
  where l.vente_id = p_vente_id and m.vente_ligne_id = l.id and m.annule_le is null;
  update public.animaux a set statut = 'actif', date_sortie = null
  from public.vente_lignes l where l.vente_id = p_vente_id and l.animal_id = a.id and a.statut = 'vendu';
  update public.lots lo set statut = 'actif', date_cloture = null
  from public.vente_lignes l where l.vente_id = p_vente_id and l.lot_id = lo.id and lo.statut = 'cloture'
    and lepus.effectif('lot', lo.id, null) > 0;
  -- Les carcasses vendues reviennent au congélateur
  update public.carcasses c set statut = 'stock', vente_ligne_id = null, date_sortie = null
  from public.vente_lignes l where l.vente_id = p_vente_id and c.vente_ligne_id = l.id;
  update public.ventes set statut = 'annulee', annule_le = now(), annule_par = lepus.utilisateur(), motif_annulation = p_motif
  where id = p_vente_id;

  select coalesce(sum(montant), 0) into v_encaisse from public.encaissements where vente_id = p_vente_id and annule_le is null;
  return lepus.terminer_operation(p_operation_id, 'rpc_annuler_vente',
    jsonb_build_object('vente_id', p_vente_id, 'montant_encaisse_a_rembourser', v_encaisse));
end;
$$;

create or replace view public.v_export_ventes with (security_invoker = true) as
select v.ferme_id, v.code as "Vente", to_char(v.date_vente, 'DD/MM/YYYY') as "Date", t.nom as "Client",
       case vl.type_produit when 'lapin_vif' then 'Lapins vivants' when 'reproducteur' then 'Reproducteur'
            when 'carcasse' then 'Carcasses' when 'viande' then 'Viande (congélateur)' when 'fumier' then 'Fumier' when 'peau' then 'Peaux' else 'Autre' end as "Produit",
       coalesce('Lot ' || lo.code, po.code, an.code) as "Origine", vl.quantite as "Quantité",
       vl.poids_total_kg as "Poids (kg)", vl.prix_unitaire as "Prix unitaire", vl.montant as "Montant (FCFA)",
       case v.statut when 'validee' then 'Validée' when 'annulee' then 'Annulée' else 'Brouillon' end as "Statut"
from public.ventes v
join public.vente_lignes vl on vl.vente_id = v.id and vl.annule_le is null
left join public.tiers t on t.id = v.client_id
left join public.lots lo on lo.id = vl.lot_id
left join public.portees po on po.id = vl.portee_id
left join public.animaux an on an.id = vl.animal_id;

