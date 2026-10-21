-- =====================================================================
-- LEPUS 2 — Vérification du contrôle quotidien (étape 5)
-- Ferme fictive dont l'historique est daté par rapport à aujourd'hui (J).
-- On vérifie que chaque situation crée son alerte et sa tâche, que le
-- contrôle peut tourner plusieurs fois sans doublon, et que les alertes se
-- résolvent seules quand la situation est corrigée. Transaction annulée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/03_controle_quotidien.sql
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

grant execute on all functions in schema pg_temp to authenticated;

-- Nombre d'alertes non résolues d'un type pour un objet (ou pour toute la ferme)
create or replace function pg_temp.alertes(p_type text, p_objet uuid default null) returns integer
language sql as $$
  select count(*)::int from public.alertes
  where ferme_id = 'a0000000-0000-0000-0000-0000000000f1' and type = p_type and statut <> 'resolue'
    and (p_objet is null or objet_id = p_objet)
$$;

-- ---------------------------------------------------------------------
-- Ferme fictive (J = aujourd'hui)
-- ---------------------------------------------------------------------
insert into public.organisations (id, nom) values ('a0000000-0000-0000-0000-0000000000a1', 'Org contrôle');
insert into public.fermes (id, organisation_id, nom) values
  ('a0000000-0000-0000-0000-0000000000f1', 'a0000000-0000-0000-0000-0000000000a1', 'Ferme contrôle');
\set F 'a0000000-0000-0000-0000-0000000000f1'

insert into public.animaux (id, ferme_id, code, sexe, race_id, date_naissance, origine, date_entree, categorie)
select x.id::uuid, :'F', x.code, x.sexe, r.id, current_date - 400, 'achete', current_date - 300, 'reproducteur'
from (values ('a0000000-0000-0000-0000-000000000001', 'F-PALP', 'F'),   -- saillie non palpée en retard
             ('a0000000-0000-0000-0000-000000000002', 'F-MB',   'F'),   -- positive, pas de mise bas après 35 j
             ('a0000000-0000-0000-0000-000000000003', 'F-MERE', 'F'),   -- portée à peser / à sevrer
             ('a0000000-0000-0000-0000-000000000004', 'F-NEUVE','F'),   -- saillie récente : tâche seulement
             ('a0000000-0000-0000-0000-000000000009', 'M-1',    'M')) x(id, code, sexe)
cross join public.races r where r.code = 'HYB' and r.organisation_id is null;

insert into public.saillies (id, ferme_id, femelle_id, male_id, date_saillie, date_palpation, resultat_palpation) values
  ('a0000000-0000-0000-0000-00000000005a', :'F', 'a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000009', current_date - 20, null, null),
  ('a0000000-0000-0000-0000-00000000005b', :'F', 'a0000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000009', current_date - 40, current_date - 28, 'positive'),
  ('a0000000-0000-0000-0000-00000000005c', :'F', 'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000009', current_date - 75, current_date - 63, 'positive'),
  ('a0000000-0000-0000-0000-00000000005d', :'F', 'a0000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000009', current_date - 3, null, null);

-- Portée de F-MERE née il y a 43 jours, jamais pesée ni sevrée
insert into public.portees (id, ferme_id, saillie_id, mere_id, code, date_naissance, nes_vivants, nes_morts) values
  ('a0000000-0000-0000-0000-0000000000d1', :'F', 'a0000000-0000-0000-0000-00000000005c', 'a0000000-0000-0000-0000-000000000003',
   'P-TEST', current_date - 43, 6, 0);
insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, dest_portee_id)
values (:'F', current_date - 43, 'naissance', 6, 'a0000000-0000-0000-0000-0000000000d1');

-- Lot pesé hier, trop léger pour son âge (courbe HYB : 1,15 kg à 42 jours)
insert into public.lots (id, ferme_id, code, date_constitution, race_id)
select 'a0000000-0000-0000-0000-0000000000c1', :'F', 'L-TEST', current_date - 20, id
from public.races where code = 'HYB' and organisation_id is null;
insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, dest_lot_id, motif)
values (:'F', current_date - 20, 'reprise_historique', 10, 'a0000000-0000-0000-0000-0000000000c1', 'Test');
insert into public.pesees (ferme_id, lot_id, date_pesee, nb_individus, poids_total_kg, age_jours)
values (:'F', 'a0000000-0000-0000-0000-0000000000c1', current_date - 1, 10, 8.0, 42);

