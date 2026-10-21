-- =====================================================================
-- LEPUS 2 — Vérification des notifications et de l'export (étape 6)
-- Qui reçoit quoi, sans doublon ; préférences ; file d'envoi utilisée par
-- la fonction serveur ; droits ; export CSV. Transaction annulée.
-- Lancer : psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/verifications/04_notifications_export.sql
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

create or replace function pg_temp.nb(p_profil uuid, p_categorie text default null) returns integer
language sql as $$
  select count(*)::int from public.notifications
  where profil_id = p_profil and (p_categorie is null or categorie = p_categorie)
$$;
grant execute on all functions in schema pg_temp to authenticated, service_role;

\set F 'b0000000-0000-0000-0000-0000000000f1'
\set P 'b0000000-0000-0000-0000-000000000001'
\set AN 'b0000000-0000-0000-0000-000000000002'
\set AS 'b0000000-0000-0000-0000-000000000003'
\set CPT 'b0000000-0000-0000-0000-000000000004'
\set X 'b0000000-0000-0000-0000-000000000009'

insert into public.organisations (id, nom) values ('b0000000-0000-0000-0000-0000000000a1', 'Org notif');
insert into public.fermes (id, organisation_id, nom) values (:'F', 'b0000000-0000-0000-0000-0000000000a1', 'Ferme notif');
insert into auth.users (id) values (:'P'), (:'AN'), (:'AS'), (:'CPT'), (:'X');
insert into public.profils (id, nom, prenom) values
  (:'P', 'Proprio', 'T'), (:'AN', 'Animalier', 'T'), (:'AS', 'Sante', 'T'), (:'CPT', 'Compta', 'T'), (:'X', 'Etranger', 'T');
insert into public.membres_ferme (ferme_id, profil_id, role) values
  (:'F', :'P', 'proprietaire'), (:'F', :'AN', 'animalier'), (:'F', :'AS', 'agent_sante'), (:'F', :'CPT', 'comptable');
insert into public.personnel (id, ferme_id, profil_id, nom, prenom, fonction_code, type_contrat_code, date_debut)
values ('b0000000-0000-0000-0000-0000000000e2', :'F', :'AN', 'Animalier', 'T', 'animalier', 'salarie', current_date - 30);

-- ---------------------------------------------------------------------
-- Appareils
-- ---------------------------------------------------------------------
set local role authenticated;
select pg_temp.qui(:'P');  select public.rpc_enregistrer_appareil('jeton-proprio', 'android');
select pg_temp.qui(:'AN'); select public.rpc_enregistrer_appareil('jeton-animalier', 'android');
select public.rpc_enregistrer_appareil('jeton-tablette', 'web');
select pg_temp.verifier((select count(*) from public.appareils) = 2,
  'Un utilisateur ne voit que ses propres appareils');
select pg_temp.qui(:'CPT'); select public.rpc_enregistrer_appareil('jeton-tablette', 'web');
reset role;
select pg_temp.verifier((select profil_id = :'CPT' from public.appareils where jeton_push = 'jeton-tablette'),
  'Téléphone repris par un autre utilisateur : le jeton change de propriétaire');

-- ---------------------------------------------------------------------
-- Préférences par défaut
-- ---------------------------------------------------------------------
set local role authenticated;
select pg_temp.qui(:'AN');
select pg_temp.verifier(
  (select array_agg(categorie order by categorie) filter (where actif) from public.rpc_mes_notifications(:'F')) = array['taches_du_jour'],
  'Animalier : résumé des tâches activé par défaut, pas les alertes critiques');
select pg_temp.qui(:'P');
select pg_temp.verifier(
  (select array_agg(categorie order by categorie) filter (where actif) from public.rpc_mes_notifications(:'F')) = array['alertes_critiques'],
  'Propriétaire : alertes critiques activées par défaut');
reset role;

-- ---------------------------------------------------------------------
-- Alertes → notifications
-- ---------------------------------------------------------------------
insert into public.alertes (id, ferme_id, type, gravite, objet_type, objet_id, message) values
  ('b0000000-0000-0000-0000-00000000a001', :'F', 'mortalite_anormale', 'critique', 'lot', gen_random_uuid(), '4 décès aujourd''hui dans le lot 04');
select pg_temp.verifier(pg_temp.nb(:'P', 'alertes_critiques') = 1 and pg_temp.nb(:'AN') = 0 and pg_temp.nb(:'AS') = 0,
  'Alerte critique : seul le propriétaire est prévenu (immédiatement)');

insert into public.alertes (ferme_id, type, gravite, objet_type, objet_id, message) values
  (:'F', 'rappel_soin', 'info', 'intervention', gen_random_uuid(), 'Rappel vaccin demain');
select pg_temp.verifier(pg_temp.nb(:'AS', 'sante') = 1 and pg_temp.nb(:'P') = 1,
  'Rappel de soin : l''agent de santé est prévenu');

insert into public.alertes (ferme_id, type, gravite, objet_type, objet_id, message) values
  (:'F', 'peremption', 'critique', 'lot_fabrication', gen_random_uuid(), 'Antibiotique périmé');
