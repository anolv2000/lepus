-- =====================================================================
-- LEPUS 2 — Vérification de la suppression d'une fiche du personnel
-- Fiche sans historique supprimée (annulée, tâches désassignées, accès
-- retiré sur demande) ; fiche avec historique refusée ; droits.
-- Transaction annulée : aucune donnée conservée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/13_suppression_personnel.sql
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

insert into auth.users (id, email, raw_user_meta_data) values
  ('d1000000-0000-0000-0000-000000000001', 'proprio@exemple.bj', '{"nom":"Aizan","prenom":"Cyran"}'),
  ('d1000000-0000-0000-0000-000000000002', 'afi@exemple.bj', '{"nom":"Dossa","prenom":"Afi"}'),
  ('d1000000-0000-0000-0000-000000000003', 'compta@exemple.bj', '{"nom":"Compta","prenom":"Test"}');
insert into public.profils (id, nom, prenom, email) values
  ('d1000000-0000-0000-0000-000000000002', 'Dossa', 'Afi', 'afi@exemple.bj'),
  ('d1000000-0000-0000-0000-000000000003', 'Compta', 'Test', 'compta@exemple.bj');
\set P   'd1000000-0000-0000-0000-000000000001'
\set AFI 'd1000000-0000-0000-0000-000000000002'
\set CPT 'd1000000-0000-0000-0000-000000000003'

set local role authenticated;
select pg_temp.qui(:'P');
select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme personnel', 'Tori') ->> 'ferme_id' as ferme \gset
reset role; update public.fermes set statut = 'active' where id = :'ferme'; set local role authenticated;
insert into public.membres_ferme (ferme_id, profil_id, role) values (:'ferme', :'AFI', 'animalier'), (:'ferme', :'CPT', 'comptable');

-- Trois fiches : Afi (reliée à son compte), Koffi (saisie par erreur), Bio (a reçu une avance)
insert into public.personnel (ferme_id, profil_id, nom, prenom, fonction_code, type_contrat_code, date_debut, email)
values (:'ferme', :'AFI', 'Dossa', 'Afi', 'animalier', 'salarie', current_date - 30, 'afi@exemple.bj') returning id as afi_fiche \gset
insert into public.personnel (ferme_id, nom, prenom, fonction_code, type_contrat_code, date_debut)
values (:'ferme', 'Agossou', 'Koffi', 'animalier', 'salarie', current_date) returning id as koffi \gset
insert into public.personnel (ferme_id, nom, prenom, fonction_code, type_contrat_code, date_debut)
values (:'ferme', 'Bio', 'Paul', 'animalier', 'occasionnel', current_date - 60) returning id as bio \gset
select public.rpc_enregistrer_avance(gen_random_uuid(), :'ferme', :'bio', 5000, 'especes') is not null as ok \gset
insert into public.taches (ferme_id, titre, type, echeance, assigne_a) values (:'ferme', 'Nettoyer les cages', 'autre', current_date, :'koffi');

-- Droits
select pg_temp.qui(:'CPT');
select pg_temp.doit_echouer(format($$select public.rpc_supprimer_personnel(gen_random_uuid(), %L, %L, 'erreur')$$, :'ferme', :'koffi'),
                            'ACCES_REFUSE', 'Un comptable ne supprime pas de fiche');
select pg_temp.qui(:'P');
select pg_temp.doit_echouer(format($$select public.rpc_supprimer_personnel(gen_random_uuid(), %L, %L, '  ')$$, :'ferme', :'koffi'),
                            'MOTIF_REQUIS', 'Le motif est obligatoire');

-- Fiche sans historique
select public.rpc_supprimer_personnel(gen_random_uuid(), :'ferme', :'koffi', 'Saisie en double') is not null as ok \gset
select pg_temp.verifier((select annule_le is not null and motif_annulation = 'Saisie en double' and not actif
                         from public.personnel where id = :'koffi'), 'Fiche supprimée : annulée avec son motif, rien n''est effacé');
select pg_temp.verifier((select assigne_a is null from public.taches where titre = 'Nettoyer les cages'),
                        'Ses tâches à faire sont désassignées');
select pg_temp.doit_echouer(format($$select public.rpc_supprimer_personnel(gen_random_uuid(), %L, %L, 'encore')$$, :'ferme', :'koffi'),
                            'PERSONNEL_INTROUVABLE', 'Une fiche supprimée ne se supprime pas deux fois');

-- Fiche avec historique
select pg_temp.doit_echouer(format($$select public.rpc_supprimer_personnel(gen_random_uuid(), %L, %L, 'parti')$$, :'ferme', :'bio'),
                            'PERSONNEL_UTILISE', 'Une fiche avec une avance ne se supprime pas (départ à enregistrer)');

-- Fiche reliée à un compte : accès retiré sur demande
select public.rpc_supprimer_personnel(gen_random_uuid(), :'ferme', :'afi_fiche', 'Ne travaille plus ici', true) ->> 'acces_retire' as retire \gset
select pg_temp.verifier(:'retire'::boolean, 'Accès à l''application retiré en même temps');
select pg_temp.qui(:'AFI');
select pg_temp.verifier(lepus.role_dans(:'ferme') is null, 'Afi n''a plus accès à la ferme');

rollback;
