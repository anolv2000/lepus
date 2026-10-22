// LEPUS — Choix de l'apparence (sombre, clair ou celle du téléphone).
// Gardé dans le compte de l'utilisateur (métadonnées Supabase) : le choix le suit
// sur tous ses appareils, sans stockage local supplémentaire.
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

  /// Lecture d'une valeur enregistrée ; sombre par défaut (le thème des maquettes).
  static Apparence depuis(Object? valeur) =>
      Apparence.values.where((a) => a.name == valeur).firstOrNull ?? Apparence.sombre;
}

class ApparenceNotifier extends Notifier<Apparence> {
  bool _enregistrement = false;

  @override
  Apparence build() {
    final session = ref.watch(sessionProvider);
    void suivre() {
      if (_enregistrement) return;
      final valeur = session.utilisateur?.userMetadata?['apparence'];
      // Pas encore de choix dans le compte (ou déconnexion) : on garde l'apparence en cours,
      // par exemple celle choisie sur l'écran de connexion.
      if (valeur == null) return;
      final a = Apparence.depuis(valeur);
      if (a != state) state = a;
    }

    session.addListener(suivre);
    ref.onDispose(() => session.removeListener(suivre));
    return Apparence.depuis(session.utilisateur?.userMetadata?['apparence']);
  }

  /// Applique tout de suite, puis enregistre dans le compte (si connecté).
  Future<void> choisir(Apparence a) async {
    state = a;
    final client = ref.read(supabaseProvider);
    if (client.auth.currentUser == null) return;
    _enregistrement = true;
    try {
      await client.auth.updateUser(UserAttributes(data: {'apparence': a.name}));
    } finally {
      _enregistrement = false;
    }
  }
}

final apparenceProvider = NotifierProvider<ApparenceNotifier, Apparence>(ApparenceNotifier.new);
