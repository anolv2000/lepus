-- =====================================================================
-- LEPUS 2 — Vérification des paramètres de la ferme (phase 3, étape 6b)
-- Délais et seuils, listes propres à l'organisation, et écritures directes
-- (ferme, couleurs, races, bâtiments, cages) autorisées par la sécurité.
-- Transaction annulée : aucune donnée conservée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/10_parametres.sql
-- =====================================================================
\set QUIET on
begin;

create or replace function pg_temp.verifier(p_ok boolean, p_libelle text) returns void
language plpgsql as $$
begin
  if not coalesce(p_ok, false) then raise exception 'ÉCHEC : %', p_libelle; end if;
  raise notice 'OK  %', p_libelle;
end $$;

create or replace function pg_temp.doit_echouer(p_sql text, p_code text, p_libelle text) returns void
language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if position(p_code in sqlerrm) > 0 then
      raise notice 'OK  % (refusé : %)', p_libelle, left(sqlerrm, 110);
      return;
    end if;
    raise exception 'ÉCHEC : % — erreur inattendue : %', p_libelle, sqlerrm;
  end;
  raise exception 'ÉCHEC : % — aurait dû être refusé', p_libelle;
end $$;

create or replace function pg_temp.qui(p_profil uuid) returns void
language sql as $$ select set_config('request.jwt.claim.sub', p_profil::text, true) $$;

grant execute on all functions in schema pg_temp to authenticated;

insert into auth.users (id, email) values
  ('a1000000-0000-0000-0000-000000000001', 'p@exemple.bj'), ('a1000000-0000-0000-0000-000000000002', 'adm@exemple.bj'),
  ('a1000000-0000-0000-0000-000000000003', 'an@exemple.bj');
insert into public.profils (id, nom, prenom) values
  ('a1000000-0000-0000-0000-000000000002', 'Admin', 'Test'), ('a1000000-0000-0000-0000-000000000003', 'Animalier', 'Test');
\set P   'a1000000-0000-0000-0000-000000000001'
\set ADM 'a1000000-0000-0000-0000-000000000002'
\set AN  'a1000000-0000-0000-0000-000000000003'

set local role authenticated;
select pg_temp.qui(:'P');
select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme réglages', 'Tori', 'Aizan', 'Cyran') ->> 'ferme_id' as ferme \gset
-- Nouvelle ferme en attente : validation LEPUS simulée (voir 11_adhesion.sql)
reset role; update public.fermes set statut = 'active' where id = :'ferme'; set local role authenticated;
insert into public.membres_ferme (ferme_id, profil_id, role) values (:'ferme', :'ADM', 'administrateur'), (:'ferme', :'AN', 'animalier');

-- ---------------------------------------------------------------------
-- 1. Délais et seuils
-- ---------------------------------------------------------------------
select pg_temp.qui(:'ADM');
select public.rpc_modifier_parametre(:'ferme', 'age_sevrage', 35);
select pg_temp.verifier(public.f_parametre(:'ferme', 'age_sevrage') = 35
  and (select valeur = 30 from public.parametres where ferme_id is null and cle = 'age_sevrage'),
  'Paramètre : âge de sevrage 35 j pour la ferme, la valeur standard (30) ne change pas');
select public.rpc_modifier_parametre(:'ferme', 'age_sevrage', null) ->> 'standard' as std \gset
select pg_temp.verifier(:'std'::boolean
  and public.f_parametre(:'ferme', 'age_sevrage') = 30
  and exists (select 1 from public.parametres where ferme_id = :'ferme' and cle = 'age_sevrage'),
  'Paramètre : retour à la valeur standard (ligne de la ferme conservée)');
select public.rpc_modifier_parametre(:'ferme', 'seuil_mortalite_lot', 0.1);
select pg_temp.verifier(public.f_parametre(:'ferme', 'seuil_mortalite_lot') = 0.1, 'Seuil de mortalité des lots : 10 %');
select pg_temp.doit_echouer(format($$select public.rpc_modifier_parametre(%L, 'seuil_mortalite_lot', 1.5)$$, :'ferme'),
  'VALEUR_INVALIDE', 'Seuil : 150 % refusé');
select pg_temp.doit_echouer(format($$select public.rpc_modifier_parametre(%L, 'delai_palpation', 12.5)$$, :'ferme'),
  'VALEUR_INVALIDE', 'Délai : nombre de jours entier obligatoire');
select pg_temp.doit_echouer(format($$select public.rpc_modifier_parametre(%L, 'duree_gestation', 40)$$, :'ferme'),
  'PARAMETRES_INCOHERENTS', 'Gestation de 40 j hors de la fenêtre de mise bas (28-35) refusée');
select pg_temp.verifier(public.f_parametre(:'ferme', 'duree_gestation') = 31, 'Refus : rien n''a été enregistré');
select pg_temp.doit_echouer(format($$select public.rpc_modifier_parametre(%L, 'parametre_bidon', 1)$$, :'ferme'),
  'PARAMETRE_INCONNU', 'Paramètre inconnu refusé');
select public.rpc_modifier_parametre(:'ferme', 'taux_cotisation_salariale', 0.036);
select pg_temp.verifier(public.f_parametre(:'ferme', 'taux_cotisation_salariale') = 0.036
  and public.f_parametre(:'ferme', 'taux_impot_salaire') = 0,
  'Paie : cotisation 3,6 % fixée ; impôt à 0 (non appliqué)');
