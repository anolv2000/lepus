-- Profil
insert into public.profils (id, nom, prenom, email)
select id, 'Aizan', 'Cyran', lower(email) from auth.users
where lower(email) = 'anolv2000@gmail.com'
on conflict (id) do update set nom = 'Aizan', prenom = 'Cyran';

-- Propriétaire de toutes les fermes de test
insert into public.membres_ferme (ferme_id, profil_id, role)
select f.id, u.id, 'proprietaire'
from public.fermes f, auth.users u
where lower(u.email) = 'anolv2000@gmail.com'
on conflict (ferme_id, profil_id) do update set role = 'proprietaire', actif = true;

-- Administrateur LEPUS
insert into public.administrateurs_lepus (profil_id)
select id from auth.users where lower(email) = 'anolv2000@gmail.com'
on conflict do nothing;

-- Vérification
select f.nom, f.statut, m.role from public.membres_ferme m
join public.fermes f on f.id = m.ferme_id
join auth.users u on u.id = m.profil_id
where lower(u.email) = 'anolv2000@gmail.com';