select pg_temp.verifier(pg_temp.nb(:'P') = 2 and pg_temp.nb(:'AS') = 2,
  'Péremption critique : propriétaire et agent de santé, un message chacun');

insert into public.alertes (id, ferme_id, type, gravite, objet_type, objet_id, message) values
  ('b0000000-0000-0000-0000-00000000a004', :'F', 'stock_bas', 'attention', 'produit', gen_random_uuid(), 'Stock bas');
select pg_temp.verifier(pg_temp.nb(:'P') = 2, 'Alerte « attention » : pas de notification');
update public.alertes set gravite = 'critique', message = 'Rupture de stock' where id = 'b0000000-0000-0000-0000-00000000a004';
select pg_temp.verifier(pg_temp.nb(:'P') = 3, 'Alerte qui devient critique : notification envoyée');
update public.alertes set message = 'Rupture de stock (0 kg)' where id = 'b0000000-0000-0000-0000-00000000a004';
select pg_temp.verifier(pg_temp.nb(:'P') = 3, 'Simple mise à jour du message : pas de nouvelle notification');

-- Le propriétaire coupe les alertes critiques
set local role authenticated;
select pg_temp.qui(:'P');
insert into public.preferences_notifications (ferme_id, profil_id, categorie, actif) values (:'F', :'P', 'alertes_critiques', false);
select pg_temp.doit_echouer(
  format('insert into public.preferences_notifications (ferme_id, profil_id, categorie, actif) values (%L, %L, ''sante'', true)', :'F', :'AN'),
  'row-level security', 'On ne règle pas les notifications d''un autre utilisateur');
reset role;
insert into public.alertes (ferme_id, type, gravite, objet_type, objet_id, message) values
  (:'F', 'mortalite_anormale', 'critique', 'portee', gen_random_uuid(), 'Portée décimée');
select pg_temp.verifier(pg_temp.nb(:'P') = 3, 'Préférence respectée : plus d''alerte critique pour le propriétaire');

-- ---------------------------------------------------------------------
-- Résumé quotidien des tâches
-- ---------------------------------------------------------------------
insert into public.taches (ferme_id, titre, type, echeance, assigne_a) values
  (:'F', 'Palpation de J-A016', 'palpation', current_date, null),
  (:'F', 'Pesée de la portée P-1 (J+7)', 'pesee', current_date, 'b0000000-0000-0000-0000-0000000000e2'),
  (:'F', 'Sevrage de la portée P-2', 'sevrage', current_date - 4, null),
  (:'F', 'Palpation de B-008', 'palpation', current_date + 2, null);
select lepus.preparer_resume_quotidien(:'F', current_date) as n \gset
select pg_temp.verifier(:n = 1 and pg_temp.nb(:'AN', 'taches_du_jour') = 1,
  'Résumé du matin : un message pour l''animalier');
select pg_temp.verifier(
  (select titre = '2 tâches aujourd''hui, 1 en retard' and corps like '%Sevrage de la portée P-2%'
          and corps not like '%B-008%' from public.notifications where profil_id = :'AN'),
  'Résumé : tâches du jour et en retard, sans les tâches futures');
select lepus.preparer_resume_quotidien(:'F', current_date) as n2 \gset
select pg_temp.verifier(:n2 = 0, 'Résumé relancé le même jour : pas de doublon');

-- ---------------------------------------------------------------------
-- File d'envoi (fonction serveur, rôle service_role)
-- ---------------------------------------------------------------------
set local role authenticated;
select pg_temp.qui(:'AN');
select pg_temp.doit_echouer('select * from public.srv_reserver_notifications(10)', 'permission denied',
  'L''application ne peut pas vider la file d''envoi');
select pg_temp.verifier((select count(*) from public.notifications) = 1,
  'Chacun ne voit que ses notifications (boîte de réception)');
update public.notifications set lue_le = now();
select pg_temp.doit_echouer('update public.notifications set titre = ''x''', 'permission denied',
  'Le contenu d''une notification ne se modifie pas');
reset role;

set local role service_role;
create temp table lot as select * from public.srv_reserver_notifications(100);
reset role;
select pg_temp.verifier(
  (select count(*) from lot) = 4
  and (select count(*) from public.notifications where statut = 'sans_appareil') = 2,
  'Envoi : 4 messages réservés, 2 sans appareil (agent de santé) notés sans être envoyés');
select pg_temp.verifier(
  (select jetons = array['jeton-animalier'] from lot where titre like '%tâches%'),
  'Le message est accompagné des jetons actifs du destinataire');
set local role service_role;
select pg_temp.verifier((select count(*) from public.srv_reserver_notifications(100)) = 0,
  'Un message en cours n''est pas réservé deux fois');

select public.srv_resultat_notification(id, true) from lot where titre like '%tâches%';
select public.srv_resultat_notification(id, false, 'UNREGISTERED', array['jeton-proprio'])
from lot where titre not like '%tâches%';
reset role;
select pg_temp.verifier((select statut = 'envoyee' and envoyee_le is not null from public.notifications where profil_id = :'AN'),
  'Envoi réussi : notification « envoyée »');
