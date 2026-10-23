-- =====================================================================
-- LEPUS 2 — Vérification rapports et exports (phase 3, étape 6a)
-- Avance = dépense (choix A), tableau de bord d'une période (chiffres et
-- droits), nouveaux exports CSV. Transaction annulée : aucune donnée conservée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/08_rapports.sql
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
  ('80000000-0000-0000-0000-000000000001', 'p@exemple.bj'), ('80000000-0000-0000-0000-000000000002', 'an@exemple.bj'),
  ('80000000-0000-0000-0000-000000000003', 'autre@exemple.bj');
insert into public.profils (id, nom, prenom) values
  ('80000000-0000-0000-0000-000000000002', 'Animalier', 'Test'), ('80000000-0000-0000-0000-000000000003', 'Autre', 'Ferme');
\set P   '80000000-0000-0000-0000-000000000001'
\set AN  '80000000-0000-0000-0000-000000000002'
\set AUT '80000000-0000-0000-0000-000000000003'

set local role authenticated;
select pg_temp.qui(:'P');
select public.rpc_creer_ferme(gen_random_uuid(), 'Ferme rapports', 'Tori', 'Aizan', 'Cyran') ->> 'ferme_id' as ferme \gset
-- Nouvelle ferme en attente : validation LEPUS simulée (voir 11_adhesion.sql)
reset role; update public.fermes set statut = 'active' where id = :'ferme'; set local role authenticated;
insert into public.membres_ferme (ferme_id, profil_id, role) values (:'ferme', :'AN', 'animalier');
select public.rpc_enregistrer_personnel(gen_random_uuid(), :'ferme', jsonb_build_object(
  'nom', 'Saffo', 'prenom', 'Olivier', 'fonction_code', 'animalier', 'type_contrat_code', 'salarie',
  'date_debut', current_date - 300, 'salaire_base', 85000)) ->> 'personnel_id' as olivier \gset

-- ---------------------------------------------------------------------
-- 1. Avance = dépense « personnel » (choix A)
-- ---------------------------------------------------------------------
select public.rpc_enregistrer_avance(gen_random_uuid(), :'ferme', :'olivier', 20000, 'especes', current_date - 3) as av \gset
select (:'av'::jsonb ->> 'avance_id') as avance \gset
select pg_temp.verifier((select count(*) = 1 and sum(montant) = 20000 and bool_and(categorie_code = 'personnel')
                                and bool_and(date_depense = current_date - 3)
                         from public.v_depense_lignes where avance_id = :'avance'),
  'Avance de 20 000 : dépense « personnel » créée à la date de l''avance');

select date_trunc('month', current_date)::date as debut, (date_trunc('month', current_date) + interval '1 month - 1 day')::date as fin \gset
select (public.rpc_calculer_bulletin(gen_random_uuid(), :'ferme', :'olivier', :'debut', :'fin', '[]',
  jsonb_build_array(jsonb_build_object('avance_id', :'avance', 'montant', 20000))) ->> 'bulletin_id') as bul \gset
select public.rpc_valider_bulletin(gen_random_uuid(), :'bul');
select public.rpc_payer_bulletin(gen_random_uuid(), :'bul', 65000, 'especes');
select pg_temp.verifier((select sum(montant) = 85000 from public.v_depense_lignes
                         where ferme_id = :'ferme' and categorie_code = 'personnel'),
  'Salaire 85 000 dont avance 20 000 : dépenses « personnel » = 20 000 (avance) + 65 000 (net payé) = 85 000');

reset role;
select pg_temp.verifier(lepus.depense_avance(:'avance') = (select depense_id from public.depense_lignes where avance_id = :'avance')
  and (select count(*) = 1 from public.depense_lignes where avance_id = :'avance'),
  'Rattrapage des avances : sans doublon si la dépense existe déjà');
set local role authenticated;
select pg_temp.qui(:'P');
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_depense(gen_random_uuid(), %L,
  '{"lignes":[{"categorie_code":"personnel","description":"Salaire","montant":1000}]}')$$, :'ferme'),
  'CATEGORIE_RESERVEE', 'Une dépense « personnel » saisie à la main reste refusée');

-- ---------------------------------------------------------------------
-- 2. Tableau de bord
-- ---------------------------------------------------------------------
reset role;
-- Données d'élevage de la période (créées directement)
insert into public.animaux (id, ferme_id, code, sexe, race_id, date_naissance, origine, date_entree, categorie)
select x.id::uuid, :'ferme', x.code, x.sexe, r.id, current_date - 400, 'achete', current_date - 300, 'reproducteur'
from (values ('80000000-0000-0000-0000-0000000000a1', 'F-1', 'F'), ('80000000-0000-0000-0000-0000000000a2', 'F-2', 'F'),
             ('80000000-0000-0000-0000-0000000000a9', 'M-1', 'M')) x(id, code, sexe)
cross join public.races r where r.code = 'HYB' and r.organisation_id is null;
insert into public.saillies (id, ferme_id, femelle_id, male_id, date_saillie, date_palpation, resultat_palpation) values
  ('80000000-0000-0000-0000-0000000000b1', :'ferme', '80000000-0000-0000-0000-0000000000a1', '80000000-0000-0000-0000-0000000000a9', :'debut'::date - 31, :'debut', 'positive'),
  ('80000000-0000-0000-0000-0000000000b2', :'ferme', '80000000-0000-0000-0000-0000000000a2', '80000000-0000-0000-0000-0000000000a9', :'debut'::date - 31, :'debut', 'negative');
