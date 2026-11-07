-- =====================================================================
-- LEPUS 2 — Vérification : constituer, modifier, clôturer, supprimer un lot
-- Transaction annulée : aucune donnée conservée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/18_gestion_lots.sql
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
  ('d4000000-0000-0000-0000-000000000001', 'proprio@exemple.bj', '{"prenom":"Cyran"}'),
  ('d4000000-0000-0000-0000-000000000002', 'admin@exemple.bj', '{"prenom":"Ade"}'),
  ('d4000000-0000-0000-0000-000000000003', 'afi@exemple.bj', '{"prenom":"Afi"}'),
  ('d4000000-0000-0000-0000-000000000004', 'resp@exemple.bj', '{"prenom":"Koffi"}'),
  ('d4000000-0000-0000-0000-000000000005', 'compta@exemple.bj', '{"prenom":"Rose"}');
insert into public.profils (id, nom, prenom, email) values
  ('d4000000-0000-0000-0000-000000000002', 'Ade', 'Ade', 'admin@exemple.bj'),
  ('d4000000-0000-0000-0000-000000000003', 'Dossa', 'Afi', 'afi@exemple.bj'),
  ('d4000000-0000-0000-0000-000000000004', 'Koffi', 'Koffi', 'resp@exemple.bj'),
  ('d4000000-0000-0000-0000-000000000005', 'Rose', 'Rose', 'compta@exemple.bj');
\set P   'd4000000-0000-0000-0000-000000000001'
\set ADM 'd4000000-0000-0000-0000-000000000002'
\set AFI 'd4000000-0000-0000-0000-000000000003'
\set RES 'd4000000-0000-0000-0000-000000000004'
\set CPT 'd4000000-0000-0000-0000-000000000005'

set local role authenticated;
select pg_temp.qui(:'P');
select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme lots', 'Tori') ->> 'ferme_id' as ferme \gset
reset role; update public.fermes set statut = 'active' where id = :'ferme';
insert into public.membres_ferme (ferme_id, profil_id, role) values
  (:'ferme', :'ADM', 'administrateur'), (:'ferme', :'AFI', 'animalier'),
  (:'ferme', :'RES', 'responsable_elevage'), (:'ferme', :'CPT', 'comptable');
set local role authenticated;

-- ------------------------------------------------------------ Constituer
select pg_temp.qui(:'AFI');
select public.rpc_constituer_lot(gen_random_uuid(), :'ferme',
  jsonb_build_object('code', ' l-a ', 'date_constitution', current_date - 20, 'origine', 'reprise', 'quantite', 20)) ->> 'lot_id' as la \gset
select pg_temp.verifier((select code = 'L-A' and effectif = 20 and statut = 'actif' from public.v_effectif_lot where lot_id = :'la'),
                        'L''animalier constitue un lot de lapins déjà présents (code en majuscules)');
select pg_temp.verifier((select type = 'reprise_historique' and motif is not null from public.mouvements_effectif where dest_lot_id = :'la'),
                        'Entrée « reprise » avec un motif par défaut');
select pg_temp.doit_echouer(format($$select public.rpc_constituer_lot(gen_random_uuid(), %L, '{"code":"L-A","origine":"achat","quantite":3}')$$, :'ferme'),
                            'LOT_EXISTE', 'Deux lots actifs ne portent pas le même code');
select pg_temp.doit_echouer(format($$select public.rpc_constituer_lot(gen_random_uuid(), %L, '{"code":"L-X","origine":"reprise"}')$$, :'ferme'),
                            'QUANTITE_INVALIDE', 'Le nombre de lapins est obligatoire');
select pg_temp.doit_echouer(format($$select public.rpc_constituer_lot(gen_random_uuid(), %L, '{"code":"L-X","origine":"magie","quantite":3}')$$, :'ferme'),
                            'ORIGINE_INVALIDE', 'Origine contrôlée');
select pg_temp.qui(:'CPT');
select pg_temp.doit_echouer(format($$select public.rpc_constituer_lot(gen_random_uuid(), %L, '{"code":"L-X","origine":"achat","quantite":3}')$$, :'ferme'),
                            'ACCES_REFUSE', 'Un comptable ne constitue pas de lot');

-- Depuis d'autres lots
select pg_temp.qui(:'AFI');
select public.rpc_constituer_lot(gen_random_uuid(), :'ferme',
  jsonb_build_object('code', 'L-B', 'date_constitution', current_date - 10, 'origine', 'transfert',
                     'sources', jsonb_build_array(jsonb_build_object('lot_id', :'la', 'quantite', 8)))) ->> 'lot_id' as lb \gset
select pg_temp.verifier((select effectif from public.v_effectif_lot where lot_id = :'lb') = 8
                        and (select effectif from public.v_effectif_lot where lot_id = :'la') = 12,
                        'Lot constitué depuis un autre lot : 8 transférés, 12 restent');
select pg_temp.doit_echouer(format($$select public.rpc_constituer_lot(gen_random_uuid(), %L,
  jsonb_build_object('code', 'L-Y', 'origine', 'transfert', 'sources', jsonb_build_array(jsonb_build_object('lot_id', %L, 'quantite', 50))))$$,
  :'ferme', :'la'), 'EFFECTIF_INSUFFISANT', 'Pas plus de lapins que le lot d''origine n''en compte');
select public.rpc_constituer_lot(gen_random_uuid(), :'ferme',
  jsonb_build_object('code', 'L-C', 'origine', 'transfert', 'objectif', 'futurs_reproducteurs',
                     'sources', jsonb_build_array(jsonb_build_object('lot_id', :'la', 'quantite', 12)))) ->> 'lot_id' as lc \gset
