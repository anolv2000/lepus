-- =====================================================================
-- LEPUS 2 — Vérification de l'ajout et de la sortie des reproducteurs
-- Achat et don par l'animalier, numéro en double refusé, décès (animalier)
-- avec annulation des tâches de la femelle, réforme (responsable), droits.
-- Transaction annulée : aucune donnée conservée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/16_sortie_reproducteurs.sql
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

insert into auth.users (id) values
  ('16000000-0000-0000-0000-000000000001'), ('16000000-0000-0000-0000-000000000002'),
  ('16000000-0000-0000-0000-000000000003'), ('16000000-0000-0000-0000-000000000004');
insert into public.profils (id, nom, prenom) values
  ('16000000-0000-0000-0000-000000000002', 'Responsable', 'Élevage'),
  ('16000000-0000-0000-0000-000000000003', 'Animalier', 'Test'),
  ('16000000-0000-0000-0000-000000000004', 'Comptable', 'Test');
\set P   '16000000-0000-0000-0000-000000000001'
\set RE  '16000000-0000-0000-0000-000000000002'
\set AN  '16000000-0000-0000-0000-000000000003'
\set CPT '16000000-0000-0000-0000-000000000004'

set local role authenticated;
select pg_temp.qui(:'P');
select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme reproducteurs', 'Tori', 'Aizan', 'Cyran') ->> 'ferme_id' as ferme \gset
reset role; update public.fermes set statut = 'active' where id = :'ferme'; set local role authenticated;
insert into public.membres_ferme (ferme_id, profil_id, role) values
  (:'ferme', :'RE', 'responsable_elevage'), (:'ferme', :'AN', 'animalier'), (:'ferme', :'CPT', 'comptable');
insert into public.couleurs_boucle (ferme_id, nom, couleur_affichage, race_id)
select :'ferme', 'Jaune', '#E8C547', id from public.races where code = 'HYB' and organisation_id is null
returning id as jaune \gset

-- ---------------------------------------------------------------------
-- 1. Ajout (achat, don) par l'animalier, comme dans le formulaire
-- ---------------------------------------------------------------------
select pg_temp.qui(:'AN');
select public.rpc_enregistrer_animal(gen_random_uuid(), :'ferme', jsonb_build_object(
  'code', 'J-A200', 'sexe', 'F', 'couleur_boucle_id', :'jaune', 'origine', 'achete',
  'date_naissance', (current_date - 200)::text, 'date_naissance_estimee', true,
  'date_entree', (current_date - 60)::text, 'categorie', 'reproducteur')) ->> 'animal_id' as femelle \gset
select public.rpc_enregistrer_animal(gen_random_uuid(), :'ferme', jsonb_build_object(
  'code', 'J-M201', 'sexe', 'M', 'couleur_boucle_id', :'jaune', 'origine', 'don',
  'date_naissance', (current_date - 220)::text, 'date_naissance_estimee', false,
  'date_entree', (current_date - 60)::text, 'categorie', 'reproducteur', 'observations', 'Don du voisin')) ->> 'animal_id' as male \gset
select pg_temp.verifier((select count(*) = 2 and bool_and(statut = 'actif' and categorie = 'reproducteur')
                         from public.animaux where ferme_id = :'ferme'),
  'Achat et don par l''animalier : 2 reproducteurs actifs');
select pg_temp.verifier((select origine = 'don' and date_naissance_estimee = false from public.animaux where id = :'male'),
  'Don : origine et date de naissance exacte gardées');
select pg_temp.verifier((select count(*) = 2 from public.mouvements_effectif where ferme_id = :'ferme' and type = 'achat'),
  'Entrées dans l''effectif (mouvement « achat »)');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_animal(gen_random_uuid(), %L, jsonb_build_object(
  'code', 'j-a 200', 'sexe', 'F', 'couleur_boucle_id', %L, 'origine', 'achete', 'date_naissance', '2026-01-01'))$$,
  :'ferme', :'jaune'), 'animaux_ferme_id_code_key', 'Numéro de boucle déjà pris (casse et espaces ignorés) : refusé');
select pg_temp.qui(:'CPT');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_animal(gen_random_uuid(), %L, jsonb_build_object(
  'code', 'J-A300', 'sexe', 'F', 'couleur_boucle_id', %L, 'origine', 'achete', 'date_naissance', '2026-01-01'))$$,
  :'ferme', :'jaune'), 'ACCES_REFUSE', 'Ajout refusé au comptable');

-- ---------------------------------------------------------------------
-- 2. Décès d'une femelle saillie (animalier) : tâches annulées
-- ---------------------------------------------------------------------
select pg_temp.qui(:'AN');
select public.rpc_enregistrer_saillie(gen_random_uuid(), :'ferme', :'femelle', :'male', current_date - 3);
select pg_temp.verifier((select count(*) = 1 from public.taches where ferme_id = :'ferme' and type = 'palpation' and statut = 'a_faire'),
  'Saillie : tâche de palpation à faire');
select pg_temp.doit_echouer(format($$select public.rpc_sortir_animal(gen_random_uuid(), %L, current_date, 'reforme')$$, :'femelle'),
  'ACCES_REFUSE', 'Réforme refusée à l''animalier');
select public.rpc_enregistrer_mortalite(gen_random_uuid(), :'ferme', 'animal', :'femelle', current_date, 1,
  (select code from public.listes_valeurs where liste = 'cause_mortalite' and actif limit 1), null, 'Trouvée morte au matin');
select pg_temp.verifier((select statut = 'mort' and date_sortie = current_date from public.animaux where id = :'femelle'),
  'Décès : femelle sortie du cheptel (statut « mort »)');
select pg_temp.verifier((select count(*) = 1 from public.mortalites where animal_id = :'femelle'),
  'Décès : mortalité enregistrée');
select pg_temp.verifier((select count(*) = 0 from public.taches where ferme_id = :'ferme' and statut = 'a_faire'
                           and type in ('palpation', 'mise_bas')),
  'Décès : la palpation prévue de la femelle est annulée');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_mortalite(gen_random_uuid(), %L, 'animal', %L, current_date, 1, 'autre')$$,
  :'ferme', :'femelle'), 'EFFECTIF', 'Un animal mort ne peut pas mourir deux fois');

-- ---------------------------------------------------------------------
-- 3. Réforme du mâle (responsable d'élevage)
-- ---------------------------------------------------------------------
select pg_temp.qui(:'RE');
select public.rpc_sortir_animal(gen_random_uuid(), :'male', current_date, 'reforme', 'Trop âgé');
select pg_temp.verifier((select statut = 'reforme' and date_sortie = current_date from public.animaux where id = :'male'),
  'Réforme : mâle sorti du cheptel');
select pg_temp.verifier((select count(*) = 0 from public.animaux where ferme_id = :'ferme' and statut = 'actif'),
  'Plus aucun reproducteur actif');
select pg_temp.doit_echouer(format($$select public.rpc_sortir_animal(gen_random_uuid(), %L, current_date, 'vente')$$, :'male'),
  'MOTIF_INVALIDE', 'La vente passe par Ventes, pas par la sortie');

rollback;
\echo 'Vérification ajout et sortie des reproducteurs : terminée'
