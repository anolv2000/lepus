-- =====================================================================
-- LEPUS 2 — Vérification : modifier ou supprimer une portée
-- Transaction annulée : aucune donnée conservée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/19_gestion_portees.sql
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
  ('19000000-0000-0000-0000-000000000001'), ('19000000-0000-0000-0000-000000000002'),
  ('19000000-0000-0000-0000-000000000003'), ('19000000-0000-0000-0000-000000000004');
insert into public.profils (id, nom, prenom) values
  ('19000000-0000-0000-0000-000000000002', 'Admin', 'Test'),
  ('19000000-0000-0000-0000-000000000003', 'Animalier', 'Test'),
  ('19000000-0000-0000-0000-000000000004', 'Responsable', 'Test');
\set P   '19000000-0000-0000-0000-000000000001'
\set ADM '19000000-0000-0000-0000-000000000002'
\set AN  '19000000-0000-0000-0000-000000000003'
\set RE  '19000000-0000-0000-0000-000000000004'

set local role authenticated;
select pg_temp.qui(:'P');
select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme portées', 'Tori', 'Aizan', 'Cyran') ->> 'ferme_id' as ferme \gset
reset role; update public.fermes set statut = 'active' where id = :'ferme'; set local role authenticated;
insert into public.membres_ferme (ferme_id, profil_id, role) values
  (:'ferme', :'ADM', 'administrateur'), (:'ferme', :'AN', 'animalier'), (:'ferme', :'RE', 'responsable_elevage');
insert into public.couleurs_boucle (ferme_id, nom, couleur_affichage, race_id)
select :'ferme', 'Jaune', '#E8C547', id from public.races where code = 'HYB' and organisation_id is null
returning id as jaune \gset

select public.rpc_enregistrer_animal(gen_random_uuid(), :'ferme', jsonb_build_object(
  'code', 'J-A1', 'sexe', 'F', 'couleur_boucle_id', :'jaune', 'origine', 'achete',
  'date_naissance', (current_date - 300)::text, 'date_entree', (current_date - 200)::text, 'categorie', 'reproducteur')) ->> 'animal_id' as f1 \gset
select public.rpc_enregistrer_animal(gen_random_uuid(), :'ferme', jsonb_build_object(
  'code', 'J-A2', 'sexe', 'F', 'couleur_boucle_id', :'jaune', 'origine', 'achete',
  'date_naissance', (current_date - 300)::text, 'date_entree', (current_date - 200)::text, 'categorie', 'reproducteur')) ->> 'animal_id' as f2 \gset
select public.rpc_enregistrer_animal(gen_random_uuid(), :'ferme', jsonb_build_object(
  'code', 'J-M1', 'sexe', 'M', 'couleur_boucle_id', :'jaune', 'origine', 'achete',
  'date_naissance', (current_date - 300)::text, 'date_entree', (current_date - 200)::text, 'categorie', 'reproducteur')) ->> 'animal_id' as m1 \gset

select public.rpc_enregistrer_saillie(gen_random_uuid(), :'ferme', :'f1', :'m1', current_date - 45) ->> 'saillie_id' as s1 \gset
select public.rpc_enregistrer_saillie(gen_random_uuid(), :'ferme', :'f2', :'m1', current_date - 45) ->> 'saillie_id' as s2 \gset
select public.rpc_enregistrer_mise_bas(gen_random_uuid(), :'s1', current_date - 14, 8, 1) ->> 'portee_id' as p1 \gset
select public.rpc_enregistrer_mise_bas(gen_random_uuid(), :'s2', current_date - 14, 6, 0) ->> 'portee_id' as p2 \gset

-- Droits
select pg_temp.qui(:'AN');
select pg_temp.doit_echouer(format($$select public.rpc_modifier_portee(%L, '{"nes_vivants":9}')$$, :'p1'), 'ACCES_REFUSE', 'L''animalier ne modifie pas une portée');
select pg_temp.doit_echouer(format($$select public.rpc_supprimer_portee(gen_random_uuid(), %L, 'x')$$, :'p1'), 'ACCES_REFUSE', 'L''animalier ne supprime pas une portée');
select pg_temp.qui(:'RE');
select pg_temp.doit_echouer(format($$select public.rpc_supprimer_portee(gen_random_uuid(), %L, 'x')$$, :'p1'), 'ACCES_REFUSE', 'Le responsable d''élevage ne supprime pas une portée');

