-- =====================================================================
-- LEPUS 2 — Migration 4 : fonctions métier (RPC)
-- Phase 2, étape 3. Les 20 fonctions de la conception + l'inscription.
--
-- Chaque fonction :
--   * s'exécute en une seule transaction (tout ou rien) ;
--   * vérifie le rôle de l'appelant dans la ferme ;
--   * reçoit p_operation_id (UUID généré par le téléphone) : une opération
--     rejouée après une coupure renvoie le même résultat sans rien recréer (RG-22) ;
--   * verrouille le groupe concerné avant de contrôler l'effectif ou le stock
--     disponible (RG-02, RG-15) : deux saisies simultanées ne peuvent pas
--     sortir deux fois les mêmes lapins ;
--   * refuse avec un code stable et un message en français, ex.
--     « EFFECTIF_INSUFFISANT: le lot 04 ne compte que 4 lapins au 19/10/2026 ».
--
-- Les fonctions sont « security definer » : elles écrivent dans les tables
-- que l'application ne peut que lire (migration 3), après leurs propres contrôles.
-- =====================================================================

-- Statut « sorti » pour un animal donné ou consommé (ni vendu, ni mort, ni réformé)
alter table public.animaux drop constraint animaux_statut_check;
alter table public.animaux add constraint animaux_statut_check
  check (statut in ('actif','vendu','mort','reforme','sorti'));

-- =====================================================================
-- Outils communs
-- =====================================================================

create or replace function lepus.erreur(p_code text, p_message text)
returns void
language plpgsql
set search_path = ''
as $$
begin
  raise exception '%: %', p_code, p_message using errcode = 'P0001';
end;
$$;

create or replace function lepus.exiger_role(p_ferme_id uuid, p_roles text[])
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if lepus.utilisateur() is null then
    perform lepus.erreur('NON_CONNECTE', 'vous devez être connecté');
  end if;
  if not lepus.a_role(p_ferme_id, p_roles) then
    perform lepus.erreur('ACCES_REFUSE', 'votre rôle ne permet pas cette opération dans cette ferme');
  end if;
end;
$$;

