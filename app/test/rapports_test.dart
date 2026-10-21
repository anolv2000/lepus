// LEPUS 2 — Tests des rapports : périodes, lecture du tableau de bord, exports (sans serveur).
import 'package:flutter_test/flutter_test.dart';
import 'package:lepus/app/menu.dart';
import 'package:lepus/data/rapports.dart';

void main() {
  test('bornes des périodes', () {
    final j = DateTime(2026, 10, 21);
    expect(bornes(Periode.mois, j), (DateTime(2026, 10, 1), DateTime(2026, 10, 31)));
    expect(bornes(Periode.moisPrecedent, j), (DateTime(2026, 9, 1), DateTime(2026, 9, 30)));
    expect(bornes(Periode.trimestre, j), (DateTime(2026, 8, 1), DateTime(2026, 10, 31)));
    expect(bornes(Periode.annee, j), (DateTime(2026, 1, 1), DateTime(2026, 12, 31)));
    expect(bornes(Periode.moisPrecedent, DateTime(2026, 1, 15)), (DateTime(2025, 12, 1), DateTime(2025, 12, 31)));
  });

  test('pourcentages', () {
    expect(pourcentTexte(0.5), '50 %');
    expect(pourcentTexte(0.125), '12,5 %');
    expect(pourcentTexte(null), '—');
  });

  test('lecture du tableau de bord', () {
    final t = TableauDeBord({
      'effectifs': {'effectif_total': 286, 'lapereaux_sous_mere': 207},
      'reproduction': {'palpations': 2, 'taux_palpation_positive': 0.5, 'nes_vivants_par_portee': 8, 'taux_mortinatalite': null},
      'mortalite': {'total': 3, 'par_cause': [{'code': 'maladie', 'libelle': 'Maladie', 'quantite': 2}, {'code': 'x', 'libelle': 'Accident', 'quantite': 1}]},
      'alimentation': [{'produit': 'Granulés', 'unite': 'kg', 'quantite': 1108.0, 'valeur': 290357}],
      'sante': {'soins': 1, 'sujets': 6, 'cout': 0},
      'finances': {
        'ventes': 6000, 'charges': 85000, 'resultat': -79000,
        'par_mois': [{'mois': '2026-09', 'ventes': 0, 'depenses': 10}, {'mois': '2026-10', 'ventes': 6000, 'depenses': 85000}],
        'depenses_par_categorie': [{'code': 'personnel', 'libelle': 'Personnel', 'montant': 85000}],
      },
    });
    expect([t.effectif('effectif_total'), t.effectif('inconnu'), t.repro('palpations')], [286, 0, 2]);
    expect([t.tauxPalpationPositive, t.nesVivantsParPortee, t.tauxMortinatalite], [0.5, 8.0, null]);
    expect(t.mortsParCause.map((p) => '${p.libelle}=${p.valeur.toInt()}'), ['Maladie=2', 'Accident=1']);
    expect(t.alimentation.single.unite, 'kg');
    expect(t.valeurAlimentation, 290357);
    expect(t.finance('resultat'), -79000);
    expect(t.parMois.map((m) => m.mois), [DateTime(2026, 9), DateTime(2026, 10)]);
    expect(t.depensesParCategorie.single.libelle, 'Personnel');
  });

  test('tableau de bord sans finances (animalier)', () {
    final t = TableauDeBord({'effectifs': {'effectif_total': 10}});
    expect(t.finances, isNull);
    expect(t.finance('ventes'), 0);
    expect(t.parMois, isEmpty);
    expect(t.mortsParCause, isEmpty);
  });

  test('exports : nom de fichier et jeux réservés aux finances', () {
    expect(nomFichierExport('depenses', DateTime(2026, 10, 21, 15, 7)), 'depenses-20261021-1507.csv');
    expect(jeuxExport.where((j) => j.finances).map((j) => j.code), ['ventes', 'depenses']);
    expect(litFinances('animalier'), isFalse);
    expect(litFinances('consultation'), isTrue);
  });

  test('menu', () {
    expect(rubriqueDe('/rapports')?.disponible, isTrue);
    expect(rubriqueDe('/parametres')?.disponible, isFalse);
  });
}