-- Modifier : nés vivants, morts-nés, date ; tâches décalées
select pg_temp.qui(:'ADM');
select (select min(echeance) from public.taches where objet_id = :'p1' and type = 'sevrage' and statut = 'a_faire') as sevrage_avant \gset
select public.rpc_modifier_portee(:'p1', jsonb_build_object('nes_vivants', 10, 'nes_morts', 0, 'date_naissance', current_date - 16, 'observations', 'Recompté'));
select pg_temp.verifier((select nes_vivants = 10 and nes_morts = 0 and date_naissance = current_date - 16 and observations = 'Recompté'
                         from public.portees where id = :'p1'), 'L''administrateur corrige nés vivants, morts-nés et date');
select pg_temp.verifier((select effectif from public.v_effectif_portee where portee_id = :'p1') = 10, 'L''effectif suit les nés vivants');
select pg_temp.verifier((select date_mouvement = current_date - 16 from public.mouvements_effectif where dest_portee_id = :'p1' and type = 'naissance'),
                        'Le mouvement de naissance suit la date');
select pg_temp.verifier((select min(echeance) from public.taches where objet_id = :'p1' and type = 'sevrage' and statut = 'a_faire') = :'sevrage_avant'::date - 2,
                        'La tâche de sevrage est décalée de 2 jours');
select pg_temp.doit_echouer(format($$select public.rpc_modifier_portee(%L, jsonb_build_object('date_naissance', current_date - 50))$$, :'p1'),
                            'DATE_AVANT_SAILLIE', 'Pas avant la saillie');
select pg_temp.doit_echouer(format($$select public.rpc_modifier_portee(%L, '{"nes_vivants":0,"nes_morts":0}')$$, :'p1'),
                            'NOMBRES_INVALIDES', 'Au moins un lapereau');
select pg_temp.doit_echouer(format($$select public.rpc_modifier_portee(%L, jsonb_build_object('code', (select code from public.portees where id = %L)))$$, :'p1', :'p2'),
                            'PORTEE_EXISTE', 'Pas le code d''une autre portée');

-- Avec un suivi : 3 morts, puis nés vivants trop bas refusés, date bornée
select public.rpc_enregistrer_mortalite(gen_random_uuid(), :'ferme', 'portee', :'p1', current_date - 7, 3, 'maladie');
select pg_temp.verifier((select effectif from public.v_effectif_portee where portee_id = :'p1') = 7, 'Mortalité : 3 morts');
select pg_temp.doit_echouer(format($$select public.rpc_modifier_portee(%L, '{"nes_vivants":3}')$$, :'p1'),
                            'NES_VIVANTS_TROP_BAS', 'Pas moins de nés vivants que de lapereaux déjà sortis');
select pg_temp.doit_echouer(format($$select public.rpc_modifier_portee(%L, jsonb_build_object('date_naissance', current_date - 5))$$, :'p1'),
                            'DATE_APRES_SUIVI', 'La mise bas ne peut pas suivre le contrôle');
select public.rpc_modifier_portee(:'p1', '{"nes_vivants":11}');
select pg_temp.verifier((select effectif from public.v_effectif_portee where portee_id = :'p1') = 8, 'Un lapereau de plus : effectif 8');
select pg_temp.doit_echouer(format($$select public.rpc_supprimer_portee(gen_random_uuid(), %L, 'x')$$, :'p1'), 'PORTEE_AVEC_HISTORIQUE',
                            'Une portée suivie ne se supprime pas');

-- Supprimer une mise bas saisie par erreur : la saillie attend de nouveau
select pg_temp.qui(:'P');
select pg_temp.doit_echouer(format($$select public.rpc_supprimer_portee(gen_random_uuid(), %L, ' ')$$, :'p2'), 'MOTIF_REQUIS', 'Motif obligatoire');
select public.rpc_supprimer_portee(gen_random_uuid(), :'p2', 'Mauvaise femelle');
select pg_temp.verifier(not exists (select 1 from public.v_effectif_portee where portee_id = :'p2'), 'La portée supprimée n''apparaît plus');
select pg_temp.verifier(not exists (select 1 from public.taches where objet_id = :'p2' and statut = 'a_faire'), 'Ses tâches sont annulées');
select pg_temp.verifier((select count(*) >= 1 from public.taches where objet_id = :'s2' and type in ('palpation', 'mise_bas') and statut = 'a_faire'),
                        'Les tâches de la saillie (palpation non faite, mise bas) sont de nouveau à faire');
select public.rpc_enregistrer_mise_bas(gen_random_uuid(), :'s2', current_date - 13, 5, 0) ->> 'code' as code3 \gset
select pg_temp.verifier(:'code3' is not null, 'La mise bas peut être ressaisie pour la même saillie');

rollback;
