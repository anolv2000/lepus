-- =====================================================================
-- LEPUS 2 — Migration 8 : ventes et dépenses (phase 3, étape 5a)
--
--   * Clients et fournisseurs : création à la volée, réutilisation par nom
--     (une seule fiche par nom dans l'organisation).
--   * Vente en une saisie : vente + lignes + validation (sortie des lapins)
--     + paiement reçu, dans une seule transaction (tout ou rien), avec un
--     numéro V-AAAA-NNNN attribué par la base.
--   * Règlement d'une dépense enregistrée « à payer ».
--   * Vues de lecture pour les écrans : v_ventes, v_depense_lignes.
-- Aucune donnée n'est supprimée ; les tables existantes ne changent pas.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Clients et fournisseurs
-- ---------------------------------------------------------------------
create or replace function lepus.tiers_par_nom(
  p_organisation_id uuid, p_nom text, p_telephone text, p_client boolean, p_fournisseur boolean)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare v_id uuid;
begin
  if nullif(btrim(p_nom), '') is null then perform lepus.erreur('NOM_REQUIS', 'le nom est obligatoire'); end if;
  select id into v_id from public.tiers
  where organisation_id = p_organisation_id and lepus.normaliser(nom) = lepus.normaliser(p_nom)
  for update;
  if v_id is null then
    insert into public.tiers (organisation_id, nom, est_client, est_fournisseur, telephone)
    values (p_organisation_id, btrim(p_nom), p_client, p_fournisseur, nullif(btrim(p_telephone), ''))
    returning id into v_id;
  else
    update public.tiers
    set est_client = est_client or p_client, est_fournisseur = est_fournisseur or p_fournisseur,
        telephone = coalesce(telephone, nullif(btrim(p_telephone), '')), actif = true
    where id = v_id;
  end if;
  return v_id;
end;
$$;

create or replace function public.rpc_tiers(
  p_ferme_id uuid, p_nom text, p_telephone text default null, p_client boolean default false,
  p_fournisseur boolean default false)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform lepus.exiger_role(p_ferme_id, lepus.roles('finance_s'));
  if not (p_client or p_fournisseur) then
    perform lepus.erreur('TYPE_TIERS_REQUIS', 'indiquez s''il s''agit d''un client ou d''un fournisseur');
  end if;
  return lepus.tiers_par_nom((select organisation_id from public.fermes where id = p_ferme_id),
                             p_nom, p_telephone, p_client, p_fournisseur);
end;
$$;

-- ---------------------------------------------------------------------
-- 2. Vente en une saisie
-- p_vente = {"date_vente": "…", "client_id": "…" | "client_nom": "…", "client_telephone": "…",
--            "lignes": [{"type_produit": "lapin_vif", "lot_id"|"portee_id"|"animal_id": "…",
--                        "quantite": 3, "poids_total_kg": 6.5, "prix_unitaire": 4500, "montant": 13500}],
--            "valider": true, "motif_derogation": "…",
--            "encaissement": {"montant": 10000, "mode_paiement_code": "especes", "reference": "…"}}
-- ---------------------------------------------------------------------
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
                                     poids_total_kg, prix_unitaire, montant)
    values (p_ferme_id, v_id, v_l ->> 'type_produit', (v_l ->> 'lot_id')::uuid, (v_l ->> 'portee_id')::uuid,
            (v_l ->> 'animal_id')::uuid, (v_l ->> 'quantite')::numeric, (v_l ->> 'poids_total_kg')::numeric,
            (v_l ->> 'prix_unitaire')::numeric, round(v_montant));
  end loop;
  select sum(montant) into v_total from public.vente_lignes where vente_id = v_id;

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

  return lepus.terminer_operation(p_operation_id, 'rpc_enregistrer_vente',
    jsonb_build_object('vente_id', v_id, 'code', v_code, 'montant', v_total,
                       'statut', case when v_valider then 'validee' else 'brouillon' end,
                       'lapins_sortis', coalesce((v_validation ->> 'lapins_sortis')::int, 0),
                       'encaisse', v_encaisse, 'reste_du', case when v_valider then v_total - v_encaisse end));
end;
$$;