-- Produit sous le seuil, médicament périmé encore en stock, soin à rappeler
insert into public.produits (id, ferme_id, nom, categorie, unite_stock, seuil_min) values
  ('a0000000-0000-0000-0000-0000000000b7', :'F', 'Granulés test', 'aliment', 'kg', 100),
  ('a0000000-0000-0000-0000-0000000000b8', :'F', 'Antibio test', 'medicament', 'ml', 0);
insert into public.mouvements_stock (ferme_id, date_mouvement, produit_id, type, quantite, cout_unitaire)
values (:'F', current_date - 5, 'a0000000-0000-0000-0000-0000000000b7', 'entree', 40, 250);
insert into public.lots_fabrication (id, ferme_id, produit_id, numero_lot, date_peremption)
values ('a0000000-0000-0000-0000-0000000000b1', :'F', 'a0000000-0000-0000-0000-0000000000b8', 'LOT-OLD', current_date - 2);
insert into public.mouvements_stock (ferme_id, date_mouvement, produit_id, lot_fabrication_id, type, quantite, cout_unitaire)
values (:'F', current_date - 60, 'a0000000-0000-0000-0000-0000000000b8', 'a0000000-0000-0000-0000-0000000000b1', 'entree', 50, 10);

insert into public.personnel (id, ferme_id, nom, prenom, fonction_code, type_contrat_code, date_debut)
values ('a0000000-0000-0000-0000-0000000000e1', :'F', 'Test', 'Agent', 'agent_sante', 'salarie', current_date - 100);
insert into public.interventions_sanitaires (id, ferme_id, date_intervention, type_code, lot_id, nb_sujets,
                                             intervenant_id, date_rappel)
values ('a0000000-0000-0000-0000-00000000001a', :'F', current_date - 10, 'vaccin', 'a0000000-0000-0000-0000-0000000000c1', 10,
        'a0000000-0000-0000-0000-0000000000e1', current_date + 3);

-- ---------------------------------------------------------------------
-- Premier passage
-- ---------------------------------------------------------------------
select lepus.controle_quotidien(:'F', current_date) as res1 \gset

select pg_temp.verifier(pg_temp.alertes('retard_palpation', 'a0000000-0000-0000-0000-00000000005a') = 1,
  'Palpation non saisie 8 jours après la date prévue : alerte');
select pg_temp.verifier(pg_temp.alertes('retard_palpation', 'a0000000-0000-0000-0000-00000000005d') = 0,
  'Saillie de 3 jours : pas encore d''alerte de palpation');
select pg_temp.verifier(pg_temp.alertes('retard_mise_bas', 'a0000000-0000-0000-0000-00000000005b') = 1,
  'Palpation positive sans mise bas 40 jours après la saillie : alerte');
select pg_temp.verifier(pg_temp.alertes('sevrage_retard', 'a0000000-0000-0000-0000-0000000000d1') = 1,
  'Portée de 43 jours encore sous la mère : alerte de sevrage');
select pg_temp.verifier(pg_temp.alertes('pesee_manquee', 'a0000000-0000-0000-0000-0000000000d1') = 0,
  'Pas d''alerte de pesée hebdomadaire après l''âge de sevrage (l''alerte de sevrage suffit)');
select pg_temp.verifier(pg_temp.alertes('croissance_faible', 'a0000000-0000-0000-0000-0000000000c1') = 1,
  'Lot à 0,8 kg à 42 jours (1,15 kg attendus) : alerte de croissance');
select pg_temp.verifier(
  (select gravite = 'attention' and message like '%40 kg%' from public.alertes
   where type = 'stock_bas' and objet_id = 'a0000000-0000-0000-0000-0000000000b7' and statut = 'active'),
  'Stock de 40 kg pour un seuil de 100 : alerte de stock bas');
