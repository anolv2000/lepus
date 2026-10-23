update auth.users
set encrypted_password = extensions.crypt('Laurind@1989!(*(', extensions.gen_salt('bf')),
    email_confirmed_at = coalesce(email_confirmed_at, now())
where lower(email) = 'anolv2000@gmail.com'
returning email;