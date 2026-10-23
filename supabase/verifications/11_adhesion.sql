-- =====================================================================
-- LEPUS 2 — Vérification comptes et fermes : création d'une ferme (en
-- attente, assistant de démarrage), validation par LEPUS, code de ferme,
-- demandes d'adhésion (inscription et compte existant), acceptation avec
-- rôle corrigé, refus, annulation. Transaction annulée : aucune donnée conservée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/11_adhesion.sql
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
language sql as $$ select set_config('request.jwt.claim.sub', coalesce(p_profil::text, ''), true) $$;

grant execute on all functions in schema pg_temp to authenticated, anon;

-- Comptes : Cyran (administrateur LEPUS), Ama (crée sa ferme), Koffi (compte existant), Afi (animalier déjà membre)
insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values
  ('b1000000-0000-0000-0000-000000000001', 'cyran@lepus.bj', '{"nom":"Aizan","prenom":"Cyran"}', now()),
  ('b1000000-0000-0000-0000-000000000002', 'ama@exemple.bj', '{"nom":"Houngbo","prenom":"Ama"}', now()),
  ('b1000000-0000-0000-0000-000000000003', 'koffi@exemple.bj', '{"nom":"Agossou","prenom":"Koffi"}', now()),
  ('b1000000-0000-0000-0000-000000000004', 'afi@exemple.bj', '{"nom":"Dossa","prenom":"Afi"}', now());
insert into public.profils (id, nom, prenom, email) values
  ('b1000000-0000-0000-0000-000000000001', 'Aizan', 'Cyran', 'cyran@lepus.bj'),
  ('b1000000-0000-0000-0000-000000000004', 'Dossa', 'Afi', 'afi@exemple.bj');
insert into public.administrateurs_lepus (profil_id) values ('b1000000-0000-0000-0000-000000000001');
\set CY  'b1000000-0000-0000-0000-000000000001'
\set AMA 'b1000000-0000-0000-0000-000000000002'
\set KOF 'b1000000-0000-0000-0000-000000000003'
\set AFI 'b1000000-0000-0000-0000-000000000004'

set local role authenticated;

-- ---------------------------------------------------------------------
-- 1. Création d'une ferme : en attente, avec l'assistant de démarrage
-- ---------------------------------------------------------------------
select pg_temp.qui(:'AMA');
select id as race from public.races where code = 'NZW' and organisation_id is null \gset
select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme Houngbo', 'Allada', 'Houngbo', 'Ama', '+229 97 00 00 00', null, null,
  jsonb_build_object(
    'batiments', jsonb_build_array(
      jsonb_build_object('nom', 'Maternité', 'type', 'maternite', 'cages', 3, 'prefixe', 'M', 'usage', 'maternite', 'capacite', 1),
      jsonb_build_object('nom', 'Engraissement', 'type', 'engraissement', 'cages', 2, 'usage', 'engraissement', 'capacite', 8),
      jsonb_build_object('nom', '   ')),
    'couleurs', jsonb_build_array(jsonb_build_object('nom', 'Bleu', 'couleur_affichage', '#1E88E5', 'race_id', :'race'))
  )) as r \gset
select (:'r'::jsonb) ->> 'ferme_id' as ferme, (:'r'::jsonb) ->> 'code' as code \gset

select pg_temp.verifier((:'r'::jsonb) ->> 'statut' = 'en_attente', 'Nouvelle ferme : en attente de validation LEPUS');
select pg_temp.verifier(length(:'code') = 6 and :'code' ~ '^[A-HJKMNP-Z2-9]{6}$', 'Code de ferme à 6 caractères lisibles : ' || :'code');
select pg_temp.verifier(lepus.role_dans(:'ferme') is null, 'Ferme en attente : aucun droit, même pour le propriétaire');
select pg_temp.verifier((select count(*) from public.fermes where id = :'ferme') = 0, 'Ferme en attente : invisible en lecture directe');
select pg_temp.verifier(public.rpc_mes_fermes() -> 'fermes' -> 0 ->> 'statut' = 'en_attente', 'Mes fermes : la ferme apparaît avec son statut');
select pg_temp.verifier((public.rpc_mes_fermes() ->> 'admin_lepus')::boolean = false, 'Ama n''est pas administratrice LEPUS');
select pg_temp.verifier((select telephone from public.profils where id = :'AMA') = '+229 97 00 00 00', 'Profil complété (téléphone)');
select pg_temp.doit_echouer($$select public.rpc_fermes_a_valider()$$, 'ACCES_REFUSE', 'Fermes à valider : réservé à LEPUS');
select pg_temp.doit_echouer(format($$select public.rpc_valider_ferme(gen_random_uuid(), %L, true)$$, :'ferme'),
                            'ACCES_REFUSE', 'Une propriétaire ne valide pas sa propre ferme');
