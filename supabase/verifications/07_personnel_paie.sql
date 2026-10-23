-- =====================================================================
-- LEPUS 2 — Vérification personnel, paie et comptes (phase 3, étape 5b)
-- Fiche du personnel (droits, salaire réservé, départ), avances, cycle
-- complet d'un bulletin (calcul, validation, paiements, dépense liée),
-- ajout de comptes et rôles. Transaction annulée : aucune donnée conservée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/07_personnel_paie.sql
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

-- Comptes : propriétaire, administrateur, comptable, responsable ; un compte « Koffi » pas encore membre
insert into auth.users (id, email, raw_user_meta_data) values
  ('70000000-0000-0000-0000-000000000001', 'cyran@exemple.bj', '{"nom":"Aizan","prenom":"Cyran"}'),
  ('70000000-0000-0000-0000-000000000002', 'admin@exemple.bj', null),
  ('70000000-0000-0000-0000-000000000003', 'compta@exemple.bj', null),
  ('70000000-0000-0000-0000-000000000004', 'resp@exemple.bj', null),
  ('70000000-0000-0000-0000-000000000005', 'Koffi@Exemple.bj', '{"nom":"Agossou","prenom":"Koffi"}');
insert into public.profils (id, nom, prenom, email) values
  ('70000000-0000-0000-0000-000000000002', 'Admin', 'Test', 'admin@exemple.bj'),
  ('70000000-0000-0000-0000-000000000003', 'Compta', 'Test', 'compta@exemple.bj'),
  ('70000000-0000-0000-0000-000000000004', 'Resp', 'Test', 'resp@exemple.bj');
\set P    '70000000-0000-0000-0000-000000000001'
\set ADM  '70000000-0000-0000-0000-000000000002'
\set CPT  '70000000-0000-0000-0000-000000000003'
\set RE   '70000000-0000-0000-0000-000000000004'
\set KOF  '70000000-0000-0000-0000-000000000005'

set local role authenticated;
select pg_temp.qui(:'P');
select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme paie', 'Tori', 'Aizan', 'Cyran') ->> 'ferme_id' as ferme \gset
-- Nouvelle ferme en attente : validation LEPUS simulée (voir 11_adhesion.sql)
reset role; update public.fermes set statut = 'active' where id = :'ferme'; set local role authenticated;
insert into public.membres_ferme (ferme_id, profil_id, role) values
  (:'ferme', :'ADM', 'administrateur'), (:'ferme', :'CPT', 'comptable'), (:'ferme', :'RE', 'responsable_elevage');

-- ---------------------------------------------------------------------
-- 1. Fiche du personnel
-- ---------------------------------------------------------------------
select pg_temp.qui(:'ADM');
select public.rpc_enregistrer_personnel(gen_random_uuid(), :'ferme', jsonb_build_object(
  'nom', 'Agossou', 'prenom', 'Koffi', 'fonction_code', 'animalier', 'type_contrat_code', 'salarie',
  'telephone', '97 00 00 01', 'email', 'Koffi@exemple.bj', 'date_debut', current_date - 200)) ->> 'personnel_id' as fiche_k \gset
select pg_temp.verifier((select actif and profil_id is null and email = 'koffi@exemple.bj' from public.personnel where id = :'fiche_k'),
  'Personnel : fiche créée par l''administrateur, e-mail en minuscules, pas de compte relié (Koffi pas encore membre)');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_personnel(gen_random_uuid(), %L,
  jsonb_build_object('id', %L, 'salaire_base', 90000))$$, :'ferme', :'fiche_k'),
  'SALAIRE_RESERVE', 'Personnel : l''administrateur ne fixe pas de salaire');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_personnel(gen_random_uuid(), %L,
  jsonb_build_object('nom', 'X', 'prenom', 'Y', 'fonction_code', 'sorcier', 'type_contrat_code', 'salarie'))$$, :'ferme'),
  'FONCTION_INVALIDE', 'Personnel : fonction hors liste refusée');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_personnel(gen_random_uuid(), %L,
  jsonb_build_object('nom', 'X', 'prenom', 'Y', 'fonction_code', 'animalier', 'type_contrat_code', 'salarie', 'email', 'pas-un-mail'))$$, :'ferme'),
  'EMAIL_INVALIDE', 'Personnel : e-mail invalide refusé');

select pg_temp.qui(:'CPT');
select public.rpc_enregistrer_personnel(gen_random_uuid(), :'ferme', jsonb_build_object('id', :'fiche_k', 'salaire_base', 85000));
select pg_temp.verifier((select salaire_base = 85000 from public.f_salaires(:'ferme') where personnel_id = :'fiche_k'),
  'Personnel : le comptable fixe le salaire (85 000), lu par f_salaires');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_personnel(gen_random_uuid(), %L,
  jsonb_build_object('id', %L, 'telephone', '0'))$$, :'ferme', :'fiche_k'),
  'ACCES_REFUSE', 'Personnel : le comptable ne modifie que le salaire');
