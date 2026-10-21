-- =====================================================================
-- LEPUS 2 — Migration 12 : paramètres de la ferme (phase 3, étape 6b)
--
--   * Délais et seuils : une ferme remplace la valeur standard LEPUS par la
--     sienne (bornes contrôlées, cohérence gestation / fenêtre de mise bas),
--     ou revient à la valeur standard. La ligne de la ferme est conservée.
--   * Paie : taux de cotisation salariale et d'impôt (0 = non appliqué),
--     désormais visibles dans les paramètres.
--   * Listes : une ferme ajoute ses propres valeurs (causes de mortalité,
--     catégories de dépense…) à côté des valeurs standard, et peut les
--     désactiver ; les valeurs standard ne changent pas.
-- Ferme, couleurs de boucle, races, bâtiments et cages : écriture directe
-- déjà autorisée par la sécurité (propriétaire, administrateur).
-- =====================================================================

insert into public.parametres (ferme_id, cle, valeur, unite, libelle) values
  (null, 'taux_cotisation_salariale', 0, 'ratio', 'Paie : cotisation sociale retenue sur le salaire (0 = non appliquée)'),
  (null, 'taux_impot_salaire',        0, 'ratio', 'Paie : impôt retenu sur le salaire (0 = non appliqué)')
on conflict do nothing;

-- ---------------------------------------------------------------------
-- 1. Délais et seuils
-- ---------------------------------------------------------------------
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

-- ---------------------------------------------------------------------
-- 2. Valeurs de liste propres à l'organisation
-- ---------------------------------------------------------------------
create or replace function public.rpc_ajouter_valeur_liste(p_ferme_id uuid, p_liste text, p_libelle text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_org uuid; v_code text; v_libelle text := btrim(p_libelle); v_ex record; v_id uuid;
begin
  perform lepus.exiger_role(p_ferme_id, array['proprietaire','administrateur']);
  if p_liste not in ('cause_mortalite','motif_adoption','type_intervention','categorie_depense','categorie_recette','mode_paiement') then
    perform lepus.erreur('LISTE_NON_MODIFIABLE', 'cette liste n''accepte pas de valeur propre à la ferme');
  end if;
  if nullif(v_libelle, '') is null or length(v_libelle) > 80 then
    perform lepus.erreur('LIBELLE_INVALIDE', 'libellé obligatoire (80 caractères au plus)');
  end if;
  select organisation_id into v_org from public.fermes where id = p_ferme_id;
  v_code := trim(both '_' from regexp_replace(lepus.normaliser(v_libelle), '[^a-z0-9]+', '_', 'g'));
  if v_code = '' then perform lepus.erreur('LIBELLE_INVALIDE', 'libellé invalide'); end if;

  -- Même code ou même libellé déjà présent (valeur standard ou de l'organisation)
  select * into v_ex from public.listes_valeurs
  where liste = p_liste and (organisation_id is null or organisation_id = v_org)
    and (code = v_code or lepus.normaliser(libelle) = lepus.normaliser(v_libelle))
  order by organisation_id nulls first limit 1;
  if v_ex.id is not null then
    if v_ex.organisation_id is not null and not v_ex.actif then
      update public.listes_valeurs set actif = true, libelle = v_libelle where id = v_ex.id;
      return jsonb_build_object('id', v_ex.id, 'code', v_ex.code, 'reactivee', true);
    end if;
    perform lepus.erreur('VALEUR_EXISTANTE', format('« %s » existe déjà dans cette liste', v_ex.libelle));
  end if;

  insert into public.listes_valeurs (organisation_id, liste, code, libelle, ordre)
  values (v_org, p_liste, v_code, v_libelle, 8)   -- avant « Autre » (ordre 9)
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'code', v_code, 'reactivee', false);
end;
$$;

create or replace function public.rpc_activer_valeur_liste(p_ferme_id uuid, p_valeur_id uuid, p_actif boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_org uuid;
begin
  perform lepus.exiger_role(p_ferme_id, array['proprietaire','administrateur']);
  select organisation_id into v_org from public.fermes where id = p_ferme_id;
  update public.listes_valeurs set actif = coalesce(p_actif, true)
  where id = p_valeur_id and organisation_id = v_org;
  if not found then
    perform lepus.erreur('VALEUR_NON_MODIFIABLE', 'seules les valeurs ajoutées par la ferme peuvent être désactivées');
  end if;
  return jsonb_build_object('id', p_valeur_id, 'actif', coalesce(p_actif, true));
end;
$$;

-- ---------------------------------------------------------------------
-- 3. Droits
-- ---------------------------------------------------------------------
revoke execute on function public.rpc_modifier_parametre(uuid, text, numeric),
                           public.rpc_ajouter_valeur_liste(uuid, text, text),
                           public.rpc_activer_valeur_liste(uuid, uuid, boolean)
  from public, anon;
grant execute on function public.rpc_modifier_parametre(uuid, text, numeric),
                          public.rpc_ajouter_valeur_liste(uuid, text, text),
                          public.rpc_activer_valeur_liste(uuid, uuid, boolean)
  to authenticated;
