// LEPUS 2 — Tests des séries des graphiques (sans serveur).
import 'package:flutter_test/flutter_test.dart';
import 'package:lepus/app/menu.dart';
import 'package:lepus/data/metriques.dart';

void main() {
  test('bornes des périodes des graphiques', () {
    final j = DateTime(2026, 10, 21);
    expect(bornesGraphique(PeriodeGraphique.mois3, j), (DateTime(2026, 8, 1), DateTime(2026, 10, 21)));
    expect(bornesGraphique(PeriodeGraphique.mois12, j), (DateTime(2025, 11, 1), DateTime(2026, 10, 21)));
  });

  test('lecture des séries et taux de mortalité des jeunes', () {
    final s = Series.depuisJson({
      'pas': 'semaine',
      'finances': true,
      'points': [
        {'debut': '2026-10-05', 'fin': '2026-10-11', 'reproducteurs': 58, 'sous_la_mere': 200, 'engraissement': 20,
         'jeunes_debut': 210, 'entrees_jeunes': 30, 'morts_sous_la_mere': 4, 'morts_engraissement': 2, 'morts_reproducteurs': 1,
         'naissances': 30, 'mises_bas': 4, 'sevres': 0, 'aliments_kg': 150.5, 'ventes': 15000, 'lapins_vendus': 3, 'encaisse': 10000, 'charges': 5000},
        {'debut': '2026-10-12', 'fin': '2026-10-18', 'reproducteurs': 58, 'sous_la_mere': 190, 'engraissement': 25,
         'jeunes_debut': 220, 'entrees_jeunes': 0, 'morts_sous_la_mere': 0, 'morts_engraissement': 0, 'morts_reproducteurs': 0,
         'naissances': 0, 'mises_bas': 0, 'sevres': 6, 'aliments_kg': 140, 'ventes': 0, 'lapins_vendus': 0, 'encaisse': 0, 'charges': 2000},
      ],
    });
    expect(s.points.first.total, 278);
    expect(s.points.first.morts, 7);
    expect(s.points.first.tauxMortaliteJeunes, closeTo(6 / 240, 1e-9));
    expect(s.points.last.tauxMortaliteJeunes, 0);
    expect(s.tauxMortaliteJeunes, closeTo(6 / 240, 1e-9));
    expect([s.morts, s.naissances, s.sevres, s.lapinsVendus], [7, 30, 6, 3]);
    expect([s.alimentsKg, s.ventes, s.charges], [290.5, 15000, 7000]);
    expect(s.etiquette(s.points.first), '05/10');
  });

  test('sans finances, sans jeunes', () {
    final s = Series.depuisJson({
      'pas': 'mois',
      'finances': false,
      'points': [{'debut': '2026-10-01', 'fin': '2026-10-21', 'reproducteurs': 5}],
    });
    expect(s.finances, isFalse);
    expect(s.points.single.ventes, isNull);
    expect(s.points.single.tauxMortaliteJeunes, isNull);
    expect(s.tauxMortaliteJeunes, isNull);
    expect(Series.depuisJson({'pas': 'mois', 'points': []}).tauxMortaliteJeunes, isNull);
  });

  test('nombres courts des axes', () {
    expect(nombreCourt(950), '950');
    expect(nombreCourt(1500), '1,5 k');
    expect(nombreCourt(12000), '12 k');
    expect(nombreCourt(1000), '1 k');
    expect(nombreCourt(1260000), '1,3 M');
    expect(nombreCourt(2.5), '2,5');
  });

  test('menu', () {
    expect(rubriqueDe('/graphiques')?.disponible, isTrue);
    expect(rubriqueDe('/graphiques')?.roles, isNull);
  });
}