select pg_temp.qui(:'RE');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_personnel(gen_random_uuid(), %L,
  jsonb_build_object('nom', 'X', 'prenom', 'Y', 'fonction_code', 'animalier', 'type_contrat_code', 'salarie'))$$, :'ferme'),
  'ACCES_REFUSE', 'Personnel : le responsable d''élevage ne crée pas de fiche');
select pg_temp.verifier(not exists (select 1 from public.f_salaires(:'ferme')),
  'Salaires : invisibles pour le responsable d''élevage');

select pg_temp.qui(:'P');
select public.rpc_enregistrer_personnel(gen_random_uuid(), :'ferme', jsonb_build_object(
  'nom', 'Houndo', 'prenom', 'Audrey', 'fonction_code', 'agent_sante', 'type_contrat_code', 'veterinaire_externe',
  'date_debut', current_date - 100, 'salaire_base', 40000)) ->> 'personnel_id' as audrey \gset
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_personnel(gen_random_uuid(), %L,
  jsonb_build_object('id', %L, 'date_fin', current_date - 150))$$, :'ferme', :'audrey'),
  'DATE_INVALIDE', 'Départ : pas avant l''arrivée');
select public.rpc_enregistrer_personnel(gen_random_uuid(), :'ferme', jsonb_build_object('id', :'audrey', 'date_fin', current_date - 1));
select pg_temp.verifier((select not p.actif and p.date_fin = current_date - 1 and p.nom = 'Houndo' and s.salaire_base = 40000
                         from public.f_salaires(:'ferme') s join public.personnel p on p.id = s.personnel_id where p.id = :'audrey'),
  'Départ : fiche inactive, conservée avec son nom et son salaire');

-- ---------------------------------------------------------------------
-- 2. Comptes de la ferme
-- ---------------------------------------------------------------------
select pg_temp.qui(:'ADM');
select pg_temp.doit_echouer(format($$select public.rpc_ajouter_membre(gen_random_uuid(), %L, 'inconnu@exemple.bj', 'animalier')$$, :'ferme'),
  'COMPTE_INEXISTANT', 'Compte : e-mail sans compte → la personne doit d''abord créer son compte');
select pg_temp.doit_echouer(format($$select public.rpc_ajouter_membre(gen_random_uuid(), %L, 'koffi@exemple.bj', 'proprietaire')$$, :'ferme'),
  'ACCES_REFUSE', 'Compte : l''administrateur ne nomme pas de propriétaire');
select public.rpc_ajouter_membre(gen_random_uuid(), :'ferme', ' KOFFI@exemple.BJ ', 'animalier') as ajout \gset
select pg_temp.verifier((:'ajout'::jsonb ->> 'personnel_relie') = :'fiche_k'
  and (select role = 'animalier' and nom = 'Agossou' and personnel_id = :'fiche_k' from public.v_membres
       where ferme_id = :'ferme' and profil_id = :'KOF'),
  'Compte ajouté par e-mail (casse ignorée) : profil créé, rôle animalier, fiche du personnel au même e-mail reliée');
select pg_temp.doit_echouer(format($$select public.rpc_ajouter_membre(gen_random_uuid(), %L, 'koffi@exemple.bj', 'animalier')$$, :'ferme'),
  'DEJA_MEMBRE', 'Compte : déjà membre');
select pg_temp.qui(:'KOF');
select pg_temp.verifier(lepus.role_dans(:'ferme') = 'animalier'
  and (select count(*) = 5 from public.v_membres where ferme_id = :'ferme'),
  'Le nouveau membre accède à la ferme et voit les 5 comptes');
select pg_temp.doit_echouer(format($$select public.rpc_ajouter_membre(gen_random_uuid(), %L, 'x@exemple.bj', 'animalier')$$, :'ferme'),
  'ACCES_REFUSE', 'Compte : un animalier n''ajoute personne');

select pg_temp.qui(:'ADM');
select membre_id as m_kof from public.v_membres where ferme_id = :'ferme' and profil_id = :'KOF' \gset
select membre_id as m_p from public.v_membres where ferme_id = :'ferme' and profil_id = :'P' \gset
select public.rpc_modifier_membre(gen_random_uuid(), :'ferme', :'m_kof', 'responsable_elevage', true);
select public.rpc_modifier_membre(gen_random_uuid(), :'ferme', :'m_kof', 'responsable_elevage', false);
select pg_temp.qui(:'KOF');
select pg_temp.verifier(lepus.role_dans(:'ferme') is null, 'Compte désactivé : plus d''accès à la ferme (ligne conservée)');
select pg_temp.qui(:'ADM');
select pg_temp.doit_echouer(format($$select public.rpc_modifier_membre(gen_random_uuid(), %L, %L, 'animalier', true)$$, :'ferme', :'m_p'),
  'ACCES_REFUSE', 'Compte : l''administrateur ne touche pas au propriétaire');
