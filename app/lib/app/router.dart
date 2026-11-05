import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../pages/accueil_page.dart';
import '../pages/aliments_page.dart';
import '../pages/bientot_page.dart';
import '../pages/cadre.dart';
import '../pages/connexion_page.dart';
import '../pages/fermes_page.dart';
import '../pages/graphiques_page.dart';
import '../pages/finances_pages.dart';
import '../pages/inscription_page.dart';
import '../pages/menu_page.dart';
import '../pages/mot_de_passe_page.dart';
import '../pages/nouvelle_ferme_page.dart';
import '../pages/parametres_page.dart';
import '../pages/personnel_paie_pages.dart';
import '../pages/rapports_page.dart';
import '../pages/portees_lots_pages.dart';
import '../pages/reproducteurs_page.dart';
import '../pages/suivi_portee_page.dart';
import '../pages/reproduction_page.dart';
import '../pages/sante_stock_pages.dart';
import 'menu.dart';
import 'session.dart';

/// Parcours : connexion → choix de la ferme → rubriques de la ferme (menu).
final routeurProvider = Provider<GoRouter>((ref) {
  final session = ref.watch(sessionProvider);
  final routeur = GoRouter(
    initialLocation: '/accueil',
    refreshListenable: session,
    redirect: (context, etat) {
      final chemin = etat.matchedLocation;
      final publique = chemin == '/connexion' || chemin == '/inscription';
      if (!session.connecte) return publique ? null : '/connexion';
      // Mot de passe temporaire ou lien « mot de passe oublié » : nouveau mot de passe d'abord
      if (session.doitChangerMotDePasse) return chemin == '/mot-de-passe' ? null : '/mot-de-passe';
      if (publique || chemin == '/mot-de-passe') return '/fermes';
      final ferme = session.ferme;
      if (ferme == null) return chemin.startsWith('/fermes') ? null : '/fermes';
      // Rubrique non autorisée pour ce rôle (lien ou favori) → accueil
      final r = rubriqueDe(chemin);
      if (r != null && r.roles != null && !r.roles!.contains(ferme.role)) return '/accueil';
      return null;
    },
    routes: [
      GoRoute(path: '/connexion', builder: (context, etat) => const ConnexionPage()),
      GoRoute(path: '/inscription', builder: (context, etat) => const InscriptionPage()),
      GoRoute(path: '/mot-de-passe', builder: (context, etat) => const MotDePassePage()),
      GoRoute(path: '/fermes', builder: (context, etat) => const FermesPage(), routes: [
        GoRoute(
          path: 'nouvelle',
          builder: (context, etat) => NouvelleFermePage(organisationId: etat.uri.queryParameters['organisation']),
        ),
      ]),
      ShellRoute(
        builder: (context, etat, enfant) =>
            CadreLepus(route: racineDe(etat.matchedLocation), chemin: etat.matchedLocation, child: enfant),
        routes: [
          // Écran « Menu » du téléphone (toutes les rubriques en tuiles)
          GoRoute(path: '/menu', builder: (context, etat) => const MenuPage()),
          for (final r in rubriques)
            GoRoute(
              path: r.route,
              builder: (context, etat) => switch (r.route) {
                '/accueil' => const AccueilPage(),
                '/alertes' => const AlertesPage(),
                '/reproducteurs' => const ReproducteursPage(),
                '/reproduction' => const ReproductionPage(),
                '/portees' => const PorteesPage(),
                '/lots' => const LotsPage(),
                '/aliments' => const AlimentsPage(),
                '/sante' => const SantePage(),
                '/stock' => const StockPage(),
                '/ventes' => const VentesPage(),
                '/depenses' => const DepensesPage(),
                '/paie' => const PaiePage(),
                '/personnel' => const PersonnelPage(),
                '/rapports' => const RapportsPage(),
                '/graphiques' => const GraphiquesPage(),
                '/parametres' => const ParametresPage(),
                _ => BientotPage(rubrique: r),
              },
              routes: [
                if (r.route == '/reproducteurs')
                  GoRoute(
                    path: ':id',
                    builder: (context, etat) => FicheAnimalPage(animalId: etat.pathParameters['id']!),
                  ),
                if (r.route == '/portees')
                  GoRoute(
                    path: ':id',
                    builder: (context, etat) => SuiviPorteePage(porteeId: etat.pathParameters['id']!),
                  ),
                if (r.route == '/sante')
                  GoRoute(
                    path: 'investigation/:id',
                    builder: (context, etat) => FicheInvestigationPage(investigationId: etat.pathParameters['id']!),
                  ),
              ],
            ),
        ],
      ),
    ],
  );
  ref.onDispose(routeur.dispose);
  return routeur;
});