-- ---------------------------------------------------------------------
-- 3. Règlement d'une dépense enregistrée « à payer »
-- ---------------------------------------------------------------------
create or replace function public.rpc_regler_depense(
  p_operation_id uuid, p_ferme_id uuid, p_depense_id uuid, p_mode_paiement_code text, p_date date default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_statut text; v_date date := coalesce(p_date, current_date);
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, lepus.roles('finance_s'));
  select statut_paiement into v_statut from public.depenses
  where id = p_depense_id and ferme_id = p_ferme_id and annule_le is null for update;
  if v_statut is null then perform lepus.erreur('DEPENSE_INTROUVABLE', 'dépense introuvable dans cette ferme'); end if;
  if v_statut = 'payee' then perform lepus.erreur('DEPENSE_DEJA_PAYEE', 'cette dépense est déjà payée'); end if;
  if v_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date ne peut pas être dans le futur'); end if;
  if not exists (select 1 from public.listes_valeurs where liste = 'mode_paiement' and code = p_mode_paiement_code and actif) then
    perform lepus.erreur('MODE_PAIEMENT_INVALIDE', 'mode de paiement inconnu');
  end if;

  update public.depenses
  set statut_paiement = 'payee', mode_paiement_code = p_mode_paiement_code,
      observations = concat_ws(' ', observations, 'Réglée le ' || lepus.jj_mm_aaaa(v_date) || '.')
  where id = p_depense_id;

  return lepus.terminer_operation(p_operation_id, 'rpc_regler_depense',
    jsonb_build_object('depense_id', p_depense_id, 'statut_paiement', 'payee'));
end;
$$;

