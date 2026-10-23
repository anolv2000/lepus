-- =====================================================================
-- LEPUS 2 — Vérification de la réinitialisation d'un mot de passe par la ferme
-- Mot de passe changé et marqué temporaire, sessions fermées ; droits
-- (rôle, propre compte, compte d'un propriétaire, hors ferme, longueur).
-- Transaction annulée : aucune donnée conservée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/14_mot_de_passe.sql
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

insert into auth.users (id, email, raw_user_meta_data, encrypted_password) values
  ('d2000000-0000-0000-0000-000000000001', 'proprio@exemple.bj', '{"prenom":"Cyran"}', 'ancien'),
  ('d2000000-0000-0000-0000-000000000002', 'admin@exemple.bj', '{"prenom":"Ade"}', 'ancien'),
  ('d2000000-0000-0000-0000-000000000003', 'afi@exemple.bj', '{"prenom":"Afi", "langue":"fr"}', 'ancien'),
  ('d2000000-0000-0000-0000-000000000004', 'autre@exemple.bj', '{}', 'ancien');
insert into public.profils (id, nom, prenom, email) values
  ('d2000000-0000-0000-0000-000000000002', 'Ade', 'Ade', 'admin@exemple.bj'),
  ('d2000000-0000-0000-0000-000000000003', 'Dossa', 'Afi', 'afi@exemple.bj'),
  ('d2000000-0000-0000-0000-000000000004', 'Autre', 'Compte', 'autre@exemple.bj');
insert into auth.sessions (user_id) values ('d2000000-0000-0000-0000-000000000003');
\set P   'd2000000-0000-0000-0000-000000000001'
\set ADM 'd2000000-0000-0000-0000-000000000002'
\set AFI 'd2000000-0000-0000-0000-000000000003'
\set AUT 'd2000000-0000-0000-0000-000000000004'

set local role authenticated;
select pg_temp.qui(:'P');
select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme mots de passe', 'Tori') ->> 'ferme_id' as ferme \gset
reset role; update public.fermes set statut = 'active' where id = :'ferme';
insert into public.membres_ferme (ferme_id, profil_id, role) values (:'ferme', :'ADM', 'administrateur'), (:'ferme', :'AFI', 'animalier');
set local role authenticated;

-- Droits
select pg_temp.qui(:'AFI');
select pg_temp.doit_echouer(format($$select public.rpc_reinitialiser_mot_de_passe(%L, %L, 'Temporaire1')$$, :'ferme', :'ADM'),
                            'ACCES_REFUSE', 'Un animalier ne réinitialise pas de mot de passe');
select pg_temp.qui(:'ADM');
select pg_temp.doit_echouer(format($$select public.rpc_reinitialiser_mot_de_passe(%L, %L, 'Temporaire1')$$, :'ferme', :'P'),
                            'ACCES_REFUSE', 'Un administrateur ne réinitialise pas le compte du propriétaire');
select pg_temp.qui(:'P');
select pg_temp.doit_echouer(format($$select public.rpc_reinitialiser_mot_de_passe(%L, %L, 'Temporaire1')$$, :'ferme', :'P'),
                            'MOT_DE_PASSE_PERSONNEL', 'Pas son propre compte (lien par e-mail)');
select pg_temp.doit_echouer(format($$select public.rpc_reinitialiser_mot_de_passe(%L, %L, 'court')$$, :'ferme', :'AFI'),
                            'MOT_DE_PASSE_COURT', '8 caractères au moins');
select pg_temp.doit_echouer(format($$select public.rpc_reinitialiser_mot_de_passe(%L, %L, 'Temporaire1')$$, :'ferme', :'AUT'),
                            'MEMBRE_INTROUVABLE', 'Seulement un compte de la ferme');

-- Réinitialisation par l'administrateur (compte d'un animalier)
select pg_temp.qui(:'ADM');
select public.rpc_reinitialiser_mot_de_passe(:'ferme', :'AFI', 'Temporaire1') ->> 'role' as role \gset
reset role;
select pg_temp.verifier(:'role' = 'animalier', 'Réinitialisé par l''administrateur');
select pg_temp.verifier((select encrypted_password = extensions.crypt('Temporaire1', encrypted_password)
                         from auth.users where id = :'AFI'), 'Le nouveau mot de passe est enregistré (chiffré)');
select pg_temp.verifier((select (raw_user_meta_data ->> 'mdp_temporaire')::boolean and raw_user_meta_data ->> 'langue' = 'fr'
                         from auth.users where id = :'AFI'), 'Marqué temporaire, les autres préférences gardées');
select pg_temp.verifier(not exists (select 1 from auth.sessions where user_id = :'AFI'), 'Ses sessions ouvertes sont fermées');
select pg_temp.verifier((select encrypted_password = 'ancien' from auth.users where id = :'P'), 'Les autres comptes ne changent pas');

-- Le propriétaire peut réinitialiser le compte de l'administrateur
set local role authenticated;
select pg_temp.qui(:'P');
select public.rpc_reinitialiser_mot_de_passe(:'ferme', :'ADM', 'Temporaire2') ->> 'role' as role2 \gset
select pg_temp.verifier(:'role2' = 'administrateur', 'Le propriétaire réinitialise le compte d''un administrateur');

rollback;
