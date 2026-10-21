-- =====================================================================
-- LEPUS 2 — Migration 7 : santé (intervenant, rappels, investigations)
-- Phase 3, étape 4 (écrans Santé et Stock).
--
--   * Intervenant d'un soin : par défaut la fiche du personnel reliée au
--     compte connecté. Liste des intervenants lisible par tous les membres
--     (sans le salaire), car l'animalier et l'agent de santé ne lisent pas
--     la table du personnel.
--   * Rappel de soin : un soin peut déclarer qu'il réalise le rappel d'un
--     soin précédent (rappel marqué fait, tâche close).
--   * Investigations de mortalité : ouverture (code INV-AAAA-NNN, décès du
--     périmètre rattachés), suivi, actions correctives, clôture (les alertes
--     de mortalité du sujet sont alors résolues).
-- Aucune donnée n'est supprimée ; les tables existantes ne changent pas.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Fiche du personnel du compte connecté, liste des intervenants
-- ---------------------------------------------------------------------
create or replace function lepus.mon_personnel(p_ferme_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select p.id from public.personnel p
  where p.ferme_id = p_ferme_id and p.profil_id = lepus.utilisateur()
    and p.actif and p.annule_le is null
  order by p.date_debut
  limit 1
$$;

create or replace function public.rpc_intervenants(p_ferme_id uuid)
returns table (personnel_id uuid, nom_complet text, fonction_code text, moi boolean)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not lepus.est_membre(p_ferme_id) then
    perform lepus.erreur('ACCES_REFUSE', 'vous n''êtes pas membre de cette ferme');
  end if;
  return query
    select p.id, btrim(p.prenom || ' ' || p.nom), p.fonction_code,
           coalesce(p.profil_id = lepus.utilisateur(), false)
    from public.personnel p
    where p.ferme_id = p_ferme_id and p.actif and p.annule_le is null
    order by 4 desc, 2;
end;
$$;

-- ---------------------------------------------------------------------
-- 2. Intervention sanitaire : intervenant par défaut, rappel réalisé
--    Reprend la fonction de la migration 4 ; ajouts :
--      intervenant_id absent → fiche du compte connecté (sinon refus clair)
--      "rappel_de": "<id>"   → ce soin réalise le rappel du soin indiqué
--    Correction : un soin sans produit (observation, curatif sans médicament)
--    échouait (« record v_prod is not assigned yet »).
-- ---------------------------------------------------------------------
create or replace function public.rpc_enregistrer_intervention(p_operation_id uuid, p_ferme_id uuid, p_soin jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_id uuid := gen_random_uuid(); v_date date := coalesce((p_soin ->> 'date_intervention')::date, current_date);
  -- %rowtype (et non record) : un soin sans produit doit pouvoir lire v_prod.id (null)
  v_prod public.produits%rowtype; v_sortie jsonb; v_fin date; v_sujet_type text; v_sujet uuid;
  v_intervenant uuid; v_rappel_de uuid := (p_soin ->> 'rappel_de')::uuid;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, lepus.roles('sante_s'));
  if v_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date ne peut pas être dans le futur'); end if;
  if nullif(btrim(p_soin ->> 'type_code'), '') is null then
    perform lepus.erreur('TYPE_REQUIS', 'le type de soin est obligatoire');
  end if;

  v_intervenant := coalesce((p_soin ->> 'intervenant_id')::uuid, lepus.mon_personnel(p_ferme_id));
  if v_intervenant is null then
    perform lepus.erreur('INTERVENANT_REQUIS',
      'votre compte n''est relié à aucune fiche du personnel : choisissez l''intervenant');
  end if;
  if not exists (select 1 from public.personnel where id = v_intervenant and ferme_id = p_ferme_id and annule_le is null) then
    perform lepus.erreur('INTERVENANT_INTROUVABLE', 'intervenant introuvable dans cette ferme');
  end if;

  if v_rappel_de is not null and not exists (
       select 1 from public.interventions_sanitaires
       where id = v_rappel_de and ferme_id = p_ferme_id and annule_le is null) then
    perform lepus.erreur('SOIN_INTROUVABLE', 'le soin dont ce soin est le rappel est introuvable');
  end if;

  if p_soin ? 'produit_id' then
    select * into v_prod from public.produits where id = (p_soin ->> 'produit_id')::uuid and ferme_id = p_ferme_id;
    if v_prod.id is null then perform lepus.erreur('PRODUIT_INTROUVABLE', 'produit introuvable dans cette ferme'); end if;
    if v_prod.delai_attente_jours is not null then v_fin := v_date + v_prod.delai_attente_jours; end if;
  end if;

  insert into public.interventions_sanitaires (id, ferme_id, date_intervention, type_code, animal_id, portee_id, lot_id,
              batiment_id, nb_sujets, symptomes, diagnostic, produit_id, dose, quantite_produit, fin_delai_attente,
              intervenant_id, visite_id, date_rappel, observations)
  values (v_id, p_ferme_id, v_date, p_soin ->> 'type_code', (p_soin ->> 'animal_id')::uuid, (p_soin ->> 'portee_id')::uuid,
          (p_soin ->> 'lot_id')::uuid, (p_soin ->> 'batiment_id')::uuid, coalesce((p_soin ->> 'nb_sujets')::int, 1),
          p_soin ->> 'symptomes', p_soin ->> 'diagnostic', v_prod.id, p_soin ->> 'dose',
          (p_soin ->> 'quantite_produit')::numeric, v_fin, v_intervenant,
          (p_soin ->> 'visite_id')::uuid, (p_soin ->> 'date_rappel')::date, p_soin ->> 'observations');

  if v_prod.id is not null and v_prod.stockable then
    v_sortie := lepus.sortir_stock(p_ferme_id, v_prod.id, 'traitement', (p_soin ->> 'quantite_produit')::numeric, v_date,
                                   (p_soin ->> 'lot_fabrication_id')::uuid,
                                   p_lot_id => (p_soin ->> 'lot_id')::uuid, p_intervention_id => v_id);
    update public.interventions_sanitaires set cout = (v_sortie ->> 'valeur')::numeric where id = v_id;
  end if;

  v_sujet_type := case when p_soin ? 'animal_id' then 'animal' when p_soin ? 'portee_id' then 'portee'
                       when p_soin ? 'lot_id' then 'lot' end;
  v_sujet := coalesce((p_soin ->> 'animal_id')::uuid, (p_soin ->> 'portee_id')::uuid, (p_soin ->> 'lot_id')::uuid);
  if v_fin is not null and v_sujet is not null then
    perform lepus.creer_alerte(p_ferme_id, 'delai_attente', 'info', v_sujet_type, v_sujet,
      format('%s traité(e) avec « %s » : vente pour la consommation interdite jusqu''au %s',
             initcap(lepus.libelle_sujet(v_sujet_type, v_sujet)), v_prod.nom, lepus.jj_mm_aaaa(v_fin)));
  end if;
  if p_soin ? 'date_rappel' then
    perform lepus.creer_tache(p_ferme_id, 'Rappel de soin : ' || coalesce(v_prod.nom, p_soin ->> 'type_code'), 'soin',
                              (p_soin ->> 'date_rappel')::date, 'intervention', v_id);
  end if;

  -- Rappel réalisé : le soin précédent n'attend plus de rappel (l'alerte se résout au prochain contrôle)
  if v_rappel_de is not null then
    update public.interventions_sanitaires set rappel_fait = true where id = v_rappel_de and not rappel_fait;
    perform lepus.clore_taches('intervention', v_rappel_de, array['soin']);
    update public.alertes set statut = 'resolue', resolue_le = now(), resolue_par = lepus.utilisateur()
    where ferme_id = p_ferme_id and type = 'rappel_soin' and objet_id = v_rappel_de and statut <> 'resolue';
  end if;

  return lepus.terminer_operation(p_operation_id, 'rpc_enregistrer_intervention',
    jsonb_build_object('intervention_id', v_id, 'fin_delai_attente', v_fin, 'stock', v_sortie));
