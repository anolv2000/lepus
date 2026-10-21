// LEPUS 2 — Tests des règles des portées et des lots (sans serveur).
import 'package:flutter_test/flutter_test.dart';
import 'package:lepus/app/menu.dart';
import 'package:lepus/data/elevage.dart';

void main() {
  test('poids lisible', () {
    expect(poidsTexte(0.368), '368 g');
    expect(poidsTexte(2.21), '2,21 kg');
    expect(poidsTexte(1.5), '1,5 kg');
    expect(poidsTexte(2.0), '2 kg');
  });

  test('prochain code de lot', () {
    expect(prochainCodeLot(['001', '002', '003', '04']), '005');
    expect(prochainCodeLot(const []), '001');
    expect(prochainCodeLot(['L-A', '12']), '013');
  });

  test('dernière pesée d\'une portée ou d\'un lot', () {
    final pesees = [
      Pesee(id: '1', date: DateTime(2026, 9, 17), nbIndividus: 6, poidsMoyenKg: 0.06, porteeId: 'p1'),
      Pesee(id: '2', date: DateTime(2026, 9, 27), nbIndividus: 6, poidsMoyenKg: 0.37, porteeId: 'p1'),
      Pesee(id: '3', date: DateTime(2026, 10, 1), nbIndividus: 6, poidsMoyenKg: 0.5, lotId: 'l1'),
    ];
    expect(dernierePesee(pesees, porteeId: 'p1')?.id, '2');
    expect(dernierePesee(pesees, lotId: 'l1')?.id, '3');
    expect(dernierePesee(pesees, porteeId: 'p9'), isNull);
  });

  group('Répartition d\'un sevrage', () {
    test('correcte : un lot existant + un nouveau', () {
      final lignes = [LigneSevrage(lotId: 'l1', quantite: 4), LigneSevrage(nouveauCode: '005', quantite: 2)];
      expect(verifierRepartition(lignes, 6), isNull);
      expect(lignes.map((l) => l.versJson()).toList(), [
        {'lot_id': 'l1', 'quantite': 4},
        {'nouveau_lot_code': '005', 'quantite': 2},
      ]);
    });
    test('refus : trop de lapereaux, quantité nulle, code manquant ou en double', () {
      expect(verifierRepartition([LigneSevrage(lotId: 'l1', quantite: 7)], 6), contains('ne compte que 6'));
      expect(verifierRepartition([LigneSevrage(lotId: 'l1', quantite: 0)], 6), isNotNull);
      expect(verifierRepartition([LigneSevrage(nouveauCode: ' ', quantite: 2)], 6), contains('code'));
      expect(verifierRepartition([LigneSevrage(nouveauCode: '005', quantite: 1), LigneSevrage(nouveauCode: '005', quantite: 1)], 6),
          contains('même code'));
      expect(verifierRepartition(const [], 6), isNotNull);
    });
  });

  test('lecture de v_effectif_lot', () {
    final l = LotVue.depuisJson({
      'lot_id': 'l1', 'code': '001', 'date_constitution': '2026-08-16', 'statut': 'actif', 'objectif': 'engraissement',
      'entrees': 7, 'morts': 2, 'vendus': 0, 'selectionnes': 0, 'effectif': 5, 'taux_mortalite': 0.2857,
    });
    expect([l.code, l.effectif, l.actif], ['001', 5, true]);
    expect(l.tauxMortalite, closeTo(0.2857, 1e-9));
  });

  test('portées et lots disponibles dans le menu', () {
    expect(rubriqueDe('/portees')?.disponible, isTrue);
    expect(rubriqueDe('/lots')?.disponible, isTrue);
    expect(rubriqueDe('/parametres')?.disponible, isFalse);
  });
}
