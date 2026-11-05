// LEPUS — Choix de l'apparence (sombre, clair ou celle du téléphone).
// Gardé dans le compte de l'utilisateur (métadonnées Supabase) : le choix le suit
// sur tous ses appareils, sans stockage local supplémentaire.
// Le thème clair (Lepus v2, crème et vert) est celui par défaut à l'ouverture, sur
// tous les formats. La clé « apparence_v2 » remplace l'ancienne « apparence » : les
// choix faits quand le sombre était le défaut sont ignorés, tout le monde repart en clair.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'session.dart';

enum Apparence {
  sombre('Sombre', Icons.dark_mode_outlined),
  clair('Clair', Icons.light_mode_outlined),
  automatique('Comme le téléphone', Icons.brightness_auto_outlined);

  const Apparence(this.libelle, this.icone);
  final String libelle;
  final IconData icone;

  ThemeMode get mode => switch (this) {
        Apparence.sombre => ThemeMode.dark,
        Apparence.clair => ThemeMode.light,
        Apparence.automatique => ThemeMode.system,
      };

  /// Lecture d'une valeur enregistrée ; clair par défaut.
  static Apparence depuis(Object? valeur) =>
      Apparence.values.where((a) => a.name == valeur).firstOrNull ?? Apparence.clair;
}

/// Clé du choix d'apparence dans les métadonnées du compte.
const _cleApparence = 'apparence_v2';

class ApparenceNotifier extends Notifier<Apparence> {
  bool _enregistrement = false;

  @override
  Apparence build() {
    final session = ref.watch(sessionProvider);
    void suivre() {
      if (_enregistrement) return;
      final valeur = session.utilisateur?.userMetadata?[_cleApparence];
      // Pas encore de choix dans le compte (ou déconnexion) : on garde l'apparence en cours,
      // par exemple celle choisie sur l'écran de connexion.
      if (valeur == null) return;
      final a = Apparence.depuis(valeur);
      if (a != state) state = a;
    }

    session.addListener(suivre);
    ref.onDispose(() => session.removeListener(suivre));
    return Apparence.depuis(session.utilisateur?.userMetadata?[_cleApparence]);
  }

  /// Applique tout de suite, puis enregistre dans le compte (si connecté).
  Future<void> choisir(Apparence a) async {
    state = a;
    final client = ref.read(supabaseProvider);
    if (client.auth.currentUser == null) return;
    _enregistrement = true;
    try {
      await client.auth.updateUser(UserAttributes(data: {_cleApparence: a.name}));
    } finally {
      _enregistrement = false;
    }
  }
}

final apparenceProvider = NotifierProvider<ApparenceNotifier, Apparence>(ApparenceNotifier.new);
