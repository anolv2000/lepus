-- =====================================================================
-- LEPUS 2 — Vérification des règles d'accès (étape 2)
-- Simule 6 utilisateurs (propriétaire, administrateur, animalier, comptable,
-- consultation de la ferme A ; propriétaire de la ferme B) et vérifie ce
-- que chacun peut voir et faire. Transaction annulée à la fin.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/01_rls_smoke.sql
-- =====================================================================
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
    if position(p_code in sqlerrm) > 0 or sqlstate = p_code then
      raise notice 'OK  % (refusé : %)', p_libelle, left(sqlerrm, 80);
      return;
    end if;
    raise exception 'ÉCHEC : % — erreur inattendue : % (%)', p_libelle, sqlerrm, sqlstate;
  end;
  raise exception 'ÉCHEC : % — aurait dû être refusé', p_libelle;
end $$;

create or replace function pg_temp.lignes(p_sql text) returns bigint
language plpgsql as $$
declare n bigint;
begin
  execute 'select count(*) from (' || p_sql || ') t' into n;
  return n;
end $$;

grant execute on all functions in schema pg_temp to anon, authenticated;

-- ---------------------------------------------------------------------
-- Données (en tant qu'administrateur de la base)
-- ---------------------------------------------------------------------
insert into auth.users (id) values
  ('10000000-0000-0000-0000-000000000001'), ('10000000-0000-0000-0000-000000000002'),
  ('10000000-0000-0000-0000-000000000003'), ('10000000-0000-0000-0000-000000000004'),
  ('10000000-0000-0000-0000-000000000005'), ('10000000-0000-0000-0000-000000000006');
insert into public.profils (id, nom, prenom) values
  ('10000000-0000-0000-0000-000000000001', 'Proprio', 'A'),
  ('10000000-0000-0000-0000-000000000002', 'Admin', 'A'),
  ('10000000-0000-0000-0000-000000000003', 'Animalier', 'A'),
  ('10000000-0000-0000-0000-000000000004', 'Comptable', 'A'),
  ('10000000-0000-0000-0000-000000000005', 'Consult', 'A'),
  ('10000000-0000-0000-0000-000000000006', 'Proprio', 'B');

insert into public.organisations (id, nom) values
  ('20000000-0000-0000-0000-0000000000a1', 'Org A'), ('20000000-0000-0000-0000-0000000000b1', 'Org B');
insert into public.fermes (id, organisation_id, nom) values
  ('30000000-0000-0000-0000-0000000000a1', '20000000-0000-0000-0000-0000000000a1', 'Ferme A'),
  ('30000000-0000-0000-0000-0000000000b1', '20000000-0000-0000-0000-0000000000b1', 'Ferme B');
insert into public.membres_ferme (ferme_id, profil_id, role) values
  ('30000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-000000000001', 'proprietaire'),
  ('30000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-000000000002', 'administrateur'),
  ('30000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-000000000003', 'animalier'),
  ('30000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-000000000004', 'comptable'),
  ('30000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-000000000005', 'consultation'),
  ('30000000-0000-0000-0000-0000000000b1', '10000000-0000-0000-0000-000000000006', 'proprietaire');

insert into public.animaux (ferme_id, code, sexe, race_id, date_naissance, origine, date_entree, categorie)
select f.ferme_id, f.code, 'F', r.id, '2025-09-01', 'achete', '2025-11-01', 'reproducteur'
from (values ('30000000-0000-0000-0000-0000000000a1'::uuid, 'J-A016'),
             ('30000000-0000-0000-0000-0000000000a1'::uuid, 'J-A010'),
             ('30000000-0000-0000-0000-0000000000b1'::uuid, 'X-001')) f(ferme_id, code)
cross join public.races r where r.code = 'HYB' and r.organisation_id is null;

insert into public.personnel (id, ferme_id, nom, prenom, fonction_code, type_contrat_code, date_debut, salaire_base) values
  ('40000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-0000000000a1', 'Saffo', 'Test', 'animalier', 'salarie', '2026-01-01', 85000);

insert into public.depenses (ferme_id, date_depense, mode_paiement_code) values
  ('30000000-0000-0000-0000-0000000000a1', '2026-10-12', 'especes');

-- ---------------------------------------------------------------------
-- Anonyme : aucun accès
-- ---------------------------------------------------------------------
set local role anon;
select pg_temp.doit_echouer('select * from public.animaux', '42501', 'Visiteur non connecté : aucune donnée');
select pg_temp.doit_echouer('select * from public.races', '42501', 'Visiteur non connecté : pas même le catalogue');
reset role;

-- ---------------------------------------------------------------------
-- Propriétaire de la ferme B : ne voit rien de la ferme A
-- ---------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claim.sub', '10000000-0000-0000-0000-000000000006', true);
select pg_temp.verifier(pg_temp.lignes('select 1 from public.animaux') = 1,
  'Ferme B ne voit que son animal (1), aucun de la ferme A');
select pg_temp.verifier(pg_temp.lignes('select 1 from public.fermes') = 1, 'Ferme B ne voit que sa ferme');
select pg_temp.verifier(pg_temp.lignes('select 1 from public.races') = 7, 'Catalogue standard visible (7 races)');
select pg_temp.doit_echouer($$insert into public.lots (ferme_id, code, date_constitution)
  values ('30000000-0000-0000-0000-0000000000a1', 'INTRUS', '2026-10-20')$$,
  'row-level security', 'Ferme B ne peut pas créer de lot dans la ferme A');
reset role;

-- ---------------------------------------------------------------------
-- Animalier de la ferme A
-- ---------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claim.sub', '10000000-0000-0000-0000-000000000003', true);
select pg_temp.verifier(pg_temp.lignes('select 1 from public.animaux') = 2, 'Animalier : voit les 2 animaux de sa ferme');
select pg_temp.doit_echouer($$insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, motif, dest_lot_id)
  values ('30000000-0000-0000-0000-0000000000a1', '2026-10-20', 'ajustement_inventaire', 5, 'test', null)$$,
  '42501', 'Animalier : pas d''écriture directe dans le registre des effectifs (RPC obligatoire)');
