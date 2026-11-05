// LEPUS 2 — Tests de la nouvelle apparence (thèmes, navigation du téléphone, menu en tuiles).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lepus/app/apparence.dart';
import 'package:lepus/app/menu.dart';
import 'package:lepus/app/theme.dart';
import 'package:lepus/widgets/lepus_ui.dart';

void main() {
  test('apparence : clair par défaut, valeur enregistrée relue', () {
    expect(Apparence.depuis(null), Apparence.clair);
    expect(Apparence.depuis('inconnue'), Apparence.clair);
    expect(Apparence.depuis('sombre'), Apparence.sombre);
    expect(Apparence.depuis('clair'), Apparence.clair);
    expect(Apparence.depuis('automatique').mode, ThemeMode.system);
    expect(Apparence.sombre.mode, ThemeMode.dark);
  });

  test('thèmes sombre et clair : fond, or et police', () {
    final sombre = themeLepus();
    final clair = themeLepus(sombre: false);
    expect(sombre.brightness, Brightness.dark);
    expect(clair.brightness, Brightness.light);
    expect(sombre.scaffoldBackgroundColor, const Color(0xFF0F0E0C));
    expect(sombre.colorScheme.primary, orLepus);
    expect(sombre.extension<TonsLepus>()?.accent, orLepus);
    expect(clair.extension<TonsLepus>()?.fond, const Color(0xFFF4F7F5));
    expect(clair.colorScheme.primary, vertLepus2);
    expect(vertLepus2, const Color(0xFF2F7D5B));
    // Élément choisi (onglet, bouton principal) : vert nuit, texte blanc
    expect(clair.extension<TonsLepus>()?.accentFond, nuitLepus);
    expect(clair.extension<TonsLepus>()?.surAccent, Colors.white);
    expect(sombre.textTheme.bodyMedium?.fontFamily, policeLepus);
  });

  test('formats d\'écran des maquettes v2', () {
    expect(formatDe(390), FormatEcran.telephone);
    expect(formatDe(820), FormatEcran.tablette);
    expect(formatDe(1180), FormatEcran.tablette);
    expect(formatDe(1280), FormatEcran.laptop);
    expect(formatDe(1440), FormatEcran.laptop);
    expect(formatDe(1920), FormatEcran.desktop);
  });

  test('barre du bas : 5 entrées, les autres rubriques allument « Menu »', () {
    expect(entreesBarre.map((e) => e.libelle), ['Aujourd\'hui', 'Cheptel', 'Reproduction', 'Portées', 'Menu']);
    expect(indexBarre('/accueil'), 0);
    expect(indexBarre('/reproducteurs'), 1);
    expect(indexBarre('/sante'), 4);
    expect(indexBarre('/menu'), 4);
  });

  test('libellés courts des tuiles et initiales du profil', () {
    expect(rubriqueDe('/lots')?.court, 'Engraissement');
    expect(rubriqueDe('/sante')?.court, 'Santé');
    expect(AvatarInitiales.initiales('cyran.aizan@exemple.bj'), 'CA');
    expect(AvatarInitiales.initiales('anolv2000@gmail.com'), 'AN');
    expect(AvatarInitiales.initiales(''), '?');
  });

  testWidgets('barre du bas : choix d\'une entrée, sur les deux thèmes', (tester) async {
    for (final theme in [themeLepus(), themeLepus(sombre: false)]) {
      String? choisie;
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        builder: (context, enfant) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(0.5)),
          child: enfant!,
        ),
        home: Scaffold(
          bottomNavigationBar: BarreNavigation(routeActive: '/stock', onChoix: (r) => choisie = r),
        ),
      ));
      await tester.tap(find.text('Portées'));
      expect(choisie, '/portees');
    }
  });
}