-- Rejeu : renvoie le résultat déjà enregistré pour cette opération, sinon null
create or replace function lepus.operation_deja_faite(p_operation_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select o.resultat from public.operations_traitees o where o.id = p_operation_id
$$;

create or replace function lepus.terminer_operation(p_operation_id uuid, p_fonction text, p_resultat jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_operation_id is null then
    perform lepus.erreur('OPERATION_ID_MANQUANT', 'chaque saisie doit porter un identifiant d''opération');
  end if;
  insert into public.operations_traitees (id, profil_id, fonction, resultat)
  values (p_operation_id, lepus.utilisateur(), p_fonction, p_resultat);
  return p_resultat;
end;
$$;

create or replace function lepus.jj_mm_aaaa(p date)
returns text
language sql
immutable
set search_path = ''
as $$ select to_char(p, 'DD/MM/YYYY') $$;

-- Ferme et libellé d'un groupe (portée, lot, animal)
create or replace function lepus.ferme_du_sujet(p_type text, p_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select case p_type
    when 'portee' then (select ferme_id from public.portees where id = p_id and annule_le is null)
    when 'lot'    then (select ferme_id from public.lots where id = p_id and annule_le is null)
    when 'animal' then (select ferme_id from public.animaux where id = p_id and annule_le is null)
  end
$$;

create or replace function lepus.libelle_sujet(p_type text, p_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case p_type
    when 'portee' then 'la portée ' || (select code from public.portees where id = p_id)
    when 'lot'    then 'le lot ' || (select code from public.lots where id = p_id)
    when 'animal' then 'l''animal ' || (select code from public.animaux where id = p_id)
  end
$$;

-- Date à partir de laquelle un groupe existe
create or replace function lepus.debut_sujet(p_type text, p_id uuid)
returns date
language sql
stable
security definer
set search_path = ''
as $$
  select case p_type
    when 'portee' then (select date_naissance from public.portees where id = p_id)
    when 'lot'    then (select date_constitution from public.lots where id = p_id)
    when 'animal' then (select date_entree from public.animaux where id = p_id)
  end
$$;

-- Effectif d'un groupe à une date (lecture directe du registre, sans RLS)
create or replace function lepus.effectif(p_type text, p_id uuid, p_date date default null)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum(case
           when (p_type = 'portee' and m.dest_portee_id = p_id)
             or (p_type = 'lot' and m.dest_lot_id = p_id)
             or (p_type = 'animal' and m.dest_animal_id = p_id) then m.quantite
           else -m.quantite end), 0)::integer
  from public.mouvements_effectif m
  where m.annule_le is null
    and (p_date is null or m.date_mouvement <= p_date)
    and case p_type
          when 'portee' then p_id in (m.dest_portee_id, m.source_portee_id)
          when 'lot'    then p_id in (m.dest_lot_id, m.source_lot_id)
          when 'animal' then p_id in (m.dest_animal_id, m.source_animal_id)
        end
$$;

-- Verrouille un groupe et vérifie qu'il compte au moins p_quantite lapins
-- à la date indiquée ET aujourd'hui (une sortie datée du passé ne peut pas
-- rendre négatif un effectif postérieur).
create or replace function lepus.reserver_effectif(p_type text, p_id uuid, p_date date, p_quantite integer)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare v_a_date int; v_actuel int; v_debut date;
begin
  case p_type
    when 'portee' then perform 1 from public.portees where id = p_id for update;
    when 'lot'    then perform 1 from public.lots where id = p_id for update;
    when 'animal' then perform 1 from public.animaux where id = p_id for update;
    else perform lepus.erreur('SUJET_INVALIDE', 'type de groupe inconnu : ' || coalesce(p_type, 'vide'));
  end case;
  if not found then
    perform lepus.erreur('SUJET_INTROUVABLE', 'groupe introuvable');
  end if;
  v_debut := lepus.debut_sujet(p_type, p_id);
  if p_date < v_debut then
    perform lepus.erreur('DATE_AVANT_GROUPE',
      format('%s n''existe que depuis le %s', lepus.libelle_sujet(p_type, p_id), lepus.jj_mm_aaaa(v_debut)));
  end if;
  if p_date > current_date then
    perform lepus.erreur('DATE_FUTURE', 'la date ne peut pas être dans le futur');
  end if;
  v_a_date := lepus.effectif(p_type, p_id, p_date);
  v_actuel := lepus.effectif(p_type, p_id, null);
  if least(v_a_date, v_actuel) < p_quantite then
    perform lepus.erreur('EFFECTIF_INSUFFISANT',
      format('%s ne compte que %s lapin(s) au %s', lepus.libelle_sujet(p_type, p_id),
             least(v_a_date, v_actuel), lepus.jj_mm_aaaa(p_date)));
  end if;
  return v_a_date;
end;
$$;

create or replace function lepus.creer_tache(p_ferme_id uuid, p_titre text, p_type text, p_echeance date,
                                             p_objet_type text, p_objet_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.taches (ferme_id, titre, type, echeance, source, objet_type, objet_id)
  values (p_ferme_id, p_titre, p_type, p_echeance, 'auto', p_objet_type, p_objet_id)
  on conflict do nothing
$$;

create or replace function lepus.clore_taches(p_objet_type text, p_objet_id uuid, p_types text[], p_statut text default 'faite')
returns void
language sql
security definer
set search_path = ''
as $$
  update public.taches set statut = p_statut
  where objet_type = p_objet_type and objet_id = p_objet_id and type = any (p_types)
    and statut = 'a_faire' and source = 'auto'
$$;

create or replace function lepus.creer_alerte(p_ferme_id uuid, p_type text, p_gravite text,
                                              p_objet_type text, p_objet_id uuid, p_message text)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.alertes (ferme_id, type, gravite, objet_type, objet_id, message)
  values (p_ferme_id, p_type, p_gravite, p_objet_type, p_objet_id, p_message)
  on conflict do nothing
$$;

-- Clôture automatique d'un lot vidé
create or replace function lepus.cloturer_lot_si_vide(p_lot_id uuid, p_date date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if lepus.effectif('lot', p_lot_id, null) = 0 then
    update public.lots set statut = 'cloture', date_cloture = greatest(p_date, date_constitution)
    where id = p_lot_id and statut = 'actif';
  end if;
end;
$$;

-- Termine l'affectation de cage en cours d'un sujet
create or replace function lepus.liberer_cage(p_type text, p_id uuid, p_date date)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.affectations_cage set fin = greatest(p_date, debut)
  where fin is null and annule_le is null
    and case p_type when 'animal' then animal_id = p_id
                    when 'portee' then portee_id = p_id
                    when 'lot' then lot_id = p_id end
$$;

create or replace function lepus.affecter_cage(p_ferme_id uuid, p_type text, p_id uuid, p_cage_id uuid, p_date date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_cage_id is null then return; end if;
  perform lepus.liberer_cage(p_type, p_id, p_date);
  insert into public.affectations_cage (ferme_id, cage_id, animal_id, portee_id, lot_id, debut)
  values (p_ferme_id, p_cage_id,
          case when p_type = 'animal' then p_id end,
          case when p_type = 'portee' then p_id end,
          case when p_type = 'lot' then p_id end,
          p_date);
end;
$$;

-- Conversion des poids : l'interface accepte g ou kg
create or replace function lepus.en_kg(p_poids numeric, p_unite text)
returns numeric
language plpgsql
immutable
set search_path = ''
as $$
begin
  if p_poids is null then return null; end if;
  return case lower(coalesce(p_unite, 'kg')) when 'g' then round(p_poids / 1000, 3)
                                              when 'kg' then p_poids
         else null end;
end;
$$;

-- Coût moyen pondéré des entrées d'un produit
create or replace function lepus.cout_moyen(p_produit_id uuid)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select case when sum(quantite) > 0 then sum(quantite * cout_unitaire) / sum(quantite) end
  from public.mouvements_stock
  where produit_id = p_produit_id and type = 'entree' and annule_le is null
$$;

create or replace function lepus.stock_disponible(p_produit_id uuid, p_lot_fabrication_id uuid default null)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum(case when type in ('entree','ajustement_plus') then quantite else -quantite end), 0)
  from public.mouvements_stock
  where produit_id = p_produit_id and annule_le is null
    and (p_lot_fabrication_id is null or lot_fabrication_id = p_lot_fabrication_id)
$$;

-- Sortie de stock contrôlée (verrou produit, disponibilité, péremption, FEFO)
create or replace function lepus.sortir_stock(
  p_ferme_id uuid, p_produit_id uuid, p_type text, p_quantite numeric, p_date date,
  p_lot_fabrication_id uuid default null, p_cible text default null, p_lot_id uuid default null,
  p_batiment_id uuid default null, p_moment text default null, p_intervention_id uuid default null,
  p_motif text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_prod record; v_lf uuid := p_lot_fabrication_id; v_peremption date; v_cmp numeric; v_id uuid;
begin
  select * into v_prod from public.produits where id = p_produit_id and ferme_id = p_ferme_id for update;
  if not found then perform lepus.erreur('PRODUIT_INTROUVABLE', 'produit introuvable dans cette ferme'); end if;
  if p_quantite is null or p_quantite <= 0 then perform lepus.erreur('QUANTITE_INVALIDE', 'la quantité doit être positive'); end if;

  if v_prod.suivi_peremption and v_lf is null then
    -- FEFO : le lot non périmé qui périme le premier et qui a assez de stock
    select lf.id into v_lf
    from public.lots_fabrication lf
    where lf.produit_id = p_produit_id and lf.annule_le is null
      and (p_type = 'perte' or lf.date_peremption >= p_date)
      and lepus.stock_disponible(p_produit_id, lf.id) >= p_quantite
    order by lf.date_peremption
    limit 1;
    if v_lf is null then
      perform lepus.erreur('STOCK_INSUFFISANT',
        format('aucun lot non périmé de « %s » ne contient %s %s', v_prod.nom, p_quantite, v_prod.unite_stock));
    end if;
  end if;

  if v_lf is not null then
    select date_peremption into v_peremption from public.lots_fabrication where id = v_lf;
    if p_type <> 'perte' and v_peremption < p_date then
      perform lepus.erreur('PRODUIT_PERIME',
        format('le lot de « %s » est périmé depuis le %s : seule une perte peut être enregistrée',
               v_prod.nom, lepus.jj_mm_aaaa(v_peremption)));
    end if;
    if lepus.stock_disponible(p_produit_id, v_lf) < p_quantite then
      perform lepus.erreur('STOCK_INSUFFISANT',
        format('ce lot de « %s » ne contient que %s %s', v_prod.nom,
               lepus.stock_disponible(p_produit_id, v_lf), v_prod.unite_stock));
    end if;
  end if;

  if lepus.stock_disponible(p_produit_id) < p_quantite then
    perform lepus.erreur('STOCK_INSUFFISANT',
      format('le stock de « %s » n''est que de %s %s', v_prod.nom,
             lepus.stock_disponible(p_produit_id), v_prod.unite_stock));
  end if;

  v_cmp := coalesce(lepus.cout_moyen(p_produit_id), 0);
  insert into public.mouvements_stock (ferme_id, date_mouvement, produit_id, lot_fabrication_id, type, quantite,
                                       cible, lot_id, batiment_id, moment, valeur, intervention_id, motif)
  values (p_ferme_id, p_date, p_produit_id, v_lf, p_type, p_quantite,
          p_cible, p_lot_id, p_batiment_id, p_moment, round(p_quantite * v_cmp), p_intervention_id, p_motif)
  returning id into v_id;

  -- Alerte de stock bas (seuil ou couverture en jours)
  if lepus.stock_disponible(p_produit_id) < v_prod.seuil_min then
    perform lepus.creer_alerte(p_ferme_id, 'stock_bas', 'attention', 'produit', p_produit_id,
      format('Stock de « %s » sous le seuil : %s %s (seuil %s)', v_prod.nom,
             lepus.stock_disponible(p_produit_id), v_prod.unite_stock, v_prod.seuil_min));
  end if;

  return jsonb_build_object('mouvement_stock_id', v_id, 'lot_fabrication_id', v_lf,
                            'valeur', round(p_quantite * v_cmp));
end;
$$;

-- Mortalité anormale : nombre de décès du jour dans le groupe, taux du lot
create or replace function lepus.controler_mortalite(p_ferme_id uuid, p_type text, p_id uuid, p_date date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare v_jour int; v_seuil_jour numeric; v_taux numeric; v_seuil_lot numeric; v_entrees int; v_morts int;
begin
  select coalesce(sum(quantite), 0) into v_jour
  from public.mortalites
  where annule_le is null and date_deces = p_date
    and case p_type when 'portee' then portee_id = p_id when 'lot' then lot_id = p_id else false end;
  v_seuil_jour := coalesce(public.f_parametre(p_ferme_id, 'seuil_deces_jour_groupe'), 3);
  if v_jour >= v_seuil_jour then
    perform lepus.creer_alerte(p_ferme_id, 'mortalite_anormale', 'critique', p_type, p_id,
      format('%s décès le %s dans %s : ouvrez une investigation', v_jour, lepus.jj_mm_aaaa(p_date),
             lepus.libelle_sujet(p_type, p_id)));
  end if;
  if p_type = 'lot' then
    select coalesce(sum(quantite) filter (where dest_lot_id = p_id), 0),
           coalesce(sum(quantite) filter (where source_lot_id = p_id and type = 'mortalite'), 0)
      into v_entrees, v_morts
    from public.mouvements_effectif where annule_le is null and p_id in (dest_lot_id, source_lot_id);
    v_seuil_lot := coalesce(public.f_parametre(p_ferme_id, 'seuil_mortalite_lot'), 0.15);
    if v_entrees > 0 then
      v_taux := v_morts::numeric / v_entrees;
      if v_taux > v_seuil_lot then
        perform lepus.creer_alerte(p_ferme_id, 'mortalite_anormale', 'critique', 'lot', p_id,
          format('Taux de mortalité de %s : %s %% (seuil %s %%)', lepus.libelle_sujet('lot', p_id),
                 round(v_taux * 100, 1), round(v_seuil_lot * 100)));
      end if;
    end if;
  end if;
end;
$$;

-- Groupes de rôles
create or replace function lepus.roles(p_groupe text)
returns text[]
language sql
immutable
set search_path = ''
as $$
  select case p_groupe
    when 'elevage_s'  then array['proprietaire','administrateur','responsable_elevage','animalier']
    when 'elevage_v'  then array['proprietaire','administrateur','responsable_elevage']
    when 'mortalite_s' then array['proprietaire','administrateur','responsable_elevage','animalier','agent_sante']
    when 'sante_s'    then array['proprietaire','administrateur','responsable_elevage','animalier','agent_sante']
    when 'stock_s'    then array['proprietaire','administrateur','responsable_elevage','animalier','agent_sante']
    when 'finance_s'  then array['proprietaire','administrateur','responsable_elevage','comptable']
    when 'finance_v'  then array['proprietaire','administrateur','comptable']
    when 'paie'       then array['proprietaire','comptable']
  end
$$;

-- =====================================================================
-- 0. Inscription : crée l'organisation, la ferme et le propriétaire
-- =====================================================================
create or replace function public.rpc_creer_ferme(
  p_operation_id uuid, p_nom_ferme text, p_localite text default null,
  p_nom text default null, p_prenom text default null, p_telephone text default null,
  p_nom_organisation text default null, p_organisation_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_user uuid := lepus.utilisateur(); v_org uuid := p_organisation_id; v_ferme uuid;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  if v_user is null then perform lepus.erreur('NON_CONNECTE', 'vous devez être connecté'); end if;
  if nullif(btrim(p_nom_ferme), '') is null then perform lepus.erreur('NOM_REQUIS', 'le nom de la ferme est obligatoire'); end if;

  insert into public.profils (id, nom, prenom, telephone, email)
  select v_user, coalesce(p_nom, 'À compléter'), coalesce(p_prenom, 'À compléter'), p_telephone,
         (select email from auth.users where id = v_user)
  on conflict (id) do nothing;

  if v_org is null then
    insert into public.organisations (nom) values (coalesce(nullif(btrim(p_nom_organisation), ''), p_nom_ferme))
    returning id into v_org;
  elsif not lepus.a_role_organisation(v_org, array['proprietaire']) then
    perform lepus.erreur('ACCES_REFUSE', 'seul un propriétaire peut ajouter une ferme à cette organisation');
  end if;

  insert into public.fermes (organisation_id, nom, localite) values (v_org, p_nom_ferme, p_localite)
  returning id into v_ferme;
  insert into public.membres_ferme (ferme_id, profil_id, role) values (v_ferme, v_user, 'proprietaire');

  return lepus.terminer_operation(p_operation_id, 'rpc_creer_ferme',
    jsonb_build_object('organisation_id', v_org, 'ferme_id', v_ferme));
end;
$$;

-- =====================================================================
-- 1. Animal : achat, don ou sélection d'un futur reproducteur
-- =====================================================================
create or replace function public.rpc_enregistrer_animal(p_operation_id uuid, p_ferme_id uuid, p_animal jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_id uuid := coalesce((p_animal ->> 'id')::uuid, gen_random_uuid());
  v_couleur uuid := (p_animal ->> 'couleur_boucle_id')::uuid;
  v_race uuid := (p_animal ->> 'race_id')::uuid;
  v_source_type text; v_source_id uuid;
  v_origine text := coalesce(p_animal ->> 'origine', 'achete');
  v_date_entree date := coalesce((p_animal ->> 'date_entree')::date, current_date);
  v_portee uuid := (p_animal ->> 'portee_origine_id')::uuid;
  v_mere uuid := (p_animal ->> 'mere_id')::uuid;
  v_pere uuid := (p_animal ->> 'pere_id')::uuid;
  v_naissance date := (p_animal ->> 'date_naissance')::date;
  v_type_mvt text;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, lepus.roles('elevage_s'));

  if p_animal ? 'source_lot_id' then v_source_type := 'lot'; v_source_id := (p_animal ->> 'source_lot_id')::uuid;
  elsif p_animal ? 'source_portee_id' then v_source_type := 'portee'; v_source_id := (p_animal ->> 'source_portee_id')::uuid;
  end if;

  if v_source_id is not null then
    -- Sélection d'un lapin d'un lot ou d'une portée comme futur reproducteur
    if lepus.ferme_du_sujet(v_source_type, v_source_id) is distinct from p_ferme_id then
      perform lepus.erreur('SUJET_INTROUVABLE', 'groupe d''origine introuvable dans cette ferme');
    end if;
    perform lepus.reserver_effectif(v_source_type, v_source_id, v_date_entree, 1);
    v_origine := 'ne_ferme';
    v_type_mvt := 'selection_reproducteur';
    if v_source_type = 'portee' then v_portee := coalesce(v_portee, v_source_id); end if;
    if v_source_type = 'lot' and v_portee is null then
      -- portée de naissance proposée : la portée sevrée vers ce lot (si une seule)
      select min(m.source_portee_id::text)::uuid into v_portee
      from public.mouvements_effectif m
      where m.dest_lot_id = v_source_id and m.type = 'sevrage' and m.annule_le is null
      having count(distinct m.source_portee_id) = 1;
    end if;
    if v_portee is not null then
      select coalesce(v_mere, p.mere_id), coalesce(v_pere, s.male_id), coalesce(v_naissance, p.date_naissance)
        into v_mere, v_pere, v_naissance
      from public.portees p join public.saillies s on s.id = p.saillie_id where p.id = v_portee;
    end if;
  elsif v_origine in ('achete','don') then
    v_type_mvt := 'achat';
  else
    perform lepus.erreur('ORIGINE_REQUISE',
      'pour un lapin né sur la ferme, indiquez le lot ou la portée d''où il est sélectionné');
  end if;

  if v_race is null and v_couleur is not null then
    select race_id into v_race from public.couleurs_boucle where id = v_couleur and ferme_id = p_ferme_id;
  end if;
  if v_race is null then perform lepus.erreur('RACE_REQUISE', 'choisissez une couleur de boucle ou une race'); end if;
  if v_naissance is null then perform lepus.erreur('DATE_NAISSANCE_REQUISE', 'la date de naissance (même estimée) est obligatoire'); end if;

  insert into public.animaux (id, ferme_id, code, couleur_boucle_id, sexe, race_id, date_naissance,
                              date_naissance_estimee, origine, portee_origine_id, pere_id, mere_id,
                              fournisseur_id, date_entree, categorie, robe, observations, ancien_id)
  values (v_id, p_ferme_id, upper(replace(p_animal ->> 'code', ' ', '')), v_couleur, p_animal ->> 'sexe', v_race,
          v_naissance, coalesce((p_animal ->> 'date_naissance_estimee')::boolean, false), v_origine,
          v_portee, v_pere, v_mere, (p_animal ->> 'fournisseur_id')::uuid, v_date_entree,
          coalesce(p_animal ->> 'categorie', case when v_type_mvt = 'selection_reproducteur'
                                                  then 'futur_reproducteur' else 'reproducteur' end),
          p_animal ->> 'robe', p_animal ->> 'observations', p_animal ->> 'ancien_id');

  insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite,
                                          source_portee_id, source_lot_id, dest_animal_id)
  values (p_ferme_id, v_date_entree, v_type_mvt, 1,
          case when v_source_type = 'portee' then v_source_id end,
          case when v_source_type = 'lot' then v_source_id end, v_id);

  perform lepus.affecter_cage(p_ferme_id, 'animal', v_id, (p_animal ->> 'cage_id')::uuid, v_date_entree);
  if v_source_type = 'lot' then perform lepus.cloturer_lot_si_vide(v_source_id, v_date_entree); end if;

  return lepus.terminer_operation(p_operation_id, 'rpc_enregistrer_animal',
    jsonb_build_object('animal_id', v_id, 'race_id', v_race, 'mere_id', v_mere, 'pere_id', v_pere,
                       'portee_origine_id', v_portee));
end;
$$;

-- =====================================================================
-- 2. Saillie
-- =====================================================================
create or replace function public.rpc_enregistrer_saillie(
  p_operation_id uuid, p_ferme_id uuid, p_femelle_id uuid, p_male_id uuid, p_date date,
  p_type text default 'naturelle', p_motif_derogation text default null, p_saillie_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_id uuid := coalesce(p_saillie_id, gen_random_uuid());
  v_f record; v_m record; v_age_min_f numeric; v_age_min_m numeric; v_en_cours record;
  v_avert text[] := '{}'; v_palpation date;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, lepus.roles('elevage_s'));
  if p_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date de saillie ne peut pas être dans le futur'); end if;

  select * into v_f from public.animaux where id = p_femelle_id and ferme_id = p_ferme_id and annule_le is null;
  select * into v_m from public.animaux where id = p_male_id and ferme_id = p_ferme_id and annule_le is null;
  if v_f.id is null or v_m.id is null then perform lepus.erreur('ANIMAL_INTROUVABLE', 'femelle ou mâle introuvable dans cette ferme'); end if;
  if v_f.statut <> 'actif' or v_m.statut <> 'actif' then
    perform lepus.erreur('ANIMAL_INACTIF', 'la femelle et le mâle doivent être actifs (ni vendus, ni morts, ni réformés)');
  end if;

  v_age_min_f := coalesce(public.f_parametre(p_ferme_id, 'age_min_saillie_femelle'), 150);
  v_age_min_m := coalesce(public.f_parametre(p_ferme_id, 'age_min_saillie_male'), 150);
  if (p_date - v_f.date_naissance) < v_age_min_f and nullif(btrim(p_motif_derogation), '') is null then
    perform lepus.erreur('FEMELLE_TROP_JEUNE',
      format('%s a %s jours (minimum %s) ; un motif de dérogation est obligatoire', v_f.code, p_date - v_f.date_naissance, v_age_min_f));
  end if;
  if (p_date - v_m.date_naissance) < v_age_min_m and nullif(btrim(p_motif_derogation), '') is null then
    perform lepus.erreur('MALE_TROP_JEUNE',
      format('%s a %s jours (minimum %s) ; un motif de dérogation est obligatoire', v_m.code, p_date - v_m.date_naissance, v_age_min_m));
  end if;

  -- Gestation en cours : saillie positive ou non palpée, sans mise bas, dans la fenêtre
  select s.* into v_en_cours
  from public.saillies s
  where s.femelle_id = p_femelle_id and s.annule_le is null
    and coalesce(s.resultat_palpation, 'en_attente') <> 'negative'
    and not exists (select 1 from public.portees p where p.saillie_id = s.id and p.annule_le is null)
    and s.date_saillie < p_date
    and p_date <= s.date_saillie + coalesce(public.f_parametre(p_ferme_id, 'fenetre_mise_bas_max'), 35)::int
  order by s.date_saillie desc limit 1;
  if v_en_cours.id is not null and nullif(btrim(p_motif_derogation), '') is null then
    perform lepus.erreur('GESTATION_EN_COURS',
      format('%s a déjà une saillie en cours (le %s) ; enregistrez la palpation ou un motif de dérogation',
             v_f.code, lepus.jj_mm_aaaa(v_en_cours.date_saillie)));
  end if;

  -- RG-05 : consanguinité (avertissement, n'empêche pas la saillie)
  if v_f.pere_id = p_male_id or v_m.mere_id = p_femelle_id then
    v_avert := v_avert || 'Consanguinité : le mâle et la femelle sont parent et enfant';
  elsif (v_f.pere_id is not null and v_f.pere_id = v_m.pere_id) or (v_f.mere_id is not null and v_f.mere_id = v_m.mere_id) then
    v_avert := v_avert || 'Consanguinité : le mâle et la femelle ont un parent commun';
  end if;

  insert into public.saillies (id, ferme_id, femelle_id, male_id, date_saillie, type, motif_derogation)
  values (v_id, p_ferme_id, p_femelle_id, p_male_id, p_date, coalesce(p_type, 'naturelle'), p_motif_derogation);

  v_palpation := p_date + coalesce(public.f_parametre(p_ferme_id, 'delai_palpation'), 12)::int;
  perform lepus.creer_tache(p_ferme_id, 'Palpation de ' || v_f.code, 'palpation', v_palpation, 'saillie', v_id);

  return lepus.terminer_operation(p_operation_id, 'rpc_enregistrer_saillie',
    jsonb_build_object('saillie_id', v_id, 'date_palpation_suggeree', v_palpation, 'avertissements', to_jsonb(v_avert)));
end;
$$;

-- =====================================================================
-- 3. Palpation
-- =====================================================================
create or replace function public.rpc_enregistrer_palpation(
  p_operation_id uuid, p_saillie_id uuid, p_date date, p_resultat text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_s record; v_mise_bas date; v_code text;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  select * into v_s from public.saillies where id = p_saillie_id and annule_le is null for update;
  if v_s.id is null then perform lepus.erreur('SAILLIE_INTROUVABLE', 'saillie introuvable'); end if;
  perform lepus.exiger_role(v_s.ferme_id, lepus.roles('elevage_s'));
  if p_resultat not in ('positive','negative','douteuse') then
    perform lepus.erreur('RESULTAT_INVALIDE', 'résultat attendu : positive, negative ou douteuse');
  end if;
  if p_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date ne peut pas être dans le futur'); end if;
  if exists (select 1 from public.portees where saillie_id = p_saillie_id and annule_le is null) then
    perform lepus.erreur('MISE_BAS_DEJA_FAITE', 'la mise bas de cette saillie est déjà enregistrée');
  end if;

  update public.saillies set date_palpation = p_date, resultat_palpation = p_resultat where id = p_saillie_id;
  perform lepus.clore_taches('saillie', p_saillie_id, array['palpation']);
  select code into v_code from public.animaux where id = v_s.femelle_id;

  if p_resultat = 'positive' then
    v_mise_bas := v_s.date_saillie + coalesce(public.f_parametre(v_s.ferme_id, 'duree_gestation'), 31)::int;
    perform lepus.creer_tache(v_s.ferme_id, 'Mise bas attendue de ' || v_code || ' (préparer la boîte à nid)',
                              'mise_bas', v_mise_bas, 'saillie', p_saillie_id);
  else
    perform lepus.clore_taches('saillie', p_saillie_id, array['mise_bas'], 'annulee');
  end if;

  return lepus.terminer_operation(p_operation_id, 'rpc_enregistrer_palpation',
    jsonb_build_object('saillie_id', p_saillie_id, 'date_mise_bas_suggeree', v_mise_bas));
end;
$$;

-- =====================================================================
-- 4. Mise bas : crée la portée liée à la saillie
-- =====================================================================
create or replace function public.rpc_enregistrer_mise_bas(
  p_operation_id uuid, p_saillie_id uuid, p_date date, p_nes_vivants integer, p_nes_morts integer default 0,
  p_cage_id uuid default null, p_motif_derogation text default null, p_portee_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_s record; v_mere record; v_id uuid := coalesce(p_portee_id, gen_random_uuid());
  v_code text; v_intervalle int; v_sevrage int; v_semaine int; v_seuil numeric;
  v_jours int; v_min numeric; v_max numeric;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  select * into v_s from public.saillies where id = p_saillie_id and annule_le is null for update;
  if v_s.id is null then perform lepus.erreur('SAILLIE_INTROUVABLE', 'saillie introuvable'); end if;
  perform lepus.exiger_role(v_s.ferme_id, lepus.roles('elevage_s'));
  if p_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date de mise bas ne peut pas être dans le futur'); end if;
  if coalesce(p_nes_vivants, -1) < 0 or coalesce(p_nes_morts, 0) < 0 or p_nes_vivants + coalesce(p_nes_morts, 0) = 0 then
    perform lepus.erreur('NOMBRES_INVALIDES', 'indiquez le nombre de nés vivants et de morts-nés (au moins un lapereau)');
  end if;
  if v_s.resultat_palpation = 'negative' and nullif(btrim(p_motif_derogation), '') is null then
    perform lepus.erreur('PALPATION_NEGATIVE', 'la palpation de cette saillie était négative ; ajoutez un motif pour confirmer la mise bas');
  end if;
  if exists (select 1 from public.portees where saillie_id = p_saillie_id and annule_le is null) then
    perform lepus.erreur('MISE_BAS_DEJA_FAITE', 'la mise bas de cette saillie est déjà enregistrée');
  end if;

  select * into v_mere from public.animaux where id = v_s.femelle_id;
  v_code := 'P-' || v_mere.code || '-' || to_char(p_date, 'YYMMDD');
  while exists (select 1 from public.portees where ferme_id = v_s.ferme_id and code = v_code) loop
    v_code := v_code || 'b';
  end loop;

  insert into public.portees (id, ferme_id, saillie_id, mere_id, code, date_naissance, nes_vivants, nes_morts,
                              statut, motif_derogation)
  values (v_id, v_s.ferme_id, p_saillie_id, v_s.femelle_id, v_code, p_date, p_nes_vivants, coalesce(p_nes_morts, 0),
          case when p_nes_vivants = 0 then 'perdue' else 'allaitement' end, p_motif_derogation);

  if p_nes_vivants > 0 then
    insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, dest_portee_id)
    values (v_s.ferme_id, p_date, 'naissance', p_nes_vivants, v_id);
    perform lepus.affecter_cage(v_s.ferme_id, 'portee', v_id, coalesce(p_cage_id,
      (select cage_id from public.affectations_cage where animal_id = v_s.femelle_id and fin is null and annule_le is null limit 1)),
      p_date);

    -- Pesées hebdomadaires jusqu'au sevrage, puis sevrage
    v_intervalle := coalesce(public.f_parametre(v_s.ferme_id, 'intervalle_pesee_portee'), 7)::int;
    v_sevrage := coalesce(public.f_parametre(v_s.ferme_id, 'age_sevrage'), 30)::int;
    v_semaine := v_intervalle;
    while v_semaine < v_sevrage loop
      perform lepus.creer_tache(v_s.ferme_id, format('Pesée de la portée %s (J+%s)', v_code, v_semaine),
                                'pesee', p_date + v_semaine, 'portee', v_id);
      v_semaine := v_semaine + v_intervalle;
    end loop;
    perform lepus.creer_tache(v_s.ferme_id, 'Sevrage de la portée ' || v_code, 'sevrage', p_date + v_sevrage, 'portee', v_id);
  end if;

  perform lepus.clore_taches('saillie', p_saillie_id, array['mise_bas','palpation']);

  v_seuil := coalesce(public.f_parametre(v_s.ferme_id, 'seuil_mortalite_naissance'), 0.20);
  if coalesce(p_nes_morts, 0)::numeric / (p_nes_vivants + coalesce(p_nes_morts, 0)) > v_seuil then
    perform lepus.creer_alerte(v_s.ferme_id, 'mortalite_naissance', 'attention', 'portee', v_id,
      format('Portée %s : %s morts-nés sur %s', v_code, p_nes_morts, p_nes_vivants + p_nes_morts));
  end if;
  v_jours := p_date - v_s.date_saillie;
  v_min := coalesce(public.f_parametre(v_s.ferme_id, 'fenetre_mise_bas_min'), 28);
  v_max := coalesce(public.f_parametre(v_s.ferme_id, 'fenetre_mise_bas_max'), 35);
  if v_jours < v_min or v_jours > v_max then
    perform lepus.creer_alerte(v_s.ferme_id, 'gestation_hors_fenetre', 'attention', 'portee', v_id,
      format('Portée %s : mise bas %s jours après la saillie (dérogation : %s)', v_code, v_jours, p_motif_derogation));
  end if;

  return lepus.terminer_operation(p_operation_id, 'rpc_enregistrer_mise_bas',
    jsonb_build_object('portee_id', v_id, 'code', v_code, 'effectif', p_nes_vivants));
end;
$$;

-- =====================================================================
-- 10. Pesée (animal, portée ou lot) — définie avant le contrôle de portée qui l'utilise
-- =====================================================================
create or replace function public.rpc_enregistrer_pesee(
  p_operation_id uuid, p_ferme_id uuid, p_sujet_type text, p_sujet_id uuid, p_date date,
  p_nb_individus integer, p_poids numeric, p_unite text default 'kg')
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_kg numeric; v_age int; v_id uuid; v_nb int := coalesce(p_nb_individus, 1);
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, lepus.roles('elevage_s'));
  if lepus.ferme_du_sujet(p_sujet_type, p_sujet_id) is distinct from p_ferme_id then
    perform lepus.erreur('SUJET_INTROUVABLE', 'sujet introuvable dans cette ferme');
  end if;
  if p_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date ne peut pas être dans le futur'); end if;
  v_kg := lepus.en_kg(p_poids, p_unite);
  if v_kg is null or v_kg <= 0 then perform lepus.erreur('POIDS_INVALIDE', 'poids invalide (unité g ou kg)'); end if;
  if v_kg > 8 * v_nb then
    perform lepus.erreur('POIDS_INVRAISEMBLABLE',
      format('%s kg pour %s lapin(s) : vérifiez l''unité (grammes ou kilos)', v_kg, v_nb));
  end if;

  v_age := case p_sujet_type
    when 'animal' then p_date - (select date_naissance from public.animaux where id = p_sujet_id)
    when 'portee' then p_date - (select date_naissance from public.portees where id = p_sujet_id)
    when 'lot' then (select round(sum((p_date - p.date_naissance) * m.quantite)::numeric / nullif(sum(m.quantite), 0))::int
                     from public.mouvements_effectif m join public.portees p on p.id = m.source_portee_id
                     where m.dest_lot_id = p_sujet_id and m.type = 'sevrage' and m.annule_le is null)
  end;

  insert into public.pesees (ferme_id, animal_id, portee_id, lot_id, date_pesee, nb_individus, poids_total_kg, age_jours)
  values (p_ferme_id,
          case when p_sujet_type = 'animal' then p_sujet_id end,
          case when p_sujet_type = 'portee' then p_sujet_id end,
          case when p_sujet_type = 'lot' then p_sujet_id end,
          p_date, v_nb, v_kg, v_age)
  returning id into v_id;

  if p_sujet_type = 'portee' then
    update public.taches set statut = 'faite'
    where id = (select id from public.taches
                where objet_type = 'portee' and objet_id = p_sujet_id and type = 'pesee'
                  and statut = 'a_faire' and echeance <= p_date + 3
                order by echeance limit 1);
  end if;

  return lepus.terminer_operation(p_operation_id, 'rpc_enregistrer_pesee',
    jsonb_build_object('pesee_id', v_id, 'poids_total_kg', v_kg, 'poids_moyen_kg', round(v_kg / v_nb, 3), 'age_jours', v_age));
end;
$$;

-- =====================================================================
-- 5. Contrôle de portée (comptage + pesée hebdomadaire)
-- =====================================================================
create or replace function public.rpc_controler_portee(
  p_operation_id uuid, p_portee_id uuid, p_date date, p_vivants_comptes integer,
  p_poids_total numeric default null, p_unite text default 'kg', p_nb_peses integer default null,
  p_etat text default 'normal', p_observations text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_p record; v_effectif int; v_ecart int; v_pesee jsonb; v_id uuid;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  select * into v_p from public.portees where id = p_portee_id and annule_le is null;
  if v_p.id is null then perform lepus.erreur('PORTEE_INTROUVABLE', 'portée introuvable'); end if;
  perform lepus.exiger_role(v_p.ferme_id, lepus.roles('elevage_s'));
  if p_date < v_p.date_naissance or p_date > current_date then
    perform lepus.erreur('DATE_INVALIDE', 'la date doit être entre la naissance et aujourd''hui');
  end if;

  v_effectif := lepus.effectif('portee', p_portee_id, p_date);
  v_ecart := p_vivants_comptes - v_effectif;

  if p_poids_total is not null then
    v_pesee := public.rpc_enregistrer_pesee(gen_random_uuid(), v_p.ferme_id, 'portee', p_portee_id, p_date,
                                            coalesce(p_nb_peses, p_vivants_comptes), p_poids_total, p_unite);
  end if;

  insert into public.controles_portees (ferme_id, portee_id, date_controle, vivants_comptes, ecart_effectif, etat,
                                        pesee_id, observations)
  values (v_p.ferme_id, p_portee_id, p_date, p_vivants_comptes, v_ecart, coalesce(p_etat, 'normal'),
          (v_pesee ->> 'pesee_id')::uuid, p_observations)
  returning id into v_id;

  if v_ecart <> 0 then
    perform lepus.creer_alerte(v_p.ferme_id, 'ecart_comptage', 'attention', 'portee', p_portee_id,
      format('Portée %s : %s lapereaux comptés le %s, %s attendus. %s', v_p.code, p_vivants_comptes,
             lepus.jj_mm_aaaa(p_date), v_effectif,
             case when v_ecart < 0 then 'Enregistrez les décès manquants.' else 'Vérifiez les adoptions.' end));
  end if;

  return lepus.terminer_operation(p_operation_id, 'rpc_controler_portee',
    jsonb_build_object('controle_id', v_id, 'effectif_calcule', v_effectif, 'ecart', v_ecart, 'pesee', v_pesee));
end;
$$;

-- =====================================================================
-- 6. Sevrage : la portée part vers un ou plusieurs lots
-- p_repartition = [{"lot_id": "…", "quantite": 5}, {"nouveau_lot_code": "05", "quantite": 3}]
-- =====================================================================
create or replace function public.rpc_sevrer_portee(
  p_operation_id uuid, p_portee_id uuid, p_date date, p_repartition jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_p record; v_total int := 0; v_ligne jsonb; v_lot uuid; v_lots jsonb := '[]'; v_reste int;
  v_qte int; v_lot_statut text;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  select * into v_p from public.portees where id = p_portee_id and annule_le is null;
  if v_p.id is null then perform lepus.erreur('PORTEE_INTROUVABLE', 'portée introuvable'); end if;
  perform lepus.exiger_role(v_p.ferme_id, lepus.roles('elevage_s'));
  if jsonb_typeof(p_repartition) <> 'array' or jsonb_array_length(p_repartition) = 0 then
    perform lepus.erreur('REPARTITION_REQUISE', 'indiquez au moins un lot et une quantité');
  end if;

  select coalesce(sum((x ->> 'quantite')::int), 0) into v_total from jsonb_array_elements(p_repartition) x;
  perform lepus.reserver_effectif('portee', p_portee_id, p_date, v_total);

  for v_ligne in select * from jsonb_array_elements(p_repartition) loop
    v_qte := (v_ligne ->> 'quantite')::int;
    if coalesce(v_qte, 0) <= 0 then perform lepus.erreur('QUANTITE_INVALIDE', 'chaque quantité doit être positive'); end if;
    if v_ligne ? 'lot_id' then
      v_lot := (v_ligne ->> 'lot_id')::uuid;
      select statut into v_lot_statut from public.lots where id = v_lot and ferme_id = v_p.ferme_id and annule_le is null for update;
      if v_lot_statut is null then perform lepus.erreur('LOT_INTROUVABLE', 'lot introuvable dans cette ferme'); end if;
      if v_lot_statut = 'cloture' then perform lepus.erreur('LOT_CLOTURE', 'ce lot est clôturé ; créez un nouveau lot'); end if;
    else
      insert into public.lots (ferme_id, code, date_constitution, race_id)
      values (v_p.ferme_id, v_ligne ->> 'nouveau_lot_code', p_date,
              (select race_id from public.animaux where id = v_p.mere_id))
      returning id into v_lot;
      perform lepus.affecter_cage(v_p.ferme_id, 'lot', v_lot, (v_ligne ->> 'cage_id')::uuid, p_date);
    end if;
    insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_portee_id, dest_lot_id)
    values (v_p.ferme_id, p_date, 'sevrage', v_qte, p_portee_id, v_lot);
    v_lots := v_lots || jsonb_build_object('lot_id', v_lot, 'quantite', v_qte);
  end loop;

  v_reste := lepus.effectif('portee', p_portee_id, null);
  if v_reste = 0 then
    update public.portees set statut = 'sevree', date_sevrage = p_date where id = p_portee_id;
    perform lepus.liberer_cage('portee', p_portee_id, p_date);
    perform lepus.clore_taches('portee', p_portee_id, array['sevrage']);
    perform lepus.clore_taches('portee', p_portee_id, array['pesee'], 'annulee');
  end if;

  return lepus.terminer_operation(p_operation_id, 'rpc_sevrer_portee',
    jsonb_build_object('lots', v_lots, 'reste_sous_la_mere', v_reste));
end;
$$;

-- =====================================================================
-- 7. Adoption, transfert entre lots, changement de cage
-- =====================================================================
create or replace function public.rpc_transferer(
  p_operation_id uuid, p_ferme_id uuid, p_type text, p_source_id uuid, p_destination_id uuid,
  p_quantite integer, p_date date, p_motif text default null, p_sujet_type text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_id uuid; v_statut text;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, lepus.roles('elevage_s'));

  if p_type = 'changement_cage' then
    -- p_source_id = sujet, p_destination_id = nouvelle cage, p_sujet_type = animal / portee / lot
    if lepus.ferme_du_sujet(p_sujet_type, p_source_id) is distinct from p_ferme_id then
      perform lepus.erreur('SUJET_INTROUVABLE', 'sujet introuvable dans cette ferme');
    end if;
    perform lepus.affecter_cage(p_ferme_id, p_sujet_type, p_source_id, p_destination_id, p_date);
    return lepus.terminer_operation(p_operation_id, 'rpc_transferer', jsonb_build_object('cage_id', p_destination_id));
  end if;

  if p_type = 'adoption' then
    if lepus.ferme_du_sujet('portee', p_source_id) is distinct from p_ferme_id
       or lepus.ferme_du_sujet('portee', p_destination_id) is distinct from p_ferme_id then
      perform lepus.erreur('PORTEE_INTROUVABLE', 'portée introuvable dans cette ferme');
    end if;
    if nullif(btrim(p_motif), '') is null then perform lepus.erreur('MOTIF_REQUIS', 'le motif de l''adoption est obligatoire'); end if;
    if (select statut from public.portees where id = p_destination_id) <> 'allaitement' then
      perform lepus.erreur('PORTEE_NON_ALLAITANTE', 'la portée d''accueil n''est plus sous la mère');
    end if;
    if p_date < lepus.debut_sujet('portee', p_destination_id) then
      perform lepus.erreur('DATE_AVANT_GROUPE', 'la portée d''accueil n''était pas encore née à cette date');
    end if;
    perform 1 from public.portees where id = p_destination_id for update;
    perform lepus.reserver_effectif('portee', p_source_id, p_date, p_quantite);
    insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_portee_id, dest_portee_id, motif)
    values (p_ferme_id, p_date, 'adoption', p_quantite, p_source_id, p_destination_id, p_motif)
    returning id into v_id;
    if lepus.effectif('portee', p_source_id, null) = 0 then
      perform lepus.liberer_cage('portee', p_source_id, p_date);
      perform lepus.clore_taches('portee', p_source_id, array['pesee','sevrage'], 'annulee');
    end if;

  elsif p_type = 'transfert' then
    if lepus.ferme_du_sujet('lot', p_source_id) is distinct from p_ferme_id
       or lepus.ferme_du_sujet('lot', p_destination_id) is distinct from p_ferme_id then
      perform lepus.erreur('LOT_INTROUVABLE', 'lot introuvable dans cette ferme');
    end if;
    select statut into v_statut from public.lots where id = p_destination_id for update;
    if v_statut = 'cloture' then perform lepus.erreur('LOT_CLOTURE', 'le lot de destination est clôturé'); end if;
    if p_date < lepus.debut_sujet('lot', p_destination_id) then
      perform lepus.erreur('DATE_AVANT_GROUPE', 'le lot de destination n''existait pas encore à cette date');
    end if;
    perform lepus.reserver_effectif('lot', p_source_id, p_date, p_quantite);
    insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_lot_id, dest_lot_id, motif)
    values (p_ferme_id, p_date, 'transfert', p_quantite, p_source_id, p_destination_id, p_motif)
    returning id into v_id;
    perform lepus.cloturer_lot_si_vide(p_source_id, p_date);
  else
    perform lepus.erreur('TYPE_INVALIDE', 'type attendu : adoption, transfert ou changement_cage');
  end if;

  return lepus.terminer_operation(p_operation_id, 'rpc_transferer', jsonb_build_object('mouvement_id', v_id));
end;
$$;

-- =====================================================================
-- 8. Mortalité
-- =====================================================================
create or replace function public.rpc_enregistrer_mortalite(
  p_operation_id uuid, p_ferme_id uuid, p_sujet_type text, p_sujet_id uuid, p_date date,
  p_quantite integer, p_cause_code text, p_constate_par uuid default null, p_observations text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_mort uuid := gen_random_uuid(); v_age int; v_qte int := coalesce(p_quantite, 1);
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, lepus.roles('mortalite_s'));
  if lepus.ferme_du_sujet(p_sujet_type, p_sujet_id) is distinct from p_ferme_id then
    perform lepus.erreur('SUJET_INTROUVABLE', 'sujet introuvable dans cette ferme');
  end if;
  if nullif(btrim(p_cause_code), '') is null then perform lepus.erreur('CAUSE_REQUISE', 'la cause présumée est obligatoire'); end if;
  if p_sujet_type = 'animal' and v_qte <> 1 then perform lepus.erreur('QUANTITE_INVALIDE', 'un animal identifié compte pour 1'); end if;

  perform lepus.reserver_effectif(p_sujet_type, p_sujet_id, p_date, v_qte);

  v_age := case p_sujet_type
    when 'animal' then p_date - (select date_naissance from public.animaux where id = p_sujet_id)
    when 'portee' then p_date - (select date_naissance from public.portees where id = p_sujet_id)
    when 'lot' then (select round(sum((p_date - p.date_naissance) * m.quantite)::numeric / nullif(sum(m.quantite), 0))::int
                     from public.mouvements_effectif m join public.portees p on p.id = m.source_portee_id
                     where m.dest_lot_id = p_sujet_id and m.type = 'sevrage' and m.annule_le is null)
  end;

  insert into public.mortalites (id, ferme_id, date_deces, animal_id, portee_id, lot_id, quantite, cause_code,
                                 age_jours, constate_par, observations)
  values (v_mort, p_ferme_id, p_date,
          case when p_sujet_type = 'animal' then p_sujet_id end,
          case when p_sujet_type = 'portee' then p_sujet_id end,
          case when p_sujet_type = 'lot' then p_sujet_id end,
          v_qte, p_cause_code, v_age, p_constate_par, p_observations);

  insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_portee_id, source_lot_id,
                                          source_animal_id, mortalite_id)
  values (p_ferme_id, p_date, 'mortalite', v_qte,
          case when p_sujet_type = 'portee' then p_sujet_id end,
          case when p_sujet_type = 'lot' then p_sujet_id end,
          case when p_sujet_type = 'animal' then p_sujet_id end, v_mort);

  if p_sujet_type = 'animal' then
    update public.animaux set statut = 'mort', date_sortie = p_date where id = p_sujet_id;
    perform lepus.liberer_cage('animal', p_sujet_id, p_date);
  elsif p_sujet_type = 'lot' then
    perform lepus.cloturer_lot_si_vide(p_sujet_id, p_date);
  elsif p_sujet_type = 'portee' and lepus.effectif('portee', p_sujet_id, null) = 0 then
    update public.portees set statut = 'perdue' where id = p_sujet_id and statut = 'allaitement';
    perform lepus.liberer_cage('portee', p_sujet_id, p_date);
    perform lepus.clore_taches('portee', p_sujet_id, array['pesee','sevrage'], 'annulee');
  end if;

  perform lepus.controler_mortalite(p_ferme_id, p_sujet_type, p_sujet_id, p_date);

  return lepus.terminer_operation(p_operation_id, 'rpc_enregistrer_mortalite',
    jsonb_build_object('mortalite_id', v_mort, 'age_jours', v_age,
                       'effectif_restant', lepus.effectif(p_sujet_type, p_sujet_id, null)));
end;
$$;

-- =====================================================================
-- 11. Sortie d'un animal : réforme, consommation, don
-- =====================================================================
create or replace function public.rpc_sortir_animal(
  p_operation_id uuid, p_animal_id uuid, p_date date, p_motif text, p_observations text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_a record;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  select * into v_a from public.animaux where id = p_animal_id and annule_le is null;
  if v_a.id is null then perform lepus.erreur('ANIMAL_INTROUVABLE', 'animal introuvable'); end if;
  perform lepus.exiger_role(v_a.ferme_id, lepus.roles('elevage_v'));
  if p_motif not in ('reforme','consommation','don') then
    perform lepus.erreur('MOTIF_INVALIDE', 'motif attendu : reforme, consommation ou don (décès et vente ont leur propre saisie)');
  end if;
  perform lepus.reserver_effectif('animal', p_animal_id, p_date, 1);
  insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_animal_id, observations)
  values (v_a.ferme_id, p_date, p_motif, 1, p_animal_id, p_observations);
  update public.animaux set statut = case when p_motif = 'reforme' then 'reforme' else 'sorti' end, date_sortie = p_date
  where id = p_animal_id;
  perform lepus.liberer_cage('animal', p_animal_id, p_date);
  return lepus.terminer_operation(p_operation_id, 'rpc_sortir_animal', jsonb_build_object('animal_id', p_animal_id));
end;
$$;

-- =====================================================================
-- 12. Dépense (en-tête + lignes) avec entrées de stock automatiques
-- p_depense = {"date_depense": "…", "fournisseur_id": "…", "mode_paiement_code": "especes",
--   "lignes": [{"categorie_code": "aliments", "produit_id": "…", "quantite": 4, "unite": "sac",
--               "montant": 26000, "numero_lot": "…", "date_peremption": "…"}]}
-- =====================================================================
create or replace function public.rpc_enregistrer_depense(p_operation_id uuid, p_ferme_id uuid, p_depense jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_dep uuid := gen_random_uuid(); v_l jsonb; v_ligne uuid; v_prod record;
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

-- =====================================================================
-- 13. Stock : ration du jour, inventaire, perte
-- ration     : {"date": "…", "moment": "matin", "cible": "lot", "lot_id": "…",
--               "lignes": [{"produit_id": "…", "quantite": 12}]}
-- inventaire : {"date": "…", "lignes": [{"produit_id": "…", "quantite_comptee": 80, "lot_fabrication_id": null}]}
-- perte      : {"date": "…", "produit_id": "…", "quantite": 2, "lot_fabrication_id": "…", "motif": "sac abîmé"}
-- =====================================================================
create or replace function public.rpc_mouvement_stock(p_operation_id uuid, p_ferme_id uuid, p_mode text, p_donnees jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_l jsonb; v_out jsonb := '[]'; v_date date := coalesce((p_donnees ->> 'date')::date, current_date);
  v_dispo numeric; v_ecart numeric; v_id uuid; v_unite_ok numeric; v_prod record;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  if p_mode = 'inventaire' then
    perform lepus.exiger_role(p_ferme_id, lepus.roles('elevage_v'));
  else
    perform lepus.exiger_role(p_ferme_id, lepus.roles('stock_s'));
  end if;
  if v_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date ne peut pas être dans le futur'); end if;

  if p_mode = 'ration' then
    for v_l in select * from jsonb_array_elements(p_donnees -> 'lignes') loop
      select * into v_prod from public.produits where id = (v_l ->> 'produit_id')::uuid and ferme_id = p_ferme_id;
      v_unite_ok := case when v_prod.unite_achat is not null and v_l ->> 'unite' = v_prod.unite_achat
                         then (v_l ->> 'quantite')::numeric * v_prod.facteur_achat
                         else (v_l ->> 'quantite')::numeric end;
      v_out := v_out || lepus.sortir_stock(p_ferme_id, (v_l ->> 'produit_id')::uuid, 'distribution', v_unite_ok, v_date,
                                           (v_l ->> 'lot_fabrication_id')::uuid, p_donnees ->> 'cible',
                                           (p_donnees ->> 'lot_id')::uuid, (p_donnees ->> 'batiment_id')::uuid,
                                           coalesce(p_donnees ->> 'moment', 'journee'));
    end loop;

  elsif p_mode = 'inventaire' then
    for v_l in select * from jsonb_array_elements(p_donnees -> 'lignes') loop
      perform 1 from public.produits where id = (v_l ->> 'produit_id')::uuid and ferme_id = p_ferme_id for update;
      if not found then perform lepus.erreur('PRODUIT_INTROUVABLE', 'produit introuvable dans cette ferme'); end if;
      v_dispo := lepus.stock_disponible((v_l ->> 'produit_id')::uuid, (v_l ->> 'lot_fabrication_id')::uuid);
      v_ecart := (v_l ->> 'quantite_comptee')::numeric - v_dispo;
      if v_ecart <> 0 then
        insert into public.mouvements_stock (ferme_id, date_mouvement, produit_id, lot_fabrication_id, type, quantite,
                                             valeur, motif)
        values (p_ferme_id, v_date, (v_l ->> 'produit_id')::uuid, (v_l ->> 'lot_fabrication_id')::uuid,
                case when v_ecart > 0 then 'ajustement_plus' else 'ajustement_moins' end, abs(v_ecart),
                round(abs(v_ecart) * coalesce(lepus.cout_moyen((v_l ->> 'produit_id')::uuid), 0)),
                'Inventaire du ' || lepus.jj_mm_aaaa(v_date) || coalesce(' : ' || (p_donnees ->> 'motif'), ''))
        returning id into v_id;
        v_out := v_out || jsonb_build_object('produit_id', v_l ->> 'produit_id', 'ecart', v_ecart, 'mouvement_stock_id', v_id);
      end if;
    end loop;

  elsif p_mode = 'perte' then
    if nullif(btrim(p_donnees ->> 'motif'), '') is null then perform lepus.erreur('MOTIF_REQUIS', 'le motif de la perte est obligatoire'); end if;
    v_out := v_out || lepus.sortir_stock(p_ferme_id, (p_donnees ->> 'produit_id')::uuid, 'perte',
                                         (p_donnees ->> 'quantite')::numeric, v_date,
                                         (p_donnees ->> 'lot_fabrication_id')::uuid, p_motif => p_donnees ->> 'motif');
  else
    perform lepus.erreur('MODE_INVALIDE', 'mode attendu : ration, inventaire ou perte');
  end if;

  return lepus.terminer_operation(p_operation_id, 'rpc_mouvement_stock', jsonb_build_object('mouvements', v_out));
end;
$$;

-- =====================================================================
-- 14. Intervention sanitaire (soin, vaccin…) avec sortie de stock
-- p_soin = {"date_intervention": "…", "type_code": "curatif", "lot_id": "…", "nb_sujets": 10,
--           "produit_id": "…", "quantite_produit": 20, "dose": "1 ml/L, 5 jours",
--           "intervenant_id": "…", "date_rappel": "…", "symptomes": "…", "diagnostic": "…"}
-- =====================================================================
create or replace function public.rpc_enregistrer_intervention(p_operation_id uuid, p_ferme_id uuid, p_soin jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_id uuid := gen_random_uuid(); v_date date := coalesce((p_soin ->> 'date_intervention')::date, current_date);
  v_prod record; v_sortie jsonb; v_fin date; v_sujet_type text; v_sujet uuid;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, lepus.roles('sante_s'));
  if v_date > current_date then perform lepus.erreur('DATE_FUTURE', 'la date ne peut pas être dans le futur'); end if;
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
          (p_soin ->> 'quantite_produit')::numeric, v_fin, (p_soin ->> 'intervenant_id')::uuid,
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

  return lepus.terminer_operation(p_operation_id, 'rpc_enregistrer_intervention',
    jsonb_build_object('intervention_id', v_id, 'fin_delai_attente', v_fin, 'stock', v_sortie));
end;
$$;

-- =====================================================================
-- 15. Validation d'une vente : une sortie d'effectif par ligne « lapin »
-- =====================================================================
create or replace function public.rpc_valider_vente(
  p_operation_id uuid, p_vente_id uuid, p_motif_derogation text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_v record; v_l record; v_type text; v_sujet uuid; v_fin date; v_n int := 0;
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

  update public.ventes set statut = 'validee', valide_le = now(), valide_par = lepus.utilisateur() where id = p_vente_id;
  return lepus.terminer_operation(p_operation_id, 'rpc_valider_vente',
    jsonb_build_object('vente_id', p_vente_id, 'lapins_sortis', v_n,
                       'montant', (select sum(montant) from public.vente_lignes where vente_id = p_vente_id and annule_le is null)));
end;
$$;

-- =====================================================================
-- 16. Annulation d'une vente validée
-- =====================================================================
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
  update public.ventes set statut = 'annulee', annule_le = now(), annule_par = lepus.utilisateur(), motif_annulation = p_motif
  where id = p_vente_id;

  select coalesce(sum(montant), 0) into v_encaisse from public.encaissements where vente_id = p_vente_id and annule_le is null;
  return lepus.terminer_operation(p_operation_id, 'rpc_annuler_vente',
    jsonb_build_object('vente_id', p_vente_id, 'montant_encaisse_a_rembourser', v_encaisse));
end;
$$;

-- =====================================================================
-- 17. Encaissement (paiement d'une vente ou autre recette)
-- =====================================================================
create or replace function public.rpc_encaisser(
  p_operation_id uuid, p_ferme_id uuid, p_montant numeric, p_mode_paiement_code text,
  p_date date default current_date, p_vente_id uuid default null, p_categorie_code text default 'vente',
  p_tiers_id uuid default null, p_reference text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_v record; v_total numeric; v_deja numeric; v_id uuid;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, lepus.roles('finance_s'));
  if p_vente_id is not null then
    select * into v_v from public.ventes where id = p_vente_id and ferme_id = p_ferme_id for update;
    if v_v.id is null then perform lepus.erreur('VENTE_INTROUVABLE', 'vente introuvable dans cette ferme'); end if;
    if v_v.statut <> 'validee' then perform lepus.erreur('VENTE_NON_VALIDEE', 'seule une vente validée peut être encaissée'); end if;
    select coalesce(sum(montant), 0) into v_total from public.vente_lignes where vente_id = p_vente_id and annule_le is null;
    select coalesce(sum(montant), 0) into v_deja from public.encaissements where vente_id = p_vente_id and annule_le is null;
    if v_deja + p_montant > v_total then
      perform lepus.erreur('MONTANT_SUPERIEUR_AU_DU', format('reste dû : %s FCFA', v_total - v_deja));
    end if;
  end if;
  insert into public.encaissements (ferme_id, date_encaissement, vente_id, categorie_code, tiers_id, montant,
                                    mode_paiement_code, reference)
  values (p_ferme_id, p_date, p_vente_id, case when p_vente_id is not null then 'vente' else p_categorie_code end,
          coalesce(p_tiers_id, v_v.client_id), p_montant, p_mode_paiement_code, p_reference)
  returning id into v_id;
  return lepus.terminer_operation(p_operation_id, 'rpc_encaisser',
    jsonb_build_object('encaissement_id', v_id, 'reste_du', case when p_vente_id is not null then v_total - v_deja - p_montant end));
end;
$$;

-- =====================================================================
-- 18. Calcul (ou recalcul) d'un bulletin de paie en brouillon
-- p_lignes = [{"type": "prime", "libelle": "Prime de rendement", "montant": 10000},
--             {"type": "heures_supp", "libelle": "Heures supp.", "base": 4, "taux": 5000}]
-- p_avances = [{"avance_id": "…", "montant": 20000}]
-- Cotisations : paramètres facultatifs « taux_cotisation_salariale » et
-- « taux_impot_salaire » de la ferme (aucun taux codé en dur).
-- =====================================================================
create or replace function public.rpc_calculer_bulletin(
  p_operation_id uuid, p_ferme_id uuid, p_personnel_id uuid, p_periode_debut date, p_periode_fin date,
  p_lignes jsonb default '[]', p_avances jsonb default '[]', p_salaire_base numeric default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_b record; v_id uuid; v_base numeric; v_l jsonb; v_m numeric; v_gains numeric; v_ret numeric;
  v_taux numeric; v_brut numeric; v_rang int; v_restant numeric;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, lepus.roles('paie'));
  select coalesce(p_salaire_base, salaire_base) into v_base from public.personnel where id = p_personnel_id and ferme_id = p_ferme_id;
  if v_base is null then perform lepus.erreur('SALAIRE_INCONNU', 'indiquez le salaire de base de cet employé'); end if;

  select * into v_b from public.bulletins_paie where personnel_id = p_personnel_id and periode_debut = p_periode_debut for update;
  if v_b.id is not null and v_b.statut <> 'brouillon' then
    perform lepus.erreur('BULLETIN_VERROUILLE', 'le bulletin de cette période est déjà validé');
  end if;
  if v_b.id is null then
    select count(*) + 1 into v_rang from public.bulletins_paie
    where ferme_id = p_ferme_id and date_trunc('month', periode_debut) = date_trunc('month', p_periode_debut);
    insert into public.bulletins_paie (ferme_id, code, personnel_id, periode_debut, periode_fin, salaire_base)
    values (p_ferme_id, 'PAIE-' || to_char(p_periode_debut, 'YYYY-MM') || '-' || lpad(v_rang::text, 3, '0'),
            p_personnel_id, p_periode_debut, p_periode_fin, v_base)
    returning id into v_id;
  else
    v_id := v_b.id;
    delete from public.lignes_paie where bulletin_id = v_id;
    update public.bulletins_paie set salaire_base = v_base, periode_fin = p_periode_fin where id = v_id;
  end if;

  for v_l in select * from jsonb_array_elements(coalesce(p_lignes, '[]')) loop
    v_m := coalesce((v_l ->> 'montant')::numeric, round((v_l ->> 'base')::numeric * (v_l ->> 'taux')::numeric));
    if v_l ->> 'type' in ('retenue','cotisation_salariale','impot') then v_m := -abs(v_m); else v_m := abs(v_m); end if;
    insert into public.lignes_paie (ferme_id, bulletin_id, type, libelle, base, taux, montant)
    values (p_ferme_id, v_id, v_l ->> 'type', coalesce(v_l ->> 'libelle', v_l ->> 'type'),
            (v_l ->> 'base')::numeric, (v_l ->> 'taux')::numeric, v_m);
  end loop;

  select v_base + coalesce(sum(montant) filter (where montant > 0), 0) into v_brut from public.lignes_paie where bulletin_id = v_id;
  v_taux := public.f_parametre(p_ferme_id, 'taux_cotisation_salariale');
  if v_taux is not null and v_taux > 0 then
    insert into public.lignes_paie (ferme_id, bulletin_id, type, libelle, base, taux, montant)
    values (p_ferme_id, v_id, 'cotisation_salariale', 'Cotisation sociale salariale', v_brut, v_taux, -round(v_brut * v_taux));
  end if;
  v_taux := public.f_parametre(p_ferme_id, 'taux_impot_salaire');
  if v_taux is not null and v_taux > 0 then
    insert into public.lignes_paie (ferme_id, bulletin_id, type, libelle, base, taux, montant)
    values (p_ferme_id, v_id, 'impot', 'Impôt sur le salaire', v_brut, v_taux, -round(v_brut * v_taux));
  end if;

  for v_l in select * from jsonb_array_elements(coalesce(p_avances, '[]')) loop
    select a.montant - coalesce((select -sum(lp.montant) from public.lignes_paie lp
                                 join public.bulletins_paie b on b.id = lp.bulletin_id
                                 where lp.avance_id = a.id and b.id <> v_id), 0)
      into v_restant
    from public.avances_personnel a
    where a.id = (v_l ->> 'avance_id')::uuid and a.personnel_id = p_personnel_id and a.annule_le is null;
    if v_restant is null then perform lepus.erreur('AVANCE_INTROUVABLE', 'avance introuvable pour cet employé'); end if;
    if (v_l ->> 'montant')::numeric > v_restant then
      perform lepus.erreur('AVANCE_DEPASSEE', format('il ne reste que %s FCFA à déduire sur cette avance', v_restant));
    end if;
    insert into public.lignes_paie (ferme_id, bulletin_id, type, libelle, montant, avance_id)
    values (p_ferme_id, v_id, 'avance_deduite', 'Remboursement d''avance', -abs((v_l ->> 'montant')::numeric),
            (v_l ->> 'avance_id')::uuid);
  end loop;

  select coalesce(sum(montant) filter (where montant > 0), 0), coalesce(-sum(montant) filter (where montant < 0), 0)
    into v_gains, v_ret from public.lignes_paie where bulletin_id = v_id;
  if v_base + v_gains - v_ret < 0 then perform lepus.erreur('NET_NEGATIF', 'les retenues dépassent le salaire'); end if;
  update public.bulletins_paie set total_gains = v_gains, total_retenues = v_ret, net_a_payer = v_base + v_gains - v_ret
  where id = v_id;

  return lepus.terminer_operation(p_operation_id, 'rpc_calculer_bulletin',
    jsonb_build_object('bulletin_id', v_id, 'salaire_base', v_base, 'total_gains', v_gains, 'total_retenues', v_ret,
                       'net_a_payer', v_base + v_gains - v_ret));
end;
$$;

-- =====================================================================
-- 19. Validation d'un bulletin (verrouillage ; PDF par une fonction serveur)
-- =====================================================================
create or replace function public.rpc_valider_bulletin(p_operation_id uuid, p_bulletin_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_b record;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  select * into v_b from public.bulletins_paie where id = p_bulletin_id and annule_le is null for update;
  if v_b.id is null then perform lepus.erreur('BULLETIN_INTROUVABLE', 'bulletin introuvable'); end if;
  perform lepus.exiger_role(v_b.ferme_id, lepus.roles('paie'));
  if v_b.statut <> 'brouillon' then perform lepus.erreur('BULLETIN_VERROUILLE', 'ce bulletin est déjà validé'); end if;
  update public.bulletins_paie set statut = 'valide', valide_le = now(), valide_par = lepus.utilisateur() where id = p_bulletin_id;
  return lepus.terminer_operation(p_operation_id, 'rpc_valider_bulletin',
    jsonb_build_object('bulletin_id', p_bulletin_id, 'net_a_payer', v_b.net_a_payer));
end;
$$;

-- =====================================================================
-- 20. Paiement d'un bulletin (partiel ou total) + dépense « personnel » liée
-- =====================================================================
create or replace function public.rpc_payer_bulletin(
  p_operation_id uuid, p_bulletin_id uuid, p_montant numeric, p_mode_paiement_code text,
  p_date date default current_date, p_reference text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_res jsonb; v_b record; v_deja numeric; v_pay uuid; v_dep uuid; v_nom text;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  select * into v_b from public.bulletins_paie where id = p_bulletin_id and annule_le is null for update;
  if v_b.id is null then perform lepus.erreur('BULLETIN_INTROUVABLE', 'bulletin introuvable'); end if;
  perform lepus.exiger_role(v_b.ferme_id, lepus.roles('paie'));
  if v_b.statut = 'brouillon' then perform lepus.erreur('BULLETIN_NON_VALIDE', 'validez le bulletin avant de le payer'); end if;
  if coalesce(p_montant, 0) <= 0 then perform lepus.erreur('MONTANT_INVALIDE', 'le montant doit être positif'); end if;
  select coalesce(sum(montant), 0) into v_deja from public.paiements_salaire where bulletin_id = p_bulletin_id and annule_le is null;
  if v_deja + p_montant > v_b.net_a_payer then
    perform lepus.erreur('MONTANT_SUPERIEUR_AU_DU', format('reste à payer : %s FCFA', v_b.net_a_payer - v_deja));
  end if;

  insert into public.paiements_salaire (ferme_id, bulletin_id, date_paiement, montant, mode_paiement_code, reference)
  values (v_b.ferme_id, p_bulletin_id, p_date, p_montant, p_mode_paiement_code, p_reference)
  returning id into v_pay;

  select prenom || ' ' || nom into v_nom from public.personnel where id = v_b.personnel_id;
  insert into public.depenses (ferme_id, date_depense, mode_paiement_code, reference_facture)
  values (v_b.ferme_id, p_date, p_mode_paiement_code, v_b.code)
  returning id into v_dep;
  insert into public.depense_lignes (ferme_id, depense_id, categorie_code, nature, description, montant, paiement_salaire_id)
  values (v_b.ferme_id, v_dep, 'personnel', 'charge', 'Salaire ' || v_b.code || ' — ' || v_nom, p_montant, v_pay);

  update public.bulletins_paie
  set statut = case when v_deja + p_montant >= v_b.net_a_payer then 'paye' else 'paye_partiel' end
  where id = p_bulletin_id;

  return lepus.terminer_operation(p_operation_id, 'rpc_payer_bulletin',
    jsonb_build_object('paiement_id', v_pay, 'depense_id', v_dep, 'reste_a_payer', v_b.net_a_payer - v_deja - p_montant));
end;
$$;

-- =====================================================================
-- 9. Annulation d'une saisie (correction tracée)
-- Autorisée aux rôles V, ou à l'auteur dans les 24 h.
-- p_objet_type : mortalite, mouvement, pesee, controle, saillie, intervention, mouvement_stock
-- =====================================================================
create or replace function public.rpc_annuler_operation(
  p_operation_id uuid, p_objet_type text, p_objet_id uuid, p_motif text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_res jsonb; v_ferme uuid; v_auteur uuid; v_cree timestamptz; v_m record; v_now timestamptz := now();
  v_user uuid := lepus.utilisateur(); v_table text; v_sujets jsonb := '[]'; v_s jsonb;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  if nullif(btrim(p_motif), '') is null then perform lepus.erreur('MOTIF_REQUIS', 'le motif de la correction est obligatoire'); end if;

  v_table := case p_objet_type
    when 'mortalite' then 'mortalites' when 'mouvement' then 'mouvements_effectif' when 'pesee' then 'pesees'
    when 'controle' then 'controles_portees' when 'saillie' then 'saillies'
    when 'intervention' then 'interventions_sanitaires' when 'mouvement_stock' then 'mouvements_stock' end;
  if v_table is null then perform lepus.erreur('TYPE_INVALIDE', 'type de saisie non annulable : ' || coalesce(p_objet_type, 'vide')); end if;

  execute format('select ferme_id, cree_par, cree_le from public.%I where id = $1 and annule_le is null for update', v_table)
    into v_ferme, v_auteur, v_cree using p_objet_id;
  if v_ferme is null then perform lepus.erreur('SAISIE_INTROUVABLE', 'saisie introuvable ou déjà annulée'); end if;
  if not (lepus.a_role(v_ferme, lepus.roles('elevage_v') || array['comptable'])
          or (v_auteur = v_user and v_cree > v_now - interval '24 hours' and lepus.est_membre(v_ferme))) then
    perform lepus.erreur('ACCES_REFUSE', 'seuls un responsable ou l''auteur (dans les 24 h) peuvent annuler cette saisie');
  end if;

  if p_objet_type = 'mortalite' then
    update public.mouvements_effectif set annule_le = v_now, annule_par = v_user, motif_annulation = p_motif
    where mortalite_id = p_objet_id and annule_le is null;
    update public.animaux a set statut = 'actif', date_sortie = null
    from public.mortalites mo where mo.id = p_objet_id and mo.animal_id = a.id and a.statut = 'mort';
    update public.portees p set statut = 'allaitement'
    from public.mortalites mo where mo.id = p_objet_id and mo.portee_id = p.id and p.statut = 'perdue'
      and p.date_sevrage is null;
    update public.lots l set statut = 'actif', date_cloture = null
    from public.mortalites mo where mo.id = p_objet_id and mo.lot_id = l.id and l.statut = 'cloture';

  elsif p_objet_type = 'mouvement' then
    select * into v_m from public.mouvements_effectif where id = p_objet_id;
    if v_m.type not in ('adoption','transfert','sevrage','ajustement_inventaire') then
      perform lepus.erreur('TYPE_NON_ANNULABLE',
        'ce mouvement s''annule par sa propre saisie (décès, vente, mise bas…)');
    end if;
    update public.mouvements_effectif set annule_le = v_now, annule_par = v_user, motif_annulation = p_motif
    where id = p_objet_id;
    -- Le groupe qui avait reçu les lapins ne doit pas devenir négatif
    if v_m.dest_portee_id is not null and lepus.effectif('portee', v_m.dest_portee_id, null) < 0
       or v_m.dest_lot_id is not null and lepus.effectif('lot', v_m.dest_lot_id, null) < 0 then
      perform lepus.erreur('ANNULATION_IMPOSSIBLE',
        'les lapins concernés sont déjà sortis du groupe d''arrivée (décès, vente…) : annulez d''abord ces saisies');
    end if;
    if v_m.type = 'sevrage' then
      update public.portees set statut = 'allaitement', date_sevrage = null
      where id = v_m.source_portee_id and statut = 'sevree';
    end if;
    if v_m.source_lot_id is not null then
      update public.lots set statut = 'actif', date_cloture = null where id = v_m.source_lot_id and statut = 'cloture';
    end if;

  elsif p_objet_type = 'saillie' then
    if exists (select 1 from public.portees where saillie_id = p_objet_id and annule_le is null) then
      perform lepus.erreur('ANNULATION_IMPOSSIBLE', 'cette saillie a déjà une portée');
    end if;
    perform lepus.clore_taches('saillie', p_objet_id, array['palpation','mise_bas'], 'annulee');

  elsif p_objet_type = 'intervention' then
    update public.mouvements_stock set annule_le = v_now, annule_par = v_user, motif_annulation = p_motif
    where intervention_id = p_objet_id and annule_le is null;
    update public.alertes set statut = 'resolue', resolue_le = v_now, resolue_par = v_user
    where type = 'delai_attente' and statut = 'active'
      and objet_id = (select coalesce(animal_id, portee_id, lot_id) from public.interventions_sanitaires where id = p_objet_id);

  elsif p_objet_type = 'mouvement_stock' then
    select * into v_m from public.mouvements_stock where id = p_objet_id;
    if v_m.depense_ligne_id is not null or v_m.intervention_id is not null then
      perform lepus.erreur('TYPE_NON_ANNULABLE', 'ce mouvement s''annule avec sa dépense ou son soin');
    end if;
  end if;

  execute format('update public.%I set annule_le = $1, annule_par = $2, motif_annulation = $3 where id = $4', v_table)
    using v_now, v_user, p_motif, p_objet_id;

  if p_objet_type = 'mouvement_stock' then
    if v_m.type in ('entree','ajustement_plus') and lepus.stock_disponible(v_m.produit_id) < 0 then
      perform lepus.erreur('ANNULATION_IMPOSSIBLE', 'le stock deviendrait négatif');
    end if;
  end if;

  return lepus.terminer_operation(p_operation_id, 'rpc_annuler_operation',
    jsonb_build_object('objet_type', p_objet_type, 'objet_id', p_objet_id, 'annule_le', v_now));
end;
$$;

-- =====================================================================
-- Droits d'exécution : uniquement les utilisateurs connectés
-- =====================================================================
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig
           from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname like 'rpc\_%' loop
    execute format('revoke execute on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
  -- Les outils internes ne sont pas appelables directement par l'application
  for f in select p.oid::regprocedure as sig
           from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'lepus'
             and p.proname not in ('role_dans','a_role','est_membre','mes_organisations','a_role_organisation',
                                   'utilisateur','normaliser') loop
    execute format('revoke execute on routine %s from public, anon, authenticated', f.sig);
  end loop;
end;
$$;