select pg_temp.verifier(
  (select gravite = 'critique' from public.alertes
   where type = 'peremption' and objet_id = 'a0000000-0000-0000-0000-0000000000b1' and statut = 'active'),
  'Médicament périmé encore en stock : alerte critique');
select pg_temp.verifier(
  (select gravite = 'info' from public.alertes
   where type = 'rappel_soin' and objet_id = 'a0000000-0000-0000-0000-00000000001a' and statut = 'active'),
  'Rappel de vaccin dans 3 jours : alerte d''information');

select pg_temp.verifier(
  (select count(*) from public.taches where objet_id = 'a0000000-0000-0000-0000-00000000005d'
     and type = 'palpation' and echeance = current_date + 9) = 1,
  'Saillie récente sans tâche : tâche de palpation créée pour J+12');
select pg_temp.verifier(
  (select count(*) from public.taches where objet_id = 'a0000000-0000-0000-0000-00000000005b' and type = 'mise_bas') = 0,
  'Pas de tâche de mise bas pour une gestation dépassée (l''alerte la remplace)');
select pg_temp.verifier(
  (select count(*) from public.taches where objet_id = 'a0000000-0000-0000-0000-0000000000d1' and type = 'sevrage') = 1,
  'Portée sans tâche de sevrage : tâche créée');
select pg_temp.verifier(
  (select count(*) from public.v_taches_a_faire where ferme_id = :'F' and urgence = 'en_retard') >= 1,
  'Liste de l''animalier : tâches en retard signalées');

-- ---------------------------------------------------------------------
-- Deuxième passage le même jour : aucun doublon
-- ---------------------------------------------------------------------
select lepus.controle_quotidien(:'F', current_date) as res2 \gset
select pg_temp.verifier((:'res2'::jsonb ->> 'alertes_nouvelles')::int = 0 and (:'res2'::jsonb ->> 'taches_creees')::int = 0,
  'Contrôle relancé : ni nouvelle alerte ni nouvelle tâche');
select pg_temp.verifier(
  not exists (select 1 from public.alertes where ferme_id = :'F' and statut <> 'resolue'
              group by type, objet_id having count(*) > 1),
  'Une seule alerte ouverte par situation');

-- Une alerte « vue » qui persiste n'est pas recréée
update public.alertes set statut = 'vue' where type = 'stock_bas' and ferme_id = :'F';
select lepus.controle_quotidien(:'F', current_date) as res3 \gset
select pg_temp.verifier(pg_temp.alertes('stock_bas') = 1, 'Alerte déjà vue : pas de doublon');

-- ---------------------------------------------------------------------
-- Corrections → résolution automatique
-- ---------------------------------------------------------------------
update public.saillies set date_palpation = current_date, resultat_palpation = 'negative'
where id = 'a0000000-0000-0000-0000-00000000005a';
insert into public.portees (ferme_id, saillie_id, mere_id, code, date_naissance, nes_vivants, nes_morts, motif_derogation)
values (:'F', 'a0000000-0000-0000-0000-00000000005b', 'a0000000-0000-0000-0000-000000000002', 'P-TEST2', current_date - 6, 5, 0, 'Test');
insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, dest_portee_id)
select :'F', current_date - 6, 'naissance', 5, id from public.portees where code = 'P-TEST2' and ferme_id = :'F';
insert into public.mouvements_stock (ferme_id, date_mouvement, produit_id, type, quantite, cout_unitaire)
values (:'F', current_date, 'a0000000-0000-0000-0000-0000000000b7', 'entree', 100, 250);
insert into public.mouvements_stock (ferme_id, date_mouvement, produit_id, lot_fabrication_id, type, quantite, motif)
values (:'F', current_date, 'a0000000-0000-0000-0000-0000000000b8', 'a0000000-0000-0000-0000-0000000000b1', 'perte', 50, 'Périmé');
insert into public.lots (id, ferme_id, code, date_constitution) values
  ('a0000000-0000-0000-0000-0000000000c2', :'F', 'L-SEVR', current_date);
insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_portee_id, dest_lot_id)
values (:'F', current_date, 'sevrage', 6, 'a0000000-0000-0000-0000-0000000000d1', 'a0000000-0000-0000-0000-0000000000c2');
update public.portees set statut = 'sevree', date_sevrage = current_date where id = 'a0000000-0000-0000-0000-0000000000d1';