select pg_temp.verifier(
  (select not actif and motif_desactivation = 'UNREGISTERED' from public.appareils where jeton_push = 'jeton-proprio'),
  'Jeton refusé par FCM : appareil désactivé (pas supprimé)');
select pg_temp.verifier((select count(*) from public.notifications where profil_id = :'P' and statut = 'a_envoyer') = 3,
  'Échec : message remis en file pour une nouvelle tentative');

set local role service_role;
select count(*) as reserves from public.srv_reserver_notifications(100) \gset
reset role;
select pg_temp.verifier(:reserves = 0
  and (select count(*) from public.notifications where profil_id = :'P' and statut = 'sans_appareil') = 3,
  'Plus aucun appareil actif : messages notés « sans appareil »');

update public.notifications set statut = 'en_cours', tentatives = 3 where profil_id = :'P';
set local role service_role;
select public.srv_resultat_notification(id, false, 'Erreur FCM') from public.notifications where profil_id = :'P';
reset role;
select pg_temp.verifier((select bool_and(statut = 'echec') from public.notifications where profil_id = :'P'),
  'Après 3 tentatives : échec définitif');
select pg_temp.doit_echouer('delete from public.notifications', 'SUPPRESSION_INTERDITE',
  'Historique des notifications non effaçable');
select pg_temp.verifier(has_schema_privilege('service_role', 'lepus', 'usage'),
  'Les fonctions serveur (service_role) peuvent déclencher les contrôles du schéma lepus');
select pg_temp.verifier(lepus.declencher_envoi() is not null, 'Déclenchement de l''envoi sans configuration : sans erreur');

-- ---------------------------------------------------------------------
-- Export CSV
-- ---------------------------------------------------------------------
insert into public.animaux (ferme_id, code, sexe, race_id, date_naissance, origine, date_entree, categorie, robe)
select :'F', x.code, x.sexe, r.id, date '2025-09-02', 'achete', date '2025-11-01', 'reproducteur', x.robe
from (values ('J-A016', 'F', 'Blanche; tachetée "noire"'), ('B-021', 'M', null)) x(code, sexe, robe)
cross join public.races r where r.code = 'HYB' and r.organisation_id is null;
insert into public.produits (id, ferme_id, nom, categorie, unite_stock, seuil_min)
values ('b0000000-0000-0000-0000-0000000000b7', :'F', 'Granulés', 'aliment', 'kg', 10);
insert into public.mouvements_stock (ferme_id, date_mouvement, produit_id, type, quantite, cout_unitaire, valeur)
values (:'F', current_date, 'b0000000-0000-0000-0000-0000000000b7', 'entree', 12.5, 260, 3250);
insert into public.depenses (id, ferme_id, date_depense, mode_paiement_code)
values ('b0000000-0000-0000-0000-0000000000d1', :'F', current_date, 'especes');
insert into public.depense_lignes (ferme_id, depense_id, categorie_code, nature, description, montant)
values (:'F', 'b0000000-0000-0000-0000-0000000000d1', 'aliments', 'charge', 'Granulés', 3250);

set local role authenticated;
select pg_temp.qui(:'P');
select public.rpc_export_csv(:'F', 'reproducteurs') as csv \gset
select pg_temp.verifier(left(:'csv', 1) = chr(65279) and split_part(:'csv', E'\r\n', 1) like '%"Numéro";"Boucle";"Race";"Sexe"%',
  'Export des reproducteurs : en-têtes en français, marque UTF-8 pour Excel');
select pg_temp.verifier(array_length(string_to_array(:'csv', E'\r\n'), 1) = 3,
  'Export : une ligne d''en-tête + une ligne par lapin');
select pg_temp.verifier(position('"Blanche; tachetée ""noire"""' in :'csv') > 0,
  'Export : point-virgule et guillemets protégés dans le texte');
select pg_temp.verifier(position('12,5' in public.rpc_export_csv(:'F', 'stock')) > 0,
  'Export du stock : virgule décimale française');
select pg_temp.verifier(position('3250' in public.rpc_export_csv(:'F', 'depenses')) > 0,
  'Propriétaire : export des dépenses');
select pg_temp.qui(:'AN');
select pg_temp.verifier(array_length(string_to_array(public.rpc_export_csv(:'F', 'depenses'), E'\r\n'), 1) = 2
  and position('3250' in public.rpc_export_csv(:'F', 'depenses')) = 0,
  'Animalier : l''export des dépenses ne contient aucune dépense (droits respectés)');
select pg_temp.qui(:'X');
select pg_temp.doit_echouer(format('select public.rpc_export_csv(%L, ''reproducteurs'')', :'F'), 'ACCES_REFUSE',
  'Un non-membre ne peut rien exporter');
select pg_temp.qui(:'P');
select pg_temp.doit_echouer(format('select public.rpc_export_csv(%L, ''salaires'')', :'F'), 'JEU_INVALIDE',
  'Seuls les exports prévus sont possibles');
reset role;

rollback;
