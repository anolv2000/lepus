/// Adresse et clé publique du serveur, fournies au lancement :
/// flutter run --dart-define-from-file=config/local.json (fait par lancer.sh).
/// La clé publique (« publishable ») ne donne aucun droit sans
/// connexion : la sécurité est assurée par la base (RLS).
class Config {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseCle = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  static bool get estConfiguree => supabaseUrl.isNotEmpty && supabaseCle.isNotEmpty;
}