select pg_temp.doit_echouer('select salaire_base from public.personnel', '42501', 'Animalier : salaire illisible');
select pg_temp.verifier(pg_temp.lignes('select 1 from public.personnel') = 0,
  'Animalier : la fiche du personnel lui est masquée');
select pg_temp.verifier(pg_temp.lignes('select * from public.f_salaires(''30000000-0000-0000-0000-0000000000a1'')') = 0,
  'Animalier : la fonction des salaires ne renvoie rien');
select pg_temp.verifier(pg_temp.lignes('select 1 from public.depenses') = 0, 'Animalier : dépenses masquées');
select pg_temp.verifier(pg_temp.lignes('select 1 from public.journal_audit') = 0, 'Animalier : journal d''audit masqué');
select pg_temp.doit_echouer($$insert into public.lots (ferme_id, code, date_constitution)
  values ('30000000-0000-0000-0000-0000000000a1', '05', '2026-10-20')$$,
  'row-level security', 'Animalier : création de lot hors sevrage réservée au responsable');
update public.animaux set robe = 'test animalier' where code = 'J-A016';
select pg_temp.verifier((select robe is null from public.animaux where code = 'J-A016'),
  'Animalier : ne peut pas modifier une fiche animal (réservé aux rôles V)');
insert into public.taches (ferme_id, titre, type, echeance) values
  ('30000000-0000-0000-0000-0000000000a1', 'Nettoyer la cage 12', 'autre', '2026-10-21');
select pg_temp.verifier(true, 'Animalier : peut créer une tâche manuelle');
reset role;

-- ---------------------------------------------------------------------
-- Comptable de la ferme A
-- ---------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claim.sub', '10000000-0000-0000-0000-000000000004', true);
select pg_temp.verifier(
  (select salaire_base = 85000 from public.f_salaires('30000000-0000-0000-0000-0000000000a1')),
  'Comptable : lit les salaires par la fonction réservée');
select pg_temp.verifier(pg_temp.lignes('select 1 from public.depenses') = 1, 'Comptable : voit les dépenses');
insert into public.ventes (id, ferme_id, code, date_vente) values
  ('50000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-0000000000a1', 'V-2026-0001', '2026-10-20');
select pg_temp.verifier(true, 'Comptable : peut préparer une vente en brouillon');
select pg_temp.doit_echouer($$update public.ventes set statut = 'validee', valide_le = now()
  where id = '50000000-0000-0000-0000-000000000001'$$,
  'row-level security', 'Comptable : la validation d''une vente passe obligatoirement par la RPC');
update public.personnel set salaire_base = 90000 where id = '40000000-0000-0000-0000-000000000001';
select pg_temp.verifier(
  (select salaire_base = 90000 from public.f_salaires('30000000-0000-0000-0000-0000000000a1')),
  'Comptable : peut modifier un salaire');
reset role;

-- ---------------------------------------------------------------------
-- Administrateur de la ferme A
-- ---------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claim.sub', '10000000-0000-0000-0000-000000000002', true);
select pg_temp.doit_echouer($$update public.personnel set salaire_base = 1 where id = '40000000-0000-0000-0000-000000000001'$$,
  'SALAIRE_RESERVE', 'Administrateur : ne peut pas fixer un salaire');
update public.membres_ferme set role = 'consultation'
where profil_id = '10000000-0000-0000-0000-000000000001';
select pg_temp.verifier(
  (select role = 'proprietaire' from public.membres_ferme where profil_id = '10000000-0000-0000-0000-000000000001'),
  'Administrateur : ne peut pas rétrograder le propriétaire');
select pg_temp.doit_echouer($$update public.membres_ferme set role = 'proprietaire'
  where profil_id = '10000000-0000-0000-0000-000000000002'$$,
  'row-level security', 'Administrateur : ne peut pas se promouvoir propriétaire');
select pg_temp.verifier(pg_temp.lignes('select 1 from public.journal_audit') > 0, 'Administrateur : lit le journal d''audit');
insert into public.batiments (id, ferme_id, nom, type) values
  ('60000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-0000000000a1', 'Bâtiment A', 'maternite');
select pg_temp.verifier(true, 'Administrateur : peut créer un bâtiment');
reset role;

-- ---------------------------------------------------------------------
-- Consultation de la ferme A
-- ---------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claim.sub', '10000000-0000-0000-0000-000000000005', true);
select pg_temp.verifier(pg_temp.lignes('select 1 from public.animaux') = 2, 'Consultation : lit les animaux');
select pg_temp.doit_echouer($$insert into public.taches (ferme_id, titre, type, echeance)
  values ('30000000-0000-0000-0000-0000000000a1', 'Essai', 'autre', '2026-10-21')$$,
  'row-level security', 'Consultation : aucune saisie, même une tâche');
reset role;

-- ---------------------------------------------------------------------
-- Compte désactivé : plus aucun accès
-- ---------------------------------------------------------------------
update public.profils set actif = false where id = '10000000-0000-0000-0000-000000000003';
set local role authenticated;
select set_config('request.jwt.claim.sub', '10000000-0000-0000-0000-000000000003', true);
select pg_temp.verifier(pg_temp.lignes('select 1 from public.animaux') = 0, 'Compte désactivé : plus aucune donnée visible');
reset role;

rollback;