insert into public.portees (id, ferme_id, saillie_id, mere_id, code, date_naissance, nes_vivants, nes_morts) values
  ('80000000-0000-0000-0000-0000000000d1', :'ferme', '80000000-0000-0000-0000-0000000000b1', '80000000-0000-0000-0000-0000000000a1', 'P-1', :'debut', 8, 2);
insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, dest_portee_id)
values (:'ferme', :'debut', 'naissance', 8, '80000000-0000-0000-0000-0000000000d1');
set local role authenticated;
select pg_temp.qui(:'AN');
select public.rpc_enregistrer_mortalite(gen_random_uuid(), :'ferme', 'portee', '80000000-0000-0000-0000-0000000000d1', current_date, 1, 'accident');

select pg_temp.qui(:'P');
select public.rpc_enregistrer_vente(gen_random_uuid(), :'ferme', jsonb_build_object('lignes', jsonb_build_array(
  jsonb_build_object('type_produit', 'fumier', 'quantite', 4, 'prix_unitaire', 1500)),
  'encaissement', jsonb_build_object('montant', 5000)));
select public.rpc_tableau_de_bord(:'ferme', :'debut', :'fin') as tb \gset
select pg_temp.verifier((:'tb'::jsonb #>> '{reproduction,palpations}')::int = 2
  and (:'tb'::jsonb #>> '{reproduction,taux_palpation_positive}')::numeric = 0.5
  and (:'tb'::jsonb #>> '{reproduction,nes_vivants_par_portee}')::numeric = 8
  and (:'tb'::jsonb #>> '{reproduction,taux_mortinatalite}')::numeric = 0.2,
  'Tableau de bord : 2 palpations dont 50 % positives, 8 nés vivants par portée, 20 % de morts-nés');
select pg_temp.verifier((:'tb'::jsonb #>> '{mortalite,sous_la_mere}')::int = 1
  and :'tb'::jsonb #>> '{mortalite,par_cause,0,libelle}' = 'Accident'
  and (:'tb'::jsonb #>> '{effectifs,lapereaux_sous_mere}')::int = 7,
  'Tableau de bord : 1 mort sous la mère (accident), 7 lapereaux restants');
select pg_temp.verifier((:'tb'::jsonb #>> '{finances,ventes}')::numeric = 6000
  and (:'tb'::jsonb #>> '{finances,encaisse}')::numeric = 5000
  and (:'tb'::jsonb #>> '{finances,reste_a_encaisser}')::numeric = 1000
  and (:'tb'::jsonb #>> '{finances,charges}')::numeric = 85000
  and (:'tb'::jsonb #>> '{finances,resultat}')::numeric = -79000
  and jsonb_array_length(:'tb'::jsonb #> '{finances,par_mois}') = 1,
  'Tableau de bord : ventes 6 000, encaissé 5 000, reste 1 000, charges 85 000, résultat −79 000, 1 mois');

select pg_temp.qui(:'AN');
select pg_temp.verifier(not (public.rpc_tableau_de_bord(:'ferme', :'debut', :'fin') ? 'finances')
  and public.rpc_tableau_de_bord(:'ferme', :'debut', :'fin') ? 'reproduction',
  'Tableau de bord : l''animalier voit l''élevage, pas les finances');
select pg_temp.doit_echouer(format($$select public.rpc_tableau_de_bord(%L, current_date, current_date - 1)$$, :'ferme'),
  'PERIODE_INVALIDE', 'Tableau de bord : période inversée refusée');
select pg_temp.qui(:'AUT');
select pg_temp.doit_echouer(format($$select public.rpc_tableau_de_bord(%L, current_date, current_date)$$, :'ferme'),
  'ACCES_REFUSE', 'Tableau de bord : refusé hors de la ferme');

-- ---------------------------------------------------------------------
-- 3. Exports
-- ---------------------------------------------------------------------
select pg_temp.qui(:'P');
select pg_temp.verifier(split_part(public.rpc_export_csv(:'ferme', 'ventes'), E'\r\n', 1) like '%"Vente";"Date";"Client";"Produit"%'
  and split_part(public.rpc_export_csv(:'ferme', 'ventes'), E'\r\n', 2) like '%"Fumier"%6000%',
  'Export ventes : en-têtes en français, ligne du fumier à 6 000');
select pg_temp.verifier(public.rpc_export_csv(:'ferme', 'mortalites') like '%"Sous la mère";1;"Accident"%',
  'Export mortalités : groupe et cause lisibles');
select pg_temp.verifier(split_part(public.rpc_export_csv(:'ferme', 'soins'), E'\r\n', 1) like '%"Vente interdite jusqu''au"%',
  'Export soins : colonnes du délai d''attente');
select pg_temp.verifier(public.rpc_export_csv(:'ferme', 'depenses') like '%Avance sur salaire%',
  'Export dépenses : l''avance y figure');
select pg_temp.qui(:'AN');
select pg_temp.verifier(public.rpc_export_csv(:'ferme', 'ventes') = chr(65279) ||
  (select string_agg(x, ';') from (select '"' || unnest(array['Vente','Date','Client','Produit','Origine','Quantité','Poids (kg)',
   'Prix unitaire','Montant (FCFA)','Statut']) || '"' as x) t) || E'\r\n',
  'Export ventes par l''animalier : en-têtes seulement (les droits de lecture s''appliquent)');
select pg_temp.doit_echouer(format($$select public.rpc_export_csv(%L, 'salaires')$$, :'ferme'), 'JEU_INVALIDE', 'Export inconnu refusé');

rollback;
\echo 'Vérification rapports et exports terminée : transaction annulée, aucune donnée conservée.'