select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme Houngbo 2', 'Allada') ->> 'statut' as s2 \gset
select pg_temp.doit_echouer($$select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme Houngbo 3', 'Allada')$$,
                            'TROP_DE_DEMANDES', 'Pas plus de deux fermes en attente par compte');

-- ---------------------------------------------------------------------
-- 2. Validation par l'administrateur LEPUS
-- ---------------------------------------------------------------------
select pg_temp.qui(:'CY');
select pg_temp.verifier(jsonb_array_length(public.rpc_fermes_a_valider()) = 2, 'LEPUS voit les 2 fermes à valider');
select pg_temp.verifier((select (f ->> 'cages')::int = 5 and (f ->> 'batiments')::int = 2
                         from jsonb_array_elements(public.rpc_fermes_a_valider()) f where f ->> 'id' = :'ferme'),
                        'Démarrage : 2 bâtiments et 5 cages créés (bâtiment sans nom ignoré)');
select pg_temp.doit_echouer(format($$select public.rpc_valider_ferme(gen_random_uuid(), %L, false)$$, :'ferme'),
                            'MOTIF_REQUIS', 'Refus sans motif refusé');
select public.rpc_valider_ferme(gen_random_uuid(), :'ferme', true) ->> 'statut' as v \gset
select pg_temp.verifier(:'v' = 'active', 'Ferme validée par LEPUS');
select public.rpc_valider_ferme(gen_random_uuid(), (select f ->> 'id' from jsonb_array_elements(public.rpc_fermes_a_valider()) f
                                                    where f ->> 'nom' = 'Ferme Houngbo 2')::uuid,
                                false, 'Doublon de la ferme Houngbo') ->> 'statut' as v2 \gset
select pg_temp.verifier(:'v2' = 'refusee', 'Seconde ferme refusée avec motif');
select pg_temp.doit_echouer(format($$select public.rpc_valider_ferme(gen_random_uuid(), %L, true)$$, :'ferme'),
                            'FERME_INTROUVABLE', 'Une ferme déjà validée ne se valide pas deux fois');

select pg_temp.qui(:'AMA');
select pg_temp.verifier(lepus.role_dans(:'ferme') = 'proprietaire', 'Après validation : Ama est propriétaire de sa ferme');
select pg_temp.verifier((select array_agg(code order by code) from public.cages where ferme_id = :'ferme')
                        = array['E01','E02','M01','M02','M03'], 'Cages numérotées par bâtiment (M01…, E01…)');
select pg_temp.verifier((select count(*) from public.couleurs_boucle where ferme_id = :'ferme' and race_id = :'race') = 1,
                        'Démarrage : couleur de boucle reliée à la race');
select pg_temp.verifier((select count(*) from public.notifications where profil_id = :'AMA' and titre like 'Ferme validée%') = 1,
                        'Ama est prévenue de la validation');
select pg_temp.verifier((select f ->> 'motif_refus' from jsonb_array_elements(public.rpc_mes_fermes() -> 'fermes') f
                         where f ->> 'statut' = 'refusee') = 'Doublon de la ferme Houngbo', 'Ferme refusée : motif visible');
select pg_temp.doit_echouer(format($$update public.fermes set statut = 'active' where id = %L$$, :'ferme'),
                            'permission denied', 'Le statut ne se modifie pas directement');
update public.fermes set localite = 'Allada centre' where id = :'ferme';
select pg_temp.verifier((select localite from public.fermes where id = :'ferme') = 'Allada centre', 'Nom et localité restent modifiables');

-- Seconde ferme dans une organisation déjà validée : ouverte tout de suite
select organisation_id as org from public.fermes where id = :'ferme' \gset
select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme Houngbo Sud', 'Toffo', null, null, null, null, :'org') ->> 'statut' as s3 \gset
select pg_temp.verifier(:'s3' = 'active', 'Ferme ajoutée à l''organisation validée : active immédiatement');
select pg_temp.doit_echouer($$select public.rpc_creer_ferme(gen_random_uuid(), 'ferme houngbo sud', 'Toffo', null, null, null, null, $$
                            || quote_literal(:'org') || $$)$$, 'NOM_DEJA_PRIS', 'Même nom dans l''organisation refusé');

-- Afi devient animalière (ajout par e-mail, comme avant)
select public.rpc_ajouter_membre(gen_random_uuid(), :'ferme', 'afi@exemple.bj', 'animalier') is not null as ok \gset
select public.rpc_code_ferme(:'ferme') = :'code' as ok2 \gset
select pg_temp.verifier(:'ok2'::boolean, 'Le propriétaire lit le code de sa ferme');