select pg_temp.verifier((select statut from public.lots where id = :'la') = 'cloture', 'Le lot d''origine vidé est clôturé');
select public.rpc_constituer_lot(gen_random_uuid(), :'ferme', '{"code":"L-D","origine":"achat","quantite":5}') ->> 'lot_id' as ld \gset
select pg_temp.verifier((select type from public.mouvements_effectif where dest_lot_id = :'ld') = 'achat', 'Lot de lapins achetés');

-- ------------------------------------------------------------ Droits de gestion
select pg_temp.doit_echouer(format($$select public.rpc_modifier_lot(%L, '{"code":"L-Z"}')$$, :'lb'), 'ACCES_REFUSE', 'L''animalier ne modifie pas un lot');
select pg_temp.doit_echouer(format($$select public.rpc_cloturer_lot(gen_random_uuid(), %L, current_date, 'x')$$, :'lb'), 'ACCES_REFUSE', 'L''animalier ne clôture pas un lot');
select pg_temp.doit_echouer(format($$select public.rpc_supprimer_lot(gen_random_uuid(), %L, 'x')$$, :'ld'), 'ACCES_REFUSE', 'L''animalier ne supprime pas un lot');
select pg_temp.qui(:'RES');
select pg_temp.doit_echouer(format($$select public.rpc_supprimer_lot(gen_random_uuid(), %L, 'x')$$, :'ld'), 'ACCES_REFUSE', 'Le responsable d''élevage ne supprime pas un lot');

-- ------------------------------------------------------------ Modifier
select pg_temp.qui(:'ADM');
select public.rpc_modifier_lot(:'lb', jsonb_build_object('code', 'l-b2', 'objectif', 'futurs_reproducteurs', 'observations', 'Bâtiment 2'));
select pg_temp.verifier((select code = 'L-B2' and objectif = 'futurs_reproducteurs' and observations = 'Bâtiment 2' from public.lots where id = :'lb'),
                        'L''administrateur modifie le code, l''objectif et les observations');
select pg_temp.doit_echouer(format($$select public.rpc_modifier_lot(%L, '{"code":"L-C"}')$$, :'lb'), 'LOT_EXISTE', 'Pas le code d''un autre lot');
select pg_temp.doit_echouer(format($$select public.rpc_modifier_lot(%L, jsonb_build_object('date_constitution', current_date))$$, :'lb'),
                            'DATE_APRES_MOUVEMENT', 'La constitution ne peut pas suivre la première entrée');
select public.rpc_modifier_lot(:'lb', jsonb_build_object('date_constitution', current_date - 12));
select pg_temp.verifier((select date_constitution from public.lots where id = :'lb') = current_date - 12, 'Date de constitution avancée');

-- ------------------------------------------------------------ Supprimer
select pg_temp.qui(:'P');
select pg_temp.doit_echouer(format($$select public.rpc_supprimer_lot(gen_random_uuid(), %L, '')$$, :'lc'), 'MOTIF_REQUIS', 'Motif de suppression obligatoire');
select public.rpc_supprimer_lot(gen_random_uuid(), :'lc', 'Erreur de saisie');
select pg_temp.verifier(not exists (select 1 from public.v_effectif_lot where lot_id = :'lc'), 'Le lot supprimé n''apparaît plus');
select pg_temp.verifier((select statut = 'actif' and effectif = 12 from public.v_effectif_lot where lot_id = :'la'),
                        'Ses lapins retournent au lot d''origine, rouvert');
select public.rpc_constituer_lot(gen_random_uuid(), :'ferme', '{"code":"L-C","origine":"achat","quantite":2}') ->> 'lot_id' as lc2 \gset
select pg_temp.verifier(:'lc2' is not null, 'Le code d''un lot supprimé peut resservir');
-- Un lot avec un historique (une sortie) ne se supprime pas
select public.rpc_transferer(gen_random_uuid(), :'ferme', 'transfert', :'lb', :'ld', 3, current_date);
select pg_temp.doit_echouer(format($$select public.rpc_supprimer_lot(gen_random_uuid(), %L, 'x')$$, :'lb'), 'LOT_AVEC_HISTORIQUE',
                            'Un lot avec un historique se clôture, il ne se supprime pas');

-- ------------------------------------------------------------ Clôturer
select pg_temp.doit_echouer(format($$select public.rpc_cloturer_lot(gen_random_uuid(), %L, current_date)$$, :'la'), 'MOTIF_REQUIS',
                            'S''il reste des lapins, le motif est obligatoire');
select pg_temp.doit_echouer(format($$select public.rpc_cloturer_lot(gen_random_uuid(), %L, current_date - 30, 'x')$$, :'la'), 'DATE_AVANT_GROUPE',
                            'Pas avant la constitution');
select (public.rpc_cloturer_lot(gen_random_uuid(), :'la', current_date, 'Lapins déjà vendus avant Lepus') ->> 'ecart')::int as ecart \gset
select pg_temp.verifier(:ecart = 12, 'Clôture : les 12 lapins restants sortent en écart d''inventaire');
select pg_temp.verifier((select statut = 'cloture' and effectif = 0 from public.v_effectif_lot where lot_id = :'la'), 'Lot clôturé, effectif 0');
select pg_temp.verifier((select observations like '%Lapins déjà vendus%' from public.lots where id = :'la'), 'Le motif est gardé dans les observations');
select pg_temp.doit_echouer(format($$select public.rpc_cloturer_lot(gen_random_uuid(), %L, current_date, 'x')$$, :'la'), 'LOT_CLOTURE', 'Déjà clôturé');
select pg_temp.qui(:'ADM');
select public.rpc_cloturer_lot(gen_random_uuid(), :'ld', current_date, 'Fin de bande');
select pg_temp.verifier((select statut from public.lots where id = :'ld') = 'cloture', 'L''administrateur clôture un lot');

rollback;
