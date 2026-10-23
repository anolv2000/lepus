import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:lepus/i18n/anglais.dart';
import 'package:lepus/i18n/i18n.dart';

void main() {
  tearDown(() => definirLangue(Langue.fr));

  test('en français, les textes ne changent pas', () {
    expect(langueActive, Langue.fr);
    expect(traduire('Alertes'), 'Alertes');
    expect(tr<String?>(null), isNull);
  });

  test('en anglais : mots exacts, majuscules, espaces', () {
    definirLangue(Langue.en);
    expect(traduire('Alertes'), 'Alerts');
    expect(traduire('ALERTES'), 'ALERTS');
    expect(traduire(' Alertes '), ' Alerts ');
    expect(traduire('Femelle · Néo-Zélandais · 5 mois'), 'Doe · New Zealand · 5 mo');
    expect(traduire('ACTIONS CORRECTIVES (3)'), 'CORRECTIVE ACTIONS (3)');
  });

  test('en anglais : modèles avec valeurs', () {
    definirLangue(Langue.en);
    expect(traduire('3 jours'), '3 days');
    expect(traduire('1 an'), '1 year');
    expect(traduire('12 lapereaux sous la mère'), '12 kits with the doe');
    expect(traduire('Palpation de J-A082'), 'Palpation of J-A082');
    expect(traduire("3 tâches aujourd'hui, 1 en retard"), '3 tasks today, 1 overdue');
    expect(traduire('Logo non enregistré : ferme introuvable'), 'Logo not saved: farm not found');
  });

  test('une phrase saisie par l\'utilisateur reste intacte', () {
    definirLangue(Langue.en);
    expect(traduire('Donner le foin le matin'), 'Donner le foin le matin');
  });

  test('dictionnaire : chaque modèle anglais a ses valeurs', () {
    final repere = RegExp(r'\{\d*\}');
    for (final e in anglaisModeles.entries) {
      expect(repere.hasMatch(e.value), isTrue, reason: e.key);
    }
  });

  test('langue du téléphone', () {
    expect(Langue.depuisAppareil(const Locale('fr', 'BJ')), Langue.fr);
    expect(Langue.depuisAppareil(const Locale('en', 'GB')), Langue.en);
    expect(Langue.depuis('en'), Langue.en);
    expect(Langue.depuis('xx'), isNull);
  });
}