select pg_temp.qui(:'AN');
select pg_temp.doit_echouer(format($$select public.rpc_modifier_parametre(%L, 'age_sevrage', 28)$$, :'ferme'),
  'ACCES_REFUSE', 'Paramètres : l''animalier ne modifie rien');

-- ---------------------------------------------------------------------
-- 2. Listes propres à l'organisation
-- ---------------------------------------------------------------------
select pg_temp.qui(:'ADM');
select public.rpc_ajouter_valeur_liste(:'ferme', 'cause_mortalite', 'Coccidiose') as v1 \gset
select pg_temp.verifier(:'v1'::jsonb ->> 'code' = 'coccidiose'
  and (select organisation_id is not null and ordre = 8 from public.listes_valeurs where id = (:'v1'::jsonb ->> 'id')::uuid),
  'Liste : « Coccidiose » ajoutée aux causes de mortalité de l''organisation');
select pg_temp.doit_echouer(format($$select public.rpc_ajouter_valeur_liste(%L, 'cause_mortalite', '  COCCIDIOSE ')$$, :'ferme'),
  'VALEUR_EXISTANTE', 'Liste : doublon (casse, espaces) refusé');
select pg_temp.doit_echouer(format($$select public.rpc_ajouter_valeur_liste(%L, 'cause_mortalite', 'Prédation')$$, :'ferme'),
  'VALEUR_EXISTANTE', 'Liste : valeur standard déjà présente refusée');
select pg_temp.doit_echouer(format($$select public.rpc_ajouter_valeur_liste(%L, 'type_contrat', 'Stagiaire')$$, :'ferme'),
  'LISTE_NON_MODIFIABLE', 'Liste réservée (types de contrat) refusée');
select public.rpc_activer_valeur_liste(:'ferme', (:'v1'::jsonb ->> 'id')::uuid, false);
select public.rpc_ajouter_valeur_liste(:'ferme', 'cause_mortalite', 'Coccidiose') ->> 'reactivee' as reac \gset
select pg_temp.verifier(:'reac'::boolean
  and (select actif from public.listes_valeurs where id = (:'v1'::jsonb ->> 'id')::uuid),
  'Liste : valeur désactivée puis rajoutée = réactivée (pas de doublon)');
select pg_temp.doit_echouer(format($$select public.rpc_activer_valeur_liste(%L, (select id from public.listes_valeurs
  where organisation_id is null and liste = 'cause_mortalite' and code = 'maladie'), false)$$, :'ferme'),
  'VALEUR_NON_MODIFIABLE', 'Liste : une valeur standard ne peut pas être désactivée');

-- ---------------------------------------------------------------------
-- 3. Écritures directes (sécurité des tables)
-- ---------------------------------------------------------------------
update public.fermes set nom = 'Ferme réglée', localite = 'Allada' where id = :'ferme';
select pg_temp.verifier((select nom = 'Ferme réglée' and localite = 'Allada' from public.fermes where id = :'ferme'),
  'Ferme : nom et localité modifiés par l''administrateur');
insert into public.couleurs_boucle (ferme_id, nom, couleur_affichage, race_id)
select :'ferme', 'Rouge', '#C62828', id from public.races where code = 'HYB' and organisation_id is null;
insert into public.races (organisation_id, code, nom, type)
select organisation_id, 'LOC-TORI', 'Locale de Tori', 'locale' from public.fermes where id = :'ferme';
insert into public.batiments (ferme_id, nom, type) values (:'ferme', 'Bâtiment A', 'maternite') returning id as bat \gset
insert into public.cages (ferme_id, batiment_id, code, usage, capacite) values (:'ferme', :'bat', 'A-01', 'maternite', 1);
select pg_temp.verifier((select count(*) = 1 from public.couleurs_boucle where ferme_id = :'ferme')
  and (select count(*) = 1 from public.races where code = 'LOC-TORI')
  and (select count(*) = 1 from public.cages where ferme_id = :'ferme'),
  'Couleur de boucle, race locale, bâtiment et cage créés par l''administrateur');
select pg_temp.doit_echouer(format($$insert into public.couleurs_boucle (ferme_id, nom, couleur_affichage, race_id)
  select %L, 'Rose', 'rose', id from public.races where code = 'HYB' and organisation_id is null$$, :'ferme'),
  'couleurs_boucle_couleur_affichage_check', 'Couleur : code couleur invalide refusé');

select pg_temp.qui(:'AN');
update public.fermes set nom = 'Piratée' where id = :'ferme';
update public.couleurs_boucle set actif = false where ferme_id = :'ferme';
select pg_temp.verifier((select nom = 'Ferme réglée' from public.fermes where id = :'ferme')
  and (select bool_and(actif) from public.couleurs_boucle where ferme_id = :'ferme'),
  'Animalier : ses modifications de la ferme et des couleurs sont ignorées (sécurité des lignes)');
select pg_temp.doit_echouer(format($$insert into public.batiments (ferme_id, nom) values (%L, 'B')$$, :'ferme'),
  'row-level security', 'Animalier : ne crée pas de bâtiment');

rollback;
\echo 'Vérification des paramètres terminée : transaction annulée, aucune donnée conservée.'