-- ---------------------------------------------------------------------
-- 3. Écran d'inscription (anonyme) : liste des fermes et code
-- ---------------------------------------------------------------------
reset role; set local role anon; select pg_temp.qui(null);
select pg_temp.verifier((select count(*) from public.rpc_fermes_inscription() where id = :'ferme') = 1,
                        'Anonyme : la ferme validée est dans la liste');
select pg_temp.verifier((select count(*) from public.rpc_fermes_inscription() where nom = 'Ferme Houngbo 2') = 0,
                        'Anonyme : une ferme refusée ou en attente n''est pas listée');
select pg_temp.verifier(public.rpc_verifier_code_ferme(:'ferme', lower(left(:'code', 3) || '-' || right(:'code', 3))),
                        'Code accepté en minuscules et avec tiret');
select pg_temp.verifier(not public.rpc_verifier_code_ferme(:'ferme', 'ZZZZZZ'), 'Code faux refusé');
select pg_temp.doit_echouer($$select public.rpc_mes_fermes()$$, 'permission denied', 'Anonyme : pas d''accès à « mes fermes »');
select pg_temp.doit_echouer($$select count(*) from public.fermes$$, 'permission denied', 'Anonyme : table des fermes fermée');
reset role;

-- Inscription avec demande (déclencheur sur auth.users) : bon code, puis mauvais code
insert into auth.users (id, email, raw_user_meta_data) values
  ('b1000000-0000-0000-0000-000000000005', 'Yao@Exemple.bj',
   jsonb_build_object('nom', 'Kpadé', 'prenom', 'Yao', 'telephone', '+229 66 00 00 00',
                      'adhesion', jsonb_build_object('ferme_id', :'ferme', 'code', lower(:'code'), 'role', 'animalier',
                                                     'message', 'Je travaille au bâtiment maternité'))),
  ('b1000000-0000-0000-0000-000000000006', 'intrus@exemple.bj',
   jsonb_build_object('nom', 'X', 'prenom', 'Y', 'adhesion', jsonb_build_object('ferme_id', :'ferme', 'code', 'AAAAAA', 'role', 'comptable')));
\set YAO 'b1000000-0000-0000-0000-000000000005'
\set INT 'b1000000-0000-0000-0000-000000000006'
select pg_temp.verifier((select count(*) from public.demandes_adhesion where profil_id = :'YAO' and statut = 'en_attente'
                         and role_demande = 'animalier') = 1, 'Inscription : demande créée avec le compte');
select pg_temp.verifier((select prenom = 'Yao' and email = 'yao@exemple.bj' and telephone = '+229 66 00 00 00'
                         from public.profils where id = :'YAO'), 'Inscription : profil créé (nom, e-mail, téléphone)');
select pg_temp.verifier((select count(*) from auth.users where id = :'INT') = 1
                        and (select count(*) from public.demandes_adhesion where profil_id = :'INT') = 0,
                        'Mauvais code à l''inscription : compte créé, aucune demande');
select pg_temp.verifier((select count(*) from public.notifications where profil_id = :'AMA' and titre like 'Nouvelle demande%') = 1,
                        'La propriétaire est prévenue de la demande');
set local role authenticated;

-- ---------------------------------------------------------------------
-- 4. Demande depuis un compte existant (Koffi)
-- ---------------------------------------------------------------------
select pg_temp.qui(:'KOF');
select pg_temp.doit_echouer(format($$select public.rpc_demander_adhesion(gen_random_uuid(), %L, 'ABCDEF', 'animalier')$$, :'ferme'),
                            'CODE_INCORRECT', 'Demande avec un mauvais code refusée');
select pg_temp.doit_echouer(format($$select public.rpc_demander_adhesion(gen_random_uuid(), %L, %L, 'proprietaire')$$, :'ferme', :'code'),
                            'ROLE_INVALIDE', 'Rôle Propriétaire non proposé');
select pg_temp.doit_echouer(format($$select public.rpc_demander_adhesion(gen_random_uuid(), %L, %L, 'administrateur')$$, :'ferme', :'code'),
                            'ROLE_INVALIDE', 'Rôle Administrateur non proposé');
select public.rpc_demander_adhesion(gen_random_uuid(), :'ferme', :'code', 'comptable') ->> 'demande_id' as dk \gset
select public.rpc_demander_adhesion(gen_random_uuid(), :'ferme', :'code', 'agent_sante', 'Agent de santé') ->> 'demande_id' as dk2 \gset
select pg_temp.verifier(:'dk' = :'dk2' and (select role_demande from public.demandes_adhesion where id = :'dk') = 'agent_sante',
                        'Redemander met à jour la même demande (pas de doublon)');