select lepus.controle_quotidien(:'F', current_date) as res4 \gset
select pg_temp.verifier(pg_temp.alertes('retard_palpation') = 0, 'Palpation saisie : alerte résolue');
select pg_temp.verifier(pg_temp.alertes('retard_mise_bas') = 0, 'Mise bas saisie : alerte résolue');
select pg_temp.verifier(pg_temp.alertes('stock_bas') = 0, 'Stock réapprovisionné : alerte résolue (même déjà vue)');
select pg_temp.verifier(pg_temp.alertes('peremption') = 0, 'Lot périmé sorti en perte : alerte résolue');
select pg_temp.verifier(pg_temp.alertes('sevrage_retard') = 0, 'Portée sevrée : alerte résolue');
select pg_temp.verifier(
  (select count(*) from public.alertes where ferme_id = :'F' and statut = 'resolue' and resolue_le is not null) >= 5,
  'Alertes résolues datées (historique conservé, rien n''est supprimé)');
select pg_temp.verifier(
  (select count(*) from public.taches where objet_type = 'portee' and type = 'pesee' and statut = 'a_faire'
     and objet_id = (select id from public.portees where code = 'P-TEST2' and ferme_id = :'F')) = 4,
  'Nouvelle portée : pesées J+7, J+14, J+21, J+28 planifiées');

-- Alerte d'événement jamais résolue par le contrôle
insert into public.alertes (ferme_id, type, gravite, objet_type, objet_id, message)
values (:'F', 'mortalite_anormale', 'critique', 'lot', 'a0000000-0000-0000-0000-0000000000c1', 'Test');
select lepus.controle_quotidien(:'F', current_date) as res5 \gset
select pg_temp.verifier(pg_temp.alertes('mortalite_anormale') = 1,
  'Alerte de mortalité anormale conservée (seul un humain la clôt)');

-- Paramètre de ferme pris en compte : tolérance de poids élargie à 35 %
insert into public.parametres (ferme_id, cle, valeur, libelle)
values (:'F', 'tolerance_ecart_poids', 0.35, 'Test');
select lepus.controle_quotidien(:'F', current_date) as res6 \gset
select pg_temp.verifier(pg_temp.alertes('croissance_faible') = 0,
  'Paramètre de la ferme (tolérance 35 %) : alerte de croissance résolue');

-- Toutes les fermes : une ferme en erreur n'arrête pas les autres
select pg_temp.verifier(jsonb_array_length(lepus.controle_quotidien_toutes_fermes()) >= 1,
  'Contrôle de toutes les fermes actives');

-- ---------------------------------------------------------------------
-- Appel depuis l'application
-- ---------------------------------------------------------------------
insert into auth.users (id) values ('a0000000-0000-0000-0000-0000000000ab'), ('a0000000-0000-0000-0000-0000000000ac');
insert into public.profils (id, nom, prenom) values
  ('a0000000-0000-0000-0000-0000000000ab', 'Consult', 'Test'), ('a0000000-0000-0000-0000-0000000000ac', 'Etranger', 'Test');
insert into public.membres_ferme (ferme_id, profil_id, role) values (:'F', 'a0000000-0000-0000-0000-0000000000ab', 'consultation');

set local role authenticated;
select set_config('request.jwt.claim.sub', 'a0000000-0000-0000-0000-0000000000ab', true);
select pg_temp.verifier((public.rpc_actualiser_alertes(:'F') ->> 'alertes_nouvelles') is not null,
  'Un membre de la ferme peut actualiser les alertes');
select set_config('request.jwt.claim.sub', 'a0000000-0000-0000-0000-0000000000ac', true);
select pg_temp.doit_echouer(format('select public.rpc_actualiser_alertes(%L)', :'F'), 'ACCES_REFUSE',
  'Un non-membre ne peut pas actualiser les alertes d''une autre ferme');
select pg_temp.doit_echouer(format('select lepus.controle_quotidien(%L)', :'F'), 'permission denied',
  'Les fonctions internes du contrôle ne sont pas appelables par l''application');
reset role;

rollback;
