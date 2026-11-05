-- =====================================================================
-- LEPUS 2 — Vérification : effacer les alertes
-- Droits (propriétaire, administrateur seulement), alertes choisies ou toutes,
-- statut « vue », alertes résolues intactes, contrôle quotidien.
-- Transaction annulée : aucune donnée conservée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/17_effacer_alertes.sql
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

insert into auth.users (id, email, raw_user_meta_data) values
  ('d3000000-0000-0000-0000-000000000001', 'proprio@exemple.bj', '{"prenom":"Cyran"}'),
  ('d3000000-0000-0000-0000-000000000002', 'admin@exemple.bj', '{"prenom":"Ade"}'),
  ('d3000000-0000-0000-0000-000000000003', 'afi@exemple.bj', '{"prenom":"Afi"}'),
  ('d3000000-0000-0000-0000-000000000004', 'resp@exemple.bj', '{"prenom":"Koffi"}');
insert into public.profils (id, nom, prenom, email) values
  ('d3000000-0000-0000-0000-000000000002', 'Ade', 'Ade', 'admin@exemple.bj'),
  ('d3000000-0000-0000-0000-000000000003', 'Dossa', 'Afi', 'afi@exemple.bj'),
  ('d3000000-0000-0000-0000-000000000004', 'Koffi', 'Koffi', 'resp@exemple.bj');
\set P   'd3000000-0000-0000-0000-000000000001'
\set ADM 'd3000000-0000-0000-0000-000000000002'
\set AFI 'd3000000-0000-0000-0000-000000000003'
\set RES 'd3000000-0000-0000-0000-000000000004'

set local role authenticated;
select pg_temp.qui(:'P');
select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme alertes', 'Tori') ->> 'ferme_id' as ferme \gset
reset role; update public.fermes set statut = 'active' where id = :'ferme';
insert into public.membres_ferme (ferme_id, profil_id, role) values
  (:'ferme', :'ADM', 'administrateur'), (:'ferme', :'AFI', 'animalier'), (:'ferme', :'RES', 'responsable_elevage');

insert into public.alertes (id, ferme_id, type, gravite, message) values
  ('d3a00000-0000-0000-0000-000000000001', :'ferme', 'mortalite_anormale', 'critique', 'Mortalité anormale'),
  ('d3a00000-0000-0000-0000-000000000002', :'ferme', 'ecart_comptage', 'attention', 'Écart de comptage'),
  ('d3a00000-0000-0000-0000-000000000003', :'ferme', 'stock_bas', 'attention', 'Granulés sous le seuil');
insert into public.alertes (id, ferme_id, type, gravite, message, statut, resolue_le) values
  ('d3a00000-0000-0000-0000-000000000004', :'ferme', 'stock_bas', 'info', 'Ancienne alerte', 'resolue', now() - interval '3 days');

-- Droits
set local role authenticated;
select pg_temp.qui(:'AFI');
select pg_temp.doit_echouer(format('select public.rpc_effacer_alertes(%L)', :'ferme'), 'ACCES_REFUSE', 'Un animalier n''efface pas les alertes');
select pg_temp.qui(:'RES');
select pg_temp.doit_echouer(format('select public.rpc_effacer_alertes(%L)', :'ferme'), 'ACCES_REFUSE', 'Un responsable d''élevage n''efface pas les alertes');

-- L'administrateur efface une alerte choisie
select pg_temp.qui(:'ADM');
select (public.rpc_effacer_alertes(:'ferme', array['d3a00000-0000-0000-0000-000000000001']::uuid[]) ->> 'effacees')::int as n1 \gset
reset role;
select pg_temp.verifier(:n1 = 1, 'L''administrateur efface une alerte choisie');
select pg_temp.verifier((select statut = 'vue' and vue_par = :'ADM' and vue_le is not null from public.alertes
                         where id = 'd3a00000-0000-0000-0000-000000000001'), 'Passée « vue », avec qui et quand');
select pg_temp.verifier((select count(*) from public.alertes where ferme_id = :'ferme' and statut = 'active') = 2,
                        'Les autres alertes restent actives');

-- Le propriétaire efface toutes les alertes actives
set local role authenticated;
select pg_temp.qui(:'P');
select (public.rpc_effacer_alertes(:'ferme') ->> 'effacees')::int as n2 \gset
reset role;
select pg_temp.verifier(:n2 = 2, 'Le propriétaire efface toutes les alertes actives');
select pg_temp.verifier((select count(*) from public.alertes where ferme_id = :'ferme' and statut = 'active') = 0, 'Plus aucune alerte active');
select pg_temp.verifier((select statut = 'resolue' and vue_le is null from public.alertes
                         where id = 'd3a00000-0000-0000-0000-000000000004'), 'Une alerte résolue n''est pas touchée');

-- Rien à effacer : pas d'erreur
set local role authenticated;
select (public.rpc_effacer_alertes(:'ferme') ->> 'effacees')::int as n3 \gset
select pg_temp.verifier(:n3 = 0, 'Rien à effacer : 0, sans erreur');

-- Contrôle quotidien : l'alerte d'état effacée dont la situation a disparu est résolue,
-- l'alerte d'événement effacée reste « vue »
reset role;
select lepus.controle_quotidien(:'ferme');
select pg_temp.verifier((select statut from public.alertes where id = 'd3a00000-0000-0000-0000-000000000003') = 'resolue',
                        'Alerte d''état effacée : résolue quand la situation disparaît');
select pg_temp.verifier((select statut from public.alertes where id = 'd3a00000-0000-0000-0000-000000000001') = 'vue',
                        'Alerte d''événement effacée : reste effacée');

rollback;