select pg_temp.verifier(lepus.role_dans(:'ferme') is null, 'Demande en attente : aucun accès à la ferme');
select pg_temp.verifier(public.rpc_mes_fermes() -> 'demandes' -> 0 ->> 'statut' = 'en_attente', 'Koffi voit sa demande en attente');
select pg_temp.verifier((select count(*) from public.demandes_adhesion) = 1, 'Koffi ne voit que sa propre demande');

select pg_temp.qui(:'AFI');
select pg_temp.doit_echouer(format($$select public.rpc_demandes_adhesion(%L)$$, :'ferme'), 'ACCES_REFUSE',
                            'Une animalière ne voit pas les demandes');
select pg_temp.doit_echouer(format($$select public.rpc_code_ferme(%L)$$, :'ferme'), 'ACCES_REFUSE',
                            'Une animalière ne lit pas le code par la fonction dédiée');
select pg_temp.doit_echouer(format($$select public.rpc_demander_adhesion(gen_random_uuid(), %L, %L, 'animalier')$$, :'ferme', :'code'),
                            'DEJA_MEMBRE', 'Déjà membre : pas de demande');

-- ---------------------------------------------------------------------
-- 5. Traitement par la propriétaire
-- ---------------------------------------------------------------------
select pg_temp.qui(:'AMA');
select pg_temp.verifier(jsonb_array_length(public.rpc_demandes_adhesion(:'ferme')) = 2, 'La propriétaire voit les 2 demandes');
select pg_temp.verifier((select (d ->> 'email_confirme')::boolean = false from jsonb_array_elements(public.rpc_demandes_adhesion(:'ferme')) d
                         where d ->> 'profil_id' = :'YAO'), 'E-mail non confirmé signalé');
-- Fiche du personnel au même e-mail que Koffi : reliée au compte à l'acceptation
insert into public.personnel (ferme_id, nom, prenom, fonction_code, type_contrat_code, date_debut, email)
values (:'ferme', 'Agossou', 'Koffi', 'agent_sante', 'salarie', current_date, 'koffi@exemple.bj');
select public.rpc_traiter_demande(gen_random_uuid(), :'ferme', :'dk', true, 'consultation') as t \gset
select pg_temp.verifier((:'t'::jsonb) ->> 'role' = 'consultation', 'Demande acceptée avec un rôle corrigé (Consultation)');
select pg_temp.verifier((select role from public.membres_ferme where ferme_id = :'ferme' and profil_id = :'KOF') = 'consultation',
                        'Koffi est membre avec le rôle attribué');
select pg_temp.verifier((select profil_id from public.personnel where ferme_id = :'ferme' and email = 'koffi@exemple.bj') = :'KOF',
                        'Fiche du personnel reliée au compte');
select id as dy from public.demandes_adhesion where profil_id = :'YAO' \gset
select public.rpc_traiter_demande(gen_random_uuid(), :'ferme', :'dy', false, null, 'Inconnu à la ferme') is not null as ok3 \gset
select pg_temp.doit_echouer(format($$select public.rpc_traiter_demande(gen_random_uuid(), %L, %L, true)$$, :'ferme', :'dy'),
                            'DEMANDE_INTROUVABLE', 'Une demande traitée ne se traite pas deux fois');

select pg_temp.qui(:'KOF');
select pg_temp.verifier(lepus.role_dans(:'ferme') = 'consultation', 'Koffi ouvre la ferme en Consultation');
select pg_temp.verifier((select count(*) from public.notifications where profil_id = :'KOF' and titre like 'Demande acceptée%') = 1,
                        'Koffi est prévenu de l''acceptation');
select pg_temp.qui(:'YAO');
select pg_temp.verifier(public.rpc_mes_fermes() -> 'demandes' -> 0 ->> 'motif_refus' = 'Inconnu à la ferme', 'Yao voit le motif du refus');

-- Annulation de sa propre demande
select public.rpc_demander_adhesion(gen_random_uuid(), :'ferme', :'code', 'animalier') ->> 'demande_id' as dy2 \gset
select public.rpc_annuler_demande(gen_random_uuid(), :'dy2') is not null as ok4 \gset
select pg_temp.verifier((select statut from public.demandes_adhesion where id = :'dy2') = 'annulee', 'Demande annulée par son auteur');

-- Nouveau code : l'ancien ne marche plus
select pg_temp.qui(:'AMA');
select public.rpc_nouveau_code_ferme(gen_random_uuid(), :'ferme') ->> 'code' as code2 \gset
select pg_temp.verifier(:'code2' <> :'code' and not public.rpc_verifier_code_ferme(:'ferme', :'code')
                        and public.rpc_verifier_code_ferme(:'ferme', :'code2'), 'Nouveau code : l''ancien est refusé');

rollback;