end;
$$;

-- ---------------------------------------------------------------------
-- 3. Investigations de mortalité
-- ---------------------------------------------------------------------

-- Ouverture.
-- p_donnees = {"perimetre": "lot"|"portee"|"batiment"|"ferme", "lot_id"|"portee_id"|"batiment_id": "…",
--              "ouverte_le": "…", "alerte_id": "…", "hypotheses": "…", "examens": "…",
--              "responsable_id": "…" (défaut : fiche du compte connecté),
--              "jours_mortalites": 30 (décès du périmètre rattachés : N derniers jours)}
create or replace function public.rpc_ouvrir_investigation(p_operation_id uuid, p_ferme_id uuid, p_donnees jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_id uuid := gen_random_uuid(); v_code text; v_n int; v_lies int;
  v_date date := coalesce((p_donnees ->> 'ouverte_le')::date, current_date);
  v_perimetre text := p_donnees ->> 'perimetre';
  v_lot uuid := (p_donnees ->> 'lot_id')::uuid; v_portee uuid := (p_donnees ->> 'portee_id')::uuid;
  v_batiment uuid := (p_donnees ->> 'batiment_id')::uuid; v_alerte uuid := (p_donnees ->> 'alerte_id')::uuid;
  v_resp uuid; v_jours int := coalesce((p_donnees ->> 'jours_mortalites')::int, 30);
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, array['proprietaire','administrateur','responsable_elevage','agent_sante']);
  if v_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date ne peut pas être dans le futur'); end if;
  if v_perimetre is null or v_perimetre not in ('lot','portee','batiment','ferme') then
    perform lepus.erreur('PERIMETRE_INVALIDE', 'périmètre attendu : lot, portée, bâtiment ou ferme');
  end if;
  -- Seul l'identifiant du périmètre choisi est retenu
  v_lot := case when v_perimetre = 'lot' then v_lot end;
  v_portee := case when v_perimetre = 'portee' then v_portee end;
  v_batiment := case when v_perimetre = 'batiment' then v_batiment end;
  if (v_perimetre = 'lot' and lepus.ferme_du_sujet('lot', v_lot) is distinct from p_ferme_id)
     or (v_perimetre = 'portee' and lepus.ferme_du_sujet('portee', v_portee) is distinct from p_ferme_id)
     or (v_perimetre = 'batiment' and not exists (select 1 from public.batiments
                                                  where id = v_batiment and ferme_id = p_ferme_id and annule_le is null)) then
    perform lepus.erreur('SUJET_INTROUVABLE', 'le sujet de l''investigation est introuvable dans cette ferme');
  end if;

  v_resp := coalesce((p_donnees ->> 'responsable_id')::uuid, lepus.mon_personnel(p_ferme_id));
  if v_resp is null then
    perform lepus.erreur('RESPONSABLE_REQUIS',
      'votre compte n''est relié à aucune fiche du personnel : choisissez le responsable');
  end if;
  if not exists (select 1 from public.personnel where id = v_resp and ferme_id = p_ferme_id and annule_le is null) then
    perform lepus.erreur('RESPONSABLE_INTROUVABLE', 'responsable introuvable dans cette ferme');
  end if;
  if v_alerte is not null and not exists (select 1 from public.alertes where id = v_alerte and ferme_id = p_ferme_id) then
    perform lepus.erreur('ALERTE_INTROUVABLE', 'alerte introuvable dans cette ferme');
  end if;

  perform pg_advisory_xact_lock(hashtext('lepus_investigation_' || p_ferme_id::text));
  if exists (select 1 from public.investigations_mortalite
             where ferme_id = p_ferme_id and annule_le is null and statut <> 'close' and perimetre = v_perimetre
               and lot_id is not distinct from v_lot and portee_id is not distinct from v_portee
               and batiment_id is not distinct from v_batiment) then
    perform lepus.erreur('INVESTIGATION_EN_COURS', 'une investigation est déjà ouverte sur ce périmètre');
  end if;

  -- Code INV-AAAA-NNN : numéro suivant de l'année (annulées comprises, un code n'est jamais réutilisé)
  select coalesce(max(substring(code from '^INV-\d{4}-(\d+)$')::int), 0) + 1 into v_n
  from public.investigations_mortalite
  where ferme_id = p_ferme_id and code like 'INV-' || to_char(v_date, 'YYYY') || '-%';
  v_code := format('INV-%s-%s', to_char(v_date, 'YYYY'), lpad(v_n::text, 3, '0'));

  insert into public.investigations_mortalite (id, ferme_id, code, ouverte_le, declencheur, alerte_id, perimetre,
                                               lot_id, portee_id, batiment_id, hypotheses, examens, responsable_id)
  values (v_id, p_ferme_id, v_code, v_date, case when v_alerte is null then 'manuel' else 'alerte' end, v_alerte,
          v_perimetre, v_lot, v_portee, v_batiment, nullif(btrim(p_donnees ->> 'hypotheses'), ''),
          nullif(btrim(p_donnees ->> 'examens'), ''), v_resp);

  -- Décès récents du périmètre, pas encore rattachés à une investigation
  -- (les décès ne sont pas localisés par bâtiment : rien n'est rattaché pour ce périmètre)
  insert into public.investigation_mortalites (ferme_id, investigation_id, mortalite_id)
  select p_ferme_id, v_id, m.id
  from public.mortalites m
  where m.ferme_id = p_ferme_id and m.annule_le is null
    and m.date_deces between v_date - v_jours and v_date
    and case v_perimetre when 'lot' then m.lot_id = v_lot
                         when 'portee' then m.portee_id = v_portee
                         when 'ferme' then true
                         else false end
    and not exists (select 1 from public.investigation_mortalites im where im.mortalite_id = m.id);
  get diagnostics v_lies = row_count;

  return lepus.terminer_operation(p_operation_id, 'rpc_ouvrir_investigation',
    jsonb_build_object('investigation_id', v_id, 'code', v_code, 'mortalites_rattachees', v_lies));
end;
$$;

-- Suivi : hypothèses et examens (l'investigation passe « en cours »)
create or replace function public.rpc_suivre_investigation(
  p_operation_id uuid, p_ferme_id uuid, p_investigation_id uuid, p_hypotheses text, p_examens text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_statut text;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, array['proprietaire','administrateur','responsable_elevage','agent_sante']);
  select statut into v_statut from public.investigations_mortalite
  where id = p_investigation_id and ferme_id = p_ferme_id and annule_le is null for update;
  if v_statut is null then perform lepus.erreur('INVESTIGATION_INTROUVABLE', 'investigation introuvable dans cette ferme'); end if;
  if v_statut = 'close' then perform lepus.erreur('INVESTIGATION_CLOSE', 'cette investigation est close'); end if;

  update public.investigations_mortalite
  set hypotheses = nullif(btrim(p_hypotheses), ''), examens = nullif(btrim(p_examens), ''), statut = 'en_cours'
  where id = p_investigation_id;

  return lepus.terminer_operation(p_operation_id, 'rpc_suivre_investigation',
    jsonb_build_object('investigation_id', p_investigation_id, 'statut', 'en_cours'));
end;
$$;

-- Clôture : cause retenue et conclusion obligatoires ; alertes de mortalité du sujet résolues
create or replace function public.rpc_cloturer_investigation(
  p_operation_id uuid, p_ferme_id uuid, p_investigation_id uuid, p_cause_code text, p_conclusion text,
  p_date date default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_inv record; v_date date := coalesce(p_date, current_date); v_alertes int;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, array['proprietaire','administrateur','responsable_elevage','agent_sante']);
  select * into v_inv from public.investigations_mortalite
  where id = p_investigation_id and ferme_id = p_ferme_id and annule_le is null for update;
  if v_inv.id is null then perform lepus.erreur('INVESTIGATION_INTROUVABLE', 'investigation introuvable dans cette ferme'); end if;
  if v_inv.statut = 'close' then perform lepus.erreur('INVESTIGATION_CLOSE', 'cette investigation est déjà close'); end if;
  if v_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date ne peut pas être dans le futur'); end if;
  if v_date < v_inv.ouverte_le then
    perform lepus.erreur('DATE_INVALIDE', 'la clôture ne peut pas précéder l''ouverture');
  end if;
  if not exists (select 1 from public.listes_valeurs lv
                 where lv.liste = 'cause_mortalite' and lv.code = p_cause_code and lv.actif
                   and (lv.organisation_id is null
                        or lv.organisation_id = (select organisation_id from public.fermes where id = p_ferme_id))) then
    perform lepus.erreur('CAUSE_INVALIDE', 'choisissez la cause retenue dans la liste');
  end if;
  if nullif(btrim(p_conclusion), '') is null then
    perform lepus.erreur('CONCLUSION_REQUISE', 'la conclusion est obligatoire pour clore l''investigation');
  end if;

  update public.investigations_mortalite
  set statut = 'close', cause_retenue_code = p_cause_code, conclusion = btrim(p_conclusion), close_le = v_date
  where id = p_investigation_id;

  update public.alertes set statut = 'resolue', resolue_le = now(), resolue_par = lepus.utilisateur()
  where ferme_id = p_ferme_id and statut <> 'resolue'
    and (id = v_inv.alerte_id
         or (type = 'mortalite_anormale'
             and ((v_inv.perimetre = 'lot' and objet_type = 'lot' and objet_id = v_inv.lot_id)
                  or (v_inv.perimetre = 'portee' and objet_type = 'portee' and objet_id = v_inv.portee_id))));
  get diagnostics v_alertes = row_count;

  return lepus.terminer_operation(p_operation_id, 'rpc_cloturer_investigation',
    jsonb_build_object('investigation_id', p_investigation_id, 'alertes_resolues', v_alertes,
                       'actions_ouvertes', (select count(*) from public.actions_correctives
                                            where investigation_id = p_investigation_id and annule_le is null
                                              and statut in ('a_faire','en_cours'))));
end;
$$;

-- Action corrective : création
-- p_donnees = {"investigation_id": "…", "description": "…", "echeance": "…", "responsable_id": "…" (défaut : moi)}
create or replace function public.rpc_ajouter_action_corrective(p_operation_id uuid, p_ferme_id uuid, p_donnees jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_id uuid := gen_random_uuid(); v_resp uuid; v_inv uuid := (p_donnees ->> 'investigation_id')::uuid;
        v_echeance date := (p_donnees ->> 'echeance')::date;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, array['proprietaire','administrateur','responsable_elevage','agent_sante']);
  if not exists (select 1 from public.investigations_mortalite where id = v_inv and ferme_id = p_ferme_id and annule_le is null) then
    perform lepus.erreur('INVESTIGATION_INTROUVABLE', 'investigation introuvable dans cette ferme');
  end if;
  if nullif(btrim(p_donnees ->> 'description'), '') is null then
    perform lepus.erreur('DESCRIPTION_REQUISE', 'décrivez l''action à mener');
  end if;
  if v_echeance is null then perform lepus.erreur('ECHEANCE_REQUISE', 'l''échéance est obligatoire'); end if;
  v_resp := coalesce((p_donnees ->> 'responsable_id')::uuid, lepus.mon_personnel(p_ferme_id));
  if v_resp is null then
    perform lepus.erreur('RESPONSABLE_REQUIS',
      'votre compte n''est relié à aucune fiche du personnel : choisissez le responsable');
  end if;
  if not exists (select 1 from public.personnel where id = v_resp and ferme_id = p_ferme_id and annule_le is null) then
    perform lepus.erreur('RESPONSABLE_INTROUVABLE', 'responsable introuvable dans cette ferme');
  end if;

  insert into public.actions_correctives (id, ferme_id, investigation_id, description, responsable_id, echeance)
  values (v_id, p_ferme_id, v_inv, btrim(p_donnees ->> 'description'), v_resp, v_echeance);

  return lepus.terminer_operation(p_operation_id, 'rpc_ajouter_action_corrective',
    jsonb_build_object('action_id', v_id));
end;
$$;

-- Action corrective : suivi (en cours, faite, abandonnée — l'abandon exige une explication)
create or replace function public.rpc_suivre_action_corrective(
  p_operation_id uuid, p_ferme_id uuid, p_action_id uuid, p_statut text, p_resultat text default null,
  p_date date default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_statut text; v_date date := coalesce(p_date, current_date);
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, array['proprietaire','administrateur','responsable_elevage','agent_sante']);
  select statut into v_statut from public.actions_correctives
  where id = p_action_id and ferme_id = p_ferme_id and annule_le is null for update;
  if v_statut is null then perform lepus.erreur('ACTION_INTROUVABLE', 'action corrective introuvable dans cette ferme'); end if;
  if v_statut in ('faite','abandonnee') then perform lepus.erreur('ACTION_TERMINEE', 'cette action est déjà terminée'); end if;
  if p_statut not in ('en_cours','faite','abandonnee') then
    perform lepus.erreur('STATUT_INVALIDE', 'statut attendu : en cours, faite ou abandonnée');
  end if;
  if v_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date ne peut pas être dans le futur'); end if;
  if p_statut = 'abandonnee' and nullif(btrim(p_resultat), '') is null then
    perform lepus.erreur('MOTIF_REQUIS', 'expliquez pourquoi l''action est abandonnée');
  end if;

  update public.actions_correctives
  set statut = p_statut,
      faite_le = case when p_statut = 'faite' then v_date end,
      resultat = coalesce(nullif(btrim(p_resultat), ''), resultat)
  where id = p_action_id;

  return lepus.terminer_operation(p_operation_id, 'rpc_suivre_action_corrective',
    jsonb_build_object('action_id', p_action_id, 'statut', p_statut));
end;
$$;

-- ---------------------------------------------------------------------
-- 4. Droits
-- ---------------------------------------------------------------------
revoke execute on function lepus.mon_personnel(uuid) from public, anon, authenticated;

revoke execute on function public.rpc_intervenants(uuid),
                           public.rpc_enregistrer_intervention(uuid, uuid, jsonb),
                           public.rpc_ouvrir_investigation(uuid, uuid, jsonb),
                           public.rpc_suivre_investigation(uuid, uuid, uuid, text, text),
                           public.rpc_cloturer_investigation(uuid, uuid, uuid, text, text, date),
                           public.rpc_ajouter_action_corrective(uuid, uuid, jsonb),
                           public.rpc_suivre_action_corrective(uuid, uuid, uuid, text, text, date)
  from public, anon;
grant execute on function public.rpc_intervenants(uuid),
                          public.rpc_enregistrer_intervention(uuid, uuid, jsonb),
                          public.rpc_ouvrir_investigation(uuid, uuid, jsonb),
                          public.rpc_suivre_investigation(uuid, uuid, uuid, text, text),
                          public.rpc_cloturer_investigation(uuid, uuid, uuid, text, text, date),
                          public.rpc_ajouter_action_corrective(uuid, uuid, jsonb),
                          public.rpc_suivre_action_corrective(uuid, uuid, uuid, text, text, date)
  to authenticated;
