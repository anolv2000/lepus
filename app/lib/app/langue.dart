// LEPUS — Choix de la langue (français ou anglais).
// Par défaut, celle du téléphone ; le choix est gardé dans le compte de l'utilisateur
// (métadonnées Supabase), comme l'apparence : il le suit sur tous ses appareils.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../i18n/i18n.dart';
import 'session.dart';

/// Langue au lancement, avant toute préférence du compte (fixée par main() depuis le téléphone).
Langue langueDemarrage = Langue.fr;

class LangueNotifier extends Notifier<Langue> {
  bool _enregistrement = false;

  @override
  Langue build() {
    final session = ref.watch(sessionProvider);
    void suivre() {
      if (_enregistrement) return;
      // Pas encore de choix dans le compte (ou déconnexion) : on garde la langue en cours.
      final l = Langue.depuis(session.utilisateur?.userMetadata?['langue']);
      if (l != null && l != state) state = l;
    }

    session.addListener(suivre);
    ref.onDispose(() => session.removeListener(suivre));
    return Langue.depuis(session.utilisateur?.userMetadata?['langue']) ?? langueDemarrage;
  }

  /// Applique tout de suite, puis enregistre dans le compte (si connecté).
  Future<void> choisir(Langue l) async {
    state = l;
    final client = ref.read(supabaseProvider);
    if (client.auth.currentUser == null) return;
    _enregistrement = true;
    try {
      await client.auth.updateUser(UserAttributes(data: {'langue': l.name}));
    } finally {
      _enregistrement = false;
    }
  }
}

final langueProvider = NotifierProvider<LangueNotifier, Langue>(LangueNotifier.new);
