-- LEPUS — Abattage d'un lot : le nombre de lapins suffit (17/12/2026)
--   Tous les lapins abattus ne vont pas au congélateur. La saisie d'un abattage ne demande
--   plus que le nombre : les lapins sortent du lot (effectif, tâche et alerte « prêt pour
--   l'abattage » closes, lot clôturé s'il est vide).
--   Les poids restent possibles : s'ils sont donnés, les carcasses entrent au congélateur
--   comme avant. Sans poids, aucune carcasse n'est créée.

alter table public.abattages alter column poids_carcasses_kg drop not null;

-- ---------------------------------------------------------------------
-- Abattage d'un lot
--   p_abattage : {"lot_id", "date_abattage"?, "nombre", "poids_vif_kg"?,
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

  -- Poids des carcasses (facultatif) : un poids par carcasse, ou le total réparti.
  -- Sans poids, l'abattage ne compte que les lapins sortis du lot : rien ne va au congélateur.
  if jsonb_typeof(p_abattage -> 'poids_carcasses') = 'array' and jsonb_array_length(p_abattage -> 'poids_carcasses') > 0 then
    select array_agg(x::numeric) into v_poids from jsonb_array_elements_text(p_abattage -> 'poids_carcasses') x;
    if array_length(v_poids, 1) <> v_nombre then
      perform lepus.erreur('POIDS_CARCASSES', format('indiquez un poids pour chacune des %s carcasses', v_nombre));
    end if;
    if exists (select 1 from unnest(v_poids) p where p is null or p <= 0 or p > 10) then
      perform lepus.erreur('POIDS_CARCASSES', 'poids de carcasse invalide (en kg, entre 0 et 10)');
    end if;
    select sum(p) into v_total from unnest(v_poids) p;
  elsif nullif(p_abattage ->> 'poids_carcasses_kg', '') is not null then
    v_total := (p_abattage ->> 'poids_carcasses_kg')::numeric;
    if v_total <= 0 then
      perform lepus.erreur('POIDS_CARCASSES', 'indiquez le poids total des carcasses (kg)');
    end if;
    v_poids := array_fill(round(v_total / v_nombre, 3), array[v_nombre]);
    v_poids[v_nombre] := v_total - round(v_total / v_nombre, 3) * (v_nombre - 1);
    if v_total / v_nombre > 10 then
      perform lepus.erreur('POIDS_CARCASSES', 'poids de carcasse invalide (en kg, entre 0 et 10)');
    end if;
  end if;
  if v_vif is not null and v_total is not null and v_vif < v_total then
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
  for i in 1 .. coalesce(array_length(v_poids, 1), 0) loop
    insert into public.carcasses (ferme_id, abattage_id, numero, poids_kg, date_limite)
    values (p_ferme_id, v_id, format('%s-%s', v_code, lpad(i::text, 2, '0')), v_poids[i], v_limite);
  end loop;

  perform lepus.cloturer_lot_si_vide(v_lot.id, v_date);
  perform lepus.clore_taches('lot', v_lot.id, array['abattage']);
  update public.alertes set statut = 'resolue', resolue_le = now(), resolue_par = lepus.utilisateur()
  where ferme_id = p_ferme_id and type = 'pret_abattage' and objet_id = v_lot.id and statut in ('active', 'vue')
    and lepus.effectif('lot', v_lot.id, null) = 0;

  return lepus.terminer_operation(p_operation_id, 'rpc_enregistrer_abattage',
    jsonb_build_object('abattage_id', v_id, 'code', v_code, 'carcasses', coalesce(array_length(v_poids, 1), 0), 'poids_carcasses_kg', v_total,
                       'rendement', case when v_vif > 0 then round(v_total / v_vif, 4) end, 'date_limite', v_limite,
                       'reste_lot', lepus.effectif('lot', v_lot.id, null)));
end;
$$;
