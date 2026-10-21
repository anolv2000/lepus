-- =====================================================================
-- LEPUS 2 — Relier un compte de l'application à la ferme reprise de Sheets
-- Le compte doit exister (« Créer un compte » dans l'application).
-- Il devient propriétaire de la ferme reprise, et sa fiche du personnel
-- (même e-mail) est reliée à son compte. Rien n'est supprimé.
-- Usage :
--   psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" -v email=vous@exemple.com -f supabase/import/lier_compte.sql
-- =====================================================================
\set ON_ERROR_STOP on
select set_config('lepus.email', lower(:'email'), false) \gset ignore_

begin;
do $$
declare v_user uuid; v_ferme uuid; v_meta jsonb; v_email text := current_setting('lepus.email');
begin
  select id, raw_user_meta_data into v_user, v_meta from auth.users where lower(email) = v_email;
  if v_user is null then
    raise exception 'Aucun compte avec l''e-mail % : créez d''abord le compte dans l''application.', v_email;
  end if;
  select ferme_id into v_ferme from import.reprises order by id desc limit 1;
  if v_ferme is null then raise exception 'Aucune reprise trouvée : lancez d''abord ./supabase/import/importer.sh'; end if;

  insert into public.profils (id, nom, prenom, email)
  values (v_user, coalesce(nullif(v_meta ->> 'nom', ''), 'À compléter'),
          coalesce(nullif(v_meta ->> 'prenom', ''), 'À compléter'), v_email)
  on conflict (id) do nothing;

  insert into public.membres_ferme (ferme_id, profil_id, role)
  values (v_ferme, v_user, 'proprietaire')
  on conflict (ferme_id, profil_id) do nothing;

  update public.personnel set profil_id = v_user
  where ferme_id = v_ferme and profil_id is null and lower(email) = v_email;

  raise notice 'Compte % propriétaire de « % ».', v_email, (select nom from public.fermes where id = v_ferme);
end $$;
commit;
