import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../pages/accueil_page.dart';
import '../pages/connexion_page.dart';
import '../pages/fermes_page.dart';
import '../pages/inscription_page.dart';
import 'session.dart';

/// Parcours : connexion → choix de la ferme → accueil (tâches du jour, alertes).
final routeurProvider = Provider<GoRouter>((ref) {
  final session = ref.watch(sessionProvider);
  final routeur = GoRouter(
    initialLocation: '/accueil',
    refreshListenable: session,
    redirect: (context, etat) {
      final chemin = etat.matchedLocation;
      final publique = chemin == '/connexion' || chemin == '/inscription';
      if (!session.connecte) return publique ? null : '/connexion';
      if (publique) return '/fermes';
      if (session.ferme == null && chemin != '/fermes') return '/fermes';
      return null;
    },
    routes: [
      GoRoute(path: '/connexion', builder: (context, etat) => const ConnexionPage()),
      GoRoute(path: '/inscription', builder: (context, etat) => const InscriptionPage()),
      GoRoute(path: '/fermes', builder: (context, etat) => const FermesPage()),
      GoRoute(path: '/accueil', builder: (context, etat) => const AccueilPage()),
    ],
  );
  ref.onDispose(routeur.dispose);
  return routeur;
});