-- ---------------------------------------------------------------------
-- 3b. Correction : une ligne de dépense SANS produit (transport, main-d'œuvre…)
--     échouait (« record v_prod is not assigned yet »). Fonction de la
--     migration 4 reprise à l'identique, seul le type de v_prod change.
-- ---------------------------------------------------------------------
create or replace function public.rpc_enregistrer_depense(p_operation_id uuid, p_ferme_id uuid, p_depense jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_dep uuid := gen_random_uuid(); v_l jsonb; v_ligne uuid; v_prod public.produits%rowtype;
  v_qte_stock numeric; v_lf uuid; v_nature text; v_date date := coalesce((p_depense ->> 'date_depense')::date, current_date);
  v_lignes jsonb := '[]'; v_qte numeric; v_prix numeric;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, lepus.roles('finance_s'));
  if jsonb_typeof(p_depense -> 'lignes') <> 'array' or jsonb_array_length(p_depense -> 'lignes') = 0 then
    perform lepus.erreur('LIGNES_REQUISES', 'une dépense doit avoir au moins une ligne');
  end if;

  insert into public.depenses (id, ferme_id, date_depense, fournisseur_id, reference_facture, mode_paiement_code,
                               statut_paiement, justificatif, observations, ancien_id)
  values (v_dep, p_ferme_id, v_date, (p_depense ->> 'fournisseur_id')::uuid, p_depense ->> 'reference_facture',
          coalesce(p_depense ->> 'mode_paiement_code', 'especes'), coalesce(p_depense ->> 'statut_paiement', 'payee'),
          p_depense ->> 'justificatif', p_depense ->> 'observations', p_depense ->> 'ancien_id');

  for v_l in select * from jsonb_array_elements(p_depense -> 'lignes') loop
    if v_l ->> 'categorie_code' = 'personnel' then
      perform lepus.erreur('CATEGORIE_RESERVEE', 'les salaires s''enregistrent par la paie, pas comme dépense');
    end if;
    v_nature := coalesce(v_l ->> 'nature',
                         case when v_l ->> 'categorie_code' in ('construction','achat_animaux') then 'investissement'
                              else 'charge' end);
    v_prod := null; v_qte := (v_l ->> 'quantite')::numeric; v_prix := (v_l ->> 'prix_unitaire')::numeric;
    if v_l ? 'produit_id' then
      select * into v_prod from public.produits where id = (v_l ->> 'produit_id')::uuid and ferme_id = p_ferme_id;
      if v_prod.id is null then perform lepus.erreur('PRODUIT_INTROUVABLE', 'produit introuvable dans cette ferme'); end if;
    end if;

    insert into public.depense_lignes (ferme_id, depense_id, categorie_code, nature, produit_id, description,
                                       quantite, unite, prix_unitaire, montant, lot_id, batiment_id)
    values (p_ferme_id, v_dep, v_l ->> 'categorie_code', v_nature, v_prod.id,
            coalesce(v_l ->> 'description', v_prod.nom, v_l ->> 'categorie_code'),
            v_qte, coalesce(v_l ->> 'unite', v_prod.unite_achat, v_prod.unite_stock), v_prix,
            (v_l ->> 'montant')::numeric, (v_l ->> 'lot_id')::uuid, (v_l ->> 'batiment_id')::uuid)
    returning id into v_ligne;

    v_lf := null;
    if v_prod.id is not null and v_prod.stockable then
      -- Conversion unité d'achat → unité de stock (sac de 25 kg → kg)
      v_qte_stock := case when v_prod.unite_achat is not null and coalesce(v_l ->> 'unite', v_prod.unite_achat) = v_prod.unite_achat
                          then v_qte * v_prod.facteur_achat else v_qte end;
      if v_prod.suivi_peremption or v_l ? 'numero_lot' then
        if nullif(v_l ->> 'numero_lot', '') is null then
          perform lepus.erreur('LOT_FABRICATION_OBLIGATOIRE',
            format('indiquez le numéro de lot et la péremption de « %s »', v_prod.nom));
        end if;
        insert into public.lots_fabrication (ferme_id, produit_id, numero_lot, date_peremption)
        values (p_ferme_id, v_prod.id, v_l ->> 'numero_lot', (v_l ->> 'date_peremption')::date)
        on conflict (produit_id, numero_lot) do update set date_peremption = coalesce(excluded.date_peremption, public.lots_fabrication.date_peremption)
        returning id into v_lf;
      end if;
      insert into public.mouvements_stock (ferme_id, date_mouvement, produit_id, lot_fabrication_id, type, quantite,
                                           cout_unitaire, valeur, depense_ligne_id)
      values (p_ferme_id, v_date, v_prod.id, v_lf, 'entree', v_qte_stock,
              round((v_l ->> 'montant')::numeric / v_qte_stock, 2), (v_l ->> 'montant')::numeric, v_ligne);
      update public.alertes set statut = 'resolue', resolue_le = now()
      where type = 'stock_bas' and objet_id = v_prod.id and statut = 'active'
        and lepus.stock_disponible(v_prod.id) >= v_prod.seuil_min;
    end if;
    v_lignes := v_lignes || jsonb_build_object('ligne_id', v_ligne, 'quantite_stock', v_qte_stock, 'lot_fabrication_id', v_lf);
    v_qte_stock := null;
  end loop;

  return lepus.terminer_operation(p_operation_id, 'rpc_enregistrer_depense',
    jsonb_build_object('depense_id', v_dep, 'lignes', v_lignes));
end;
$$;

-- ---------------------------------------------------------------------
-- 4. Vues de lecture (droits des tables sous-jacentes : RLS appliquée)
-- ---------------------------------------------------------------------
create view public.v_ventes with (security_invoker = true) as
select v.ferme_id, v.id as vente_id, v.code, v.date_vente, v.statut, v.client_id,
       t.nom as client_nom, t.telephone as client_telephone,
       coalesce(l.montant, 0) as montant, coalesce(l.lapins, 0)::int as lapins,
       coalesce(e.encaisse, 0) as encaisse,
       case when v.statut = 'validee' then coalesce(l.montant, 0) - coalesce(e.encaisse, 0) else 0 end as reste_du,
       v.motif_annulation, v.observations, v.cree_le
from public.ventes v
left join public.tiers t on t.id = v.client_id
left join lateral (
  select sum(vl.montant) as montant,
         sum(vl.quantite) filter (where vl.type_produit in ('lapin_vif','reproducteur','carcasse')) as lapins
  from public.vente_lignes vl where vl.vente_id = v.id and vl.annule_le is null) l on true
left join lateral (
  select sum(en.montant) as encaisse
  from public.encaissements en where en.vente_id = v.id and en.annule_le is null) e on true;

create view public.v_depense_lignes with (security_invoker = true) as
select d.ferme_id, l.id as ligne_id, d.id as depense_id, d.date_depense, d.fournisseur_id,
       t.nom as fournisseur_nom, d.reference_facture, d.mode_paiement_code, d.statut_paiement,
       l.categorie_code, l.nature, l.description, l.quantite, l.unite, l.prix_unitaire, l.montant,
       l.produit_id, l.paiement_salaire_id, d.cree_le
from public.depenses d
join public.depense_lignes l on l.depense_id = d.id and l.annule_le is null
left join public.tiers t on t.id = d.fournisseur_id
where d.annule_le is null;

revoke all on public.v_ventes, public.v_depense_lignes from anon;
grant select on public.v_ventes, public.v_depense_lignes to authenticated;

-- ---------------------------------------------------------------------
-- 5. Droits
-- ---------------------------------------------------------------------
revoke execute on function lepus.tiers_par_nom(uuid, text, text, boolean, boolean) from public, anon, authenticated;
revoke execute on function public.rpc_tiers(uuid, text, text, boolean, boolean),
                           public.rpc_enregistrer_vente(uuid, uuid, jsonb),
                           public.rpc_regler_depense(uuid, uuid, uuid, text, date)
  from public, anon;
grant execute on function public.rpc_tiers(uuid, text, text, boolean, boolean),
                          public.rpc_enregistrer_vente(uuid, uuid, jsonb),
                          public.rpc_regler_depense(uuid, uuid, uuid, text, date)
  to authenticated;
