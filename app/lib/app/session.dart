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
      notifyListeners();
    });
  }

  final SupabaseClient _client;
  late final StreamSubscription<AuthState> _abonnement;
  MaFerme? _ferme;

  bool get connecte => _client.auth.currentSession != null;
  User? get utilisateur => _client.auth.currentUser;
  MaFerme? get ferme => _ferme;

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