select pg_temp.qui(:'P');
select pg_temp.doit_echouer(format($$select public.rpc_modifier_membre(gen_random_uuid(), %L, %L, 'administrateur', true)$$, :'ferme', :'m_p'),
  'DERNIER_PROPRIETAIRE', 'Compte : la ferme garde au moins un propriétaire');
select pg_temp.doit_echouer(format($$select public.rpc_modifier_membre(gen_random_uuid(), %L, %L, 'proprietaire', false)$$, :'ferme', :'m_p'),
  'DERNIER_PROPRIETAIRE', 'Compte : le dernier propriétaire ne peut pas être désactivé');

-- ---------------------------------------------------------------------
-- 3. Avances et bulletin
-- ---------------------------------------------------------------------
select pg_temp.qui(:'ADM');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_avance(gen_random_uuid(), %L, %L, 10000, 'especes')$$, :'ferme', :'fiche_k'),
  'ACCES_REFUSE', 'Avance : réservée au propriétaire et au comptable');
select pg_temp.qui(:'CPT');
select public.rpc_enregistrer_avance(gen_random_uuid(), :'ferme', :'fiche_k', 20000, 'mobile_money', current_date - 10) ->> 'avance_id' as avance \gset
select pg_temp.verifier((select reste = 20000 and deduit = 0 from public.v_avances where avance_id = :'avance'),
  'Avance de 20 000 enregistrée, rien de déduit');

select date_trunc('month', current_date)::date as debut, (date_trunc('month', current_date) + interval '1 month - 1 day')::date as fin \gset
select public.rpc_calculer_bulletin(gen_random_uuid(), :'ferme', :'fiche_k', :'debut', :'fin',
  '[{"type":"prime","libelle":"Prime de rendement","montant":10000}]',
  jsonb_build_array(jsonb_build_object('avance_id', :'avance', 'montant', 15000))) as bul \gset
select (:'bul'::jsonb ->> 'bulletin_id') as bul_id \gset
select pg_temp.verifier((:'bul'::jsonb ->> 'net_a_payer')::numeric = 80000
  and (select statut = 'brouillon' and personnel_nom = 'Koffi Agossou' and reste_a_payer = 80000 from public.v_bulletins where bulletin_id = :'bul_id')
  and (select deduit = 15000 and reste = 5000 from public.v_avances where avance_id = :'avance'),
  'Bulletin : 85 000 + prime 10 000 − avance 15 000 = 80 000 net ; avance : 5 000 restent à déduire');
select pg_temp.doit_echouer(format($$select public.rpc_payer_bulletin(gen_random_uuid(), %L, 1000, 'especes')$$, :'bul_id'),
  'BULLETIN_NON_VALIDE', 'Paiement : refusé tant que le bulletin n''est pas validé');
select public.rpc_valider_bulletin(gen_random_uuid(), :'bul_id');
select pg_temp.doit_echouer(format($$select public.rpc_calculer_bulletin(gen_random_uuid(), %L, %L, %L, %L)$$,
  :'ferme', :'fiche_k', :'debut', :'fin'), 'BULLETIN_VERROUILLE', 'Bulletin validé : plus recalculable');
select public.rpc_payer_bulletin(gen_random_uuid(), :'bul_id', 50000, 'especes');
select public.rpc_payer_bulletin(gen_random_uuid(), :'bul_id', 30000, 'mobile_money');
select pg_temp.verifier((select statut = 'paye' and paye = 80000 and reste_a_payer = 0 from public.v_bulletins where bulletin_id = :'bul_id')
  and (select count(*) = 2 and sum(montant) = 80000 from public.v_depense_lignes
       where ferme_id = :'ferme' and categorie_code = 'personnel' and paiement_salaire_id is not null),
  'Bulletin payé en 2 fois : statut payé, 2 dépenses « personnel » (80 000) visibles dans les dépenses');
select pg_temp.doit_echouer(format($$select public.rpc_payer_bulletin(gen_random_uuid(), %L, 1, 'especes')$$, :'bul_id'),
  'MONTANT_SUPERIEUR_AU_DU', 'Paiement : rien au-delà du net');

select pg_temp.qui(:'RE');
select pg_temp.verifier((select count(*) = 0 from public.v_bulletins where ferme_id = :'ferme')
  and (select count(*) = 0 from public.v_avances where ferme_id = :'ferme'),
  'Bulletins et avances invisibles pour le responsable d''élevage');

rollback;
\echo 'Vérification personnel, paie et comptes terminée : transaction annulée, aucune donnée conservée.'
