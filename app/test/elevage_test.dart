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
    expect(rubriqueDe('/parametres')?.disponible, isTrue);
  });

  test('lots à la main : qui constitue, qui gère', () {
    expect(peutConstituerLot('animalier'), isTrue);
    expect(peutConstituerLot('responsable_elevage'), isTrue);
    expect(peutConstituerLot('comptable'), isFalse);
    expect(peutGererLot('proprietaire'), isTrue);
    expect(peutGererLot('administrateur'), isTrue);
    expect(peutGererLot('responsable_elevage'), isFalse);
    expect(peutGererLot('animalier'), isFalse);
    expect(peutGererPortee('proprietaire'), isTrue);
    expect(peutGererPortee('administrateur'), isTrue);
    expect(peutGererPortee('responsable_elevage'), isFalse);
    expect(peutGererPortee('animalier'), isFalse);
  });

  test('constitution d\'un lot : contrôles avant envoi', () {
    const codes = ['001', 'L-A'];
    expect(verifierConstitution(code: ' ', origine: 'reprise', codesExistants: codes, quantite: 3), 'Indiquez le code du lot.');
    expect(verifierConstitution(code: 'l-a', origine: 'reprise', codesExistants: codes, quantite: 3), 'Le lot L-A existe déjà.');
    expect(verifierConstitution(code: '002', origine: 'achat', codesExistants: codes), 'Indiquez le nombre de lapins.');
    expect(verifierConstitution(code: '002', origine: 'reprise', codesExistants: codes, quantite: 12), isNull);
    expect(verifierConstitution(code: '002', origine: 'transfert', codesExistants: codes), 'Ajoutez au moins un lot d\'origine.');
    expect(
        verifierConstitution(code: '002', origine: 'transfert', codesExistants: codes, sources: [SourceLot(quantite: 2)]),
        'Choisissez chaque lot d\'origine.');
    expect(
        verifierConstitution(
            code: '002', origine: 'transfert', codesExistants: codes,
            sources: [SourceLot(lotId: 'a', quantite: 2), SourceLot(lotId: 'a', quantite: 1)], effectifs: {'a': 10}),
        'Un lot d\'origine est choisi deux fois.');
    expect(
        verifierConstitution(
            code: '002', origine: 'transfert', codesExistants: codes, sources: [SourceLot(lotId: 'a', quantite: 11)], effectifs: {'a': 10}),
        'Un lot d\'origine ne compte que 10 lapin(s).');
    expect(
        verifierConstitution(
            code: '002', origine: 'transfert', codesExistants: codes,
            sources: [SourceLot(lotId: 'a', quantite: 4), SourceLot(lotId: 'b', quantite: 6)], effectifs: {'a': 10, 'b': 6}),
        isNull);
  });
}
