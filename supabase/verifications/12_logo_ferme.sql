-- =====================================================================
-- LEPUS 2 — Vérification du logo de la ferme : dépôt par le créateur d'une
-- ferme en attente, refus pour les autres comptes, chemin contrôlé,
-- logo visible dans « mes fermes » et sur l'écran d'inscription.
-- Transaction annulée : aucune donnée conservée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/12_logo_ferme.sql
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

insert into auth.users (id, email, raw_user_meta_data) values
  ('c1000000-0000-0000-0000-000000000001', 'lepus@exemple.bj', '{"nom":"Admin","prenom":"Lepus"}'),
  ('c1000000-0000-0000-0000-000000000002', 'ama@exemple.bj', '{"nom":"Houngbo","prenom":"Ama"}'),
  ('c1000000-0000-0000-0000-000000000003', 'autre@exemple.bj', '{"nom":"Autre","prenom":"Compte"}');
insert into public.profils (id, nom, prenom, email) values ('c1000000-0000-0000-0000-000000000001', 'Admin', 'Lepus', 'lepus@exemple.bj');
insert into public.administrateurs_lepus (profil_id) values ('c1000000-0000-0000-0000-000000000001');
\set LEP 'c1000000-0000-0000-0000-000000000001'
\set AMA 'c1000000-0000-0000-0000-000000000002'
\set AUT 'c1000000-0000-0000-0000-000000000003'

set local role authenticated;
select pg_temp.qui(:'AMA');
select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme Logo', 'Allada') ->> 'ferme_id' as ferme \gset
select :'ferme' || '/logo-1.png' as chemin \gset

-- Créatrice d'une ferme en attente : dépôt du fichier et enregistrement du logo
insert into storage.objects (bucket_id, name) values ('logos', :'chemin');
select pg_temp.verifier(public.rpc_definir_logo_ferme(gen_random_uuid(), :'ferme', :'chemin') ->> 'logo' = :'chemin',
                        'Ferme en attente : la créatrice dépose son logo');
select pg_temp.verifier(public.rpc_mes_fermes() -> 'fermes' -> 0 ->> 'logo' = :'chemin', 'Mes fermes : logo renvoyé');
select pg_temp.doit_echouer(format($$select public.rpc_definir_logo_ferme(gen_random_uuid(), %L, 'autre-dossier/logo.png')$$, :'ferme'),
                            'CHEMIN_INVALIDE', 'Logo hors du dossier de la ferme refusé');
select pg_temp.doit_echouer(format($$update public.fermes set logo_chemin = null where id = %L$$, :'ferme'),
                            'permission denied', 'Le logo ne se modifie pas directement');

-- Un autre compte : ni dépôt, ni enregistrement
select pg_temp.qui(:'AUT');
select pg_temp.doit_echouer(format($$insert into storage.objects (bucket_id, name) values ('logos', %L)$$, :'ferme' || '/pirate.png'),
                            'row-level security', 'Un autre compte ne dépose pas de fichier dans le dossier');
select pg_temp.doit_echouer(format($$select public.rpc_definir_logo_ferme(gen_random_uuid(), %L, null)$$, :'ferme'),
                            'ACCES_REFUSE', 'Un autre compte ne change pas le logo');

-- Après validation, le logo apparaît sur l'écran d'inscription
select pg_temp.qui(:'LEP');
select public.rpc_valider_ferme(gen_random_uuid(), :'ferme', true) is not null as ok \gset
reset role; set local role anon; select pg_temp.qui(null);
select pg_temp.verifier((select logo from public.rpc_fermes_inscription() where id = :'ferme') = :'chemin',
                        'Inscription : logo de la ferme affiché');
reset role; set local role authenticated;

-- Ferme validée : la propriétaire peut toujours le changer ou le retirer
select pg_temp.qui(:'AMA');
select pg_temp.verifier(public.rpc_definir_logo_ferme(gen_random_uuid(), :'ferme', null) ->> 'logo' is null,
                        'Propriétaire : logo retiré');

rollback;
