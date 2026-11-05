// LEPUS 2 — Tests de l'application (sans serveur).
// Lancer : flutter test
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lepus/app/menu.dart';
import 'package:lepus/data/modeles.dart';
import 'package:lepus/data/regroupement.dart';
import 'package:lepus/widgets/listes.dart';
import 'package:lepus/widgets/menu_lepus.dart';

Tache tache(String titre, DateTime echeance, {String type = 'palpation'}) =>
    Tache(id: titre, titre: titre, type: type, echeance: echeance);

Alerte alerte(String id, Gravite g, DateTime le) =>
    Alerte(id: id, type: 'stock_bas', gravite: g, message: 'Message $id', statut: 'active', creeLe: le);

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));
  final maintenant = DateTime(2026, 10, 21, 10, 30);

  group('Lecture des données du serveur', () {
    test('ferme et rôle', () {
      final f = MaFerme.depuisMembre({
        'role': 'animalier',
        'fermes': {'id': 'f1', 'nom': 'Ferme Bénin Lapin', 'localite': 'Tori-Bossito'},
      });
      expect([f.id, f.nom, f.libelleRole], ['f1', 'Ferme Bénin Lapin', 'Animalier']);
    });

    test('tâche de la vue v_taches_a_faire', () {
      final t = Tache.depuisJson({
        'tache_id': 't1', 'titre': 'Palpation de J-A016', 'type': 'palpation', 'echeance': '2026-10-21',
        'objet_type': 'saillie', 'objet_id': 's1', 'assigne_nom': null, 'ferme_id': 'f1',
      });
      expect(t.echeance, DateTime(2026, 10, 21));
      expect(t.objetType, 'saillie');
    });

    test('alerte : gravité et libellé', () {
      final a = Alerte.depuisJson({
        'id': 'a1', 'type': 'sevrage_retard', 'gravite': 'critique', 'message': 'm',
        'statut': 'active', 'cree_le': '2026-10-21T05:00:00+00:00',
      });
      expect(a.gravite, Gravite.critique);
      expect(a.libelleType, 'Sevrage en retard');
    });
  });

  group('Regroupement des tâches', () {
    test('en retard, aujourd\'hui, à venir sur 7 jours ; au-delà ignoré', () {
      final g = grouperTaches([
        tache('B', DateTime(2026, 10, 21)),
        tache('Vieille', DateTime(2026, 10, 10)),
        tache('A', DateTime(2026, 10, 21)),
        tache('Demain', DateTime(2026, 10, 22)),
        tache('Dans 7 j', DateTime(2026, 10, 28)),
        tache('Dans 8 j', DateTime(2026, 10, 29)),
      ], maintenant);
      expect(g[Urgence.enRetard]!.map((t) => t.titre), ['Vieille']);
      expect(g[Urgence.aujourdhui]!.map((t) => t.titre), ['A', 'B']);
      expect(g[Urgence.aVenir]!.map((t) => t.titre), ['Demain', 'Dans 7 j']);
    });

    test('jours de retard', () {
      expect(joursDeRetard(tache('x', DateTime(2026, 10, 15)), maintenant), 6);
    });
  });

  test('alertes : critiques d\'abord, puis les plus récentes', () {
    final l = trierAlertes([
      alerte('info', Gravite.info, DateTime(2026, 10, 21)),
      alerte('att-ancienne', Gravite.attention, DateTime(2026, 10, 1)),
      alerte('crit', Gravite.critique, DateTime(2026, 9, 1)),
      alerte('att-recente', Gravite.attention, DateTime(2026, 10, 20)),
    ]);
    expect(l.map((a) => a.id), ['crit', 'att-recente', 'att-ancienne', 'info']);
  });

  group('Messages d\'erreur en français', () {
    test('code technique retiré', () {
      expect(messageLisible(Exception('ignored')), isNotEmpty);
      expect(messageLisible(_Erreur('EFFECTIF_INSUFFISANT: le lot 04 ne compte que 4 lapins')),
          'Le lot 04 ne compte que 4 lapins');
    });
    test('connexion', () {
      expect(messageConnexion('invalid_credentials', 'Invalid login credentials'), 'E-mail ou mot de passe incorrect.');
      expect(messageConnexion(null, 'ClientException: Failed host lookup'), 'Serveur injoignable : vérifiez la connexion.');
    });
  });

  group('Menu', () {
    test('rubriques selon le rôle', () {
      final animalier = rubriquesPour('animalier').map((r) => r.route);
      expect(animalier, containsAll(['/accueil', '/alertes', '/reproduction', '/stock', '/rapports']));
      expect(animalier, isNot(contains('/paie')));
      expect(animalier, isNot(contains('/depenses')));
      expect(rubriquesPour('comptable').map((r) => r.route), containsAll(['/paie', '/depenses']));
      expect(rubriquesPour('proprietaire').length, rubriques.length);
    });

    testWidgets('menu : sections, compteur d\'alertes, choix d\'une rubrique', (tester) async {
      Rubrique? choisie;
      // Écran haut : le menu (liste paresseuse) affiche toutes ses sections sans défiler.
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // La police des tests (Ahem) dessine chaque lettre comme un carré de 14 px :
      // on réduit le texte pour que les libellés tiennent dans le menu, comme avec la vraie police.
      await tester.pumpWidget(MaterialApp(
        builder: (context, enfant) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(0.5)),
          child: enfant!,
        ),
        home: Scaffold(
          body: MenuLepus(
            rubriques: rubriquesPour('proprietaire'),
            routeActive: '/accueil',
            ferme: 'Ferme Bénin Lapin',
            role: 'Propriétaire',
            nbAlertes: 45,
            fixe: true,
            onChoix: (r) => choisie = r,
          ),
        ),
      ));
      expect(find.text('TERRAIN'), findsOneWidget);
      expect(find.text('GESTION'), findsOneWidget);
      expect(find.text('45'), findsOneWidget);
      await tester.tap(find.text('Alertes'));
      expect(choisie?.route, '/alertes');
    });

    testWidgets('barre latérale grand écran : Cheptel, section Ferme, utilisateur', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        builder: (context, enfant) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(0.5)),
          child: enfant!,
        ),
        home: Scaffold(
          body: SizedBox(
            width: 236,
            child: MenuLepus(
              rubriques: rubriquesPour('proprietaire'),
              routeActive: '/reproducteurs',
              ferme: 'Ferme Bénin Lapin',
              role: 'Propriétaire',
              large: true,
              nomUtilisateur: 'Cyran Aizan',
              initiales: 'CA',
              onChoix: (_) {},
            ),
          ),
        ),
      ));
      expect(find.text('Cheptel'), findsOneWidget);
      expect(find.text('FERME'), findsOneWidget);
      expect(find.text('Cyran Aizan'), findsOneWidget);
      expect(find.text('CA'), findsOneWidget);
    });
  });

  group('Écrans', () {
    testWidgets('liste des tâches : sections et retard', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListeTaches(maintenant: maintenant, taches: [
            tache('Sevrage de la portée P-B-010', DateTime(2026, 10, 12), type: 'sevrage'),
            tache('Palpation de A034', DateTime(2026, 10, 21)),
            tache('Pesée de la portée P-X (J+7)', DateTime(2026, 10, 23), type: 'pesee'),
          ]),
        ),
      ));
      expect(find.text('En retard (1)'), findsOneWidget);
      expect(find.text('En retard de 9 j'), findsOneWidget);
      expect(find.text('Aujourd\'hui (1)'), findsOneWidget);
      expect(find.text('À venir (1)'), findsOneWidget);
      expect(find.text('vendredi 23 octobre'), findsOneWidget);
    });

    testWidgets('aucune tâche', (tester) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: ListeTaches(maintenant: maintenant, taches: const []))));
      expect(find.text('Aucune tâche pour les 7 prochains jours.'), findsOneWidget);
    });

    testWidgets('alertes : gravité affichée en toutes lettres', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: ListeAlertes(alertes: [alerte('a', Gravite.critique, DateTime(2026, 10, 21, 6))])),
      ));
      expect(find.text('Critique · Stock bas'), findsOneWidget);
      expect(find.byTooltip('Effacer cette alerte'), findsNothing);
    });

    testWidgets('alertes : effacer (propriétaire, administrateur)', (tester) async {
      List<Alerte>? effacees;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListeAlertes(
            alertes: [alerte('a', Gravite.critique, DateTime(2026, 10, 21, 6)), alerte('b', Gravite.attention, DateTime(2026, 10, 21, 7))],
            onEffacer: (l) async => effacees = l,
          ),
        ),
      ));
      await tester.tap(find.byTooltip('Effacer cette alerte').first);
      expect(effacees?.length, 1);
      await tester.tap(find.text('Tout effacer (2)'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Effacer'));
      await tester.pumpAndSettle();
      expect(effacees?.length, 2);
    });
  });
}

class _Erreur {
  _Erreur(this.message);
  final String message;
}
