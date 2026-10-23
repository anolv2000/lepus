-- =====================================================================
-- LEPUS 2 — Nommer un administrateur LEPUS (valide les nouvelles fermes).
-- À lancer une fois dans l'éditeur SQL de Supabase (projet lepus-dev,
-- puis production), après avoir créé son compte dans l'application.
-- Remplacer l'adresse ci-dessous par celle du compte.
-- =====================================================================
insert into public.administrateurs_lepus (profil_id)
select u.id from auth.users u
where lower(u.email) = lower('VOTRE-EMAIL@exemple.com')
on conflict do nothing;

-- Le profil doit exister (il est créé à la première ferme ou demande) ; sinon :
insert into public.profils (id, nom, prenom, email)
select u.id, coalesce(u.raw_user_meta_data ->> 'nom', 'À compléter'), coalesce(u.raw_user_meta_data ->> 'prenom', 'À compléter'), lower(u.email)
from auth.users u where lower(u.email) = lower('VOTRE-EMAIL@exemple.com')
on conflict (id) do nothing;

-- Vérification
select p.prenom, p.nom, p.email, a.ajoute_le
from public.administrateurs_lepus a join public.profils p on p.id = a.profil_id;
