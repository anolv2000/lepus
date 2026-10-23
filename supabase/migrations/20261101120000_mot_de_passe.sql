-- =====================================================================
-- LEPUS 2 — Mot de passe oublié : réinitialisation par la ferme
--   Le lien par e-mail passe par Supabase Auth (service d'e-mail Brevo).
--   Pour le personnel sans e-mail (ou quand l'e-mail n'arrive pas), le
--   propriétaire ou l'administrateur donne un mot de passe temporaire :
--   * compte membre actif de la ferme, jamais son propre compte ;
--   * le compte d'un propriétaire ou d'un administrateur : propriétaire seulement ;
--   * 8 caractères au moins ; les sessions ouvertes du compte sont fermées ;
--   * métadonnée mdp_temporaire = true : l'application demande un nouveau
--     mot de passe à la prochaine connexion.
-- =====================================================================
create or replace function public.rpc_reinitialiser_mot_de_passe(p_ferme_id uuid, p_profil_id uuid, p_mot_de_passe text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_cible text;
begin
  perform lepus.exiger_role(p_ferme_id, array['proprietaire', 'administrateur']);
  if p_profil_id = lepus.utilisateur() then
    perform lepus.erreur('MOT_DE_PASSE_PERSONNEL', 'pour votre propre compte, utilisez « Mot de passe oublié » sur l''écran de connexion');
  end if;
  if length(coalesce(p_mot_de_passe, '')) < 8 then
    perform lepus.erreur('MOT_DE_PASSE_COURT', 'le mot de passe doit compter au moins 8 caractères');
  end if;

  select role into v_cible from public.membres_ferme
  where ferme_id = p_ferme_id and profil_id = p_profil_id and actif and annule_le is null;
  if v_cible is null then perform lepus.erreur('MEMBRE_INTROUVABLE', 'compte introuvable dans cette ferme'); end if;
  if v_cible in ('proprietaire', 'administrateur') and lepus.role_dans(p_ferme_id) <> 'proprietaire' then
    perform lepus.erreur('ACCES_REFUSE', 'seul un propriétaire réinitialise le mot de passe d''un propriétaire ou d''un administrateur');
  end if;

  update auth.users
  set encrypted_password = extensions.crypt(p_mot_de_passe, extensions.gen_salt('bf')),
      raw_user_meta_data = coalesce(raw_user_meta_data, '{}'::jsonb) || jsonb_build_object('mdp_temporaire', true),
      updated_at = now()
  where id = p_profil_id;

  -- Les appareils déjà connectés devront se reconnecter avec le nouveau mot de passe
  begin
    delete from auth.sessions where user_id = p_profil_id;
  exception when insufficient_privilege or undefined_table then null;
  end;

  return jsonb_build_object('profil_id', p_profil_id, 'role', v_cible);
end;
$$;

revoke execute on function public.rpc_reinitialiser_mot_de_passe(uuid, uuid, text) from public, anon;
grant execute on function public.rpc_reinitialiser_mot_de_passe(uuid, uuid, text) to authenticated;
