import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/modeles.dart';

final supabaseProvider = Provider<SupabaseClient>((ref) => Supabase.instance.client);

/// État de session de l'application : utilisateur connecté et ferme choisie.
/// Écouté par le routeur (redirections) et par les écrans.
class SessionLepus extends ChangeNotifier {
  SessionLepus(this._client) {
    _abonnement = _client.auth.onAuthStateChange.listen((etat) {
      if (etat.event == AuthChangeEvent.signedOut) _ferme = null;
      if (etat.event == AuthChangeEvent.passwordRecovery) _recuperation = true;
      notifyListeners();
    });
  }

  final SupabaseClient _client;
  late final StreamSubscription<AuthState> _abonnement;
  MaFerme? _ferme;

  bool get connecte => _client.auth.currentSession != null;
  User? get utilisateur => _client.auth.currentUser;
  MaFerme? get ferme => _ferme;

  /// Lien « mot de passe oublié » ouvert : sur le web, l'adresse porte ?recuperation=1.
  static final bool _lienRecuperation = Uri.base.queryParameters.containsKey('recuperation');
  bool _recuperation = false;

  /// Nouveau mot de passe à choisir : mot de passe temporaire donné par la ferme,
  /// ou arrivée par le lien « mot de passe oublié » (sauf s'il a déjà été changé depuis).
  bool get doitChangerMotDePasse {
    final u = utilisateur;
    if (u == null) return false;
    final meta = u.userMetadata ?? const <String, dynamic>{};
    if (meta['mdp_temporaire'] == true) return true;
    if (!_recuperation && !_lienRecuperation) return false;
    final demande = DateTime.tryParse(u.recoverySentAt ?? '');
    if (demande == null) return _recuperation;
    final change = DateTime.tryParse(meta['mdp_change_le']?.toString() ?? '');
    return change == null || change.isBefore(demande);
  }

  /// Après l'enregistrement du nouveau mot de passe.
  void motDePasseChange() {
    _recuperation = false;
    notifyListeners();
  }

  void choisirFerme(MaFerme? ferme) {
    _ferme = ferme;
    notifyListeners();
  }

  Future<void> deconnecter() => _client.auth.signOut();

  @override
  void dispose() {
    _abonnement.cancel();
    super.dispose();
  }
}

final sessionProvider = Provider<SessionLepus>((ref) {
  final session = SessionLepus(ref.watch(supabaseProvider));
  ref.onDispose(session.dispose);
  return session;
});
