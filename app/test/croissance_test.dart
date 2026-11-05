// LEPUS 2 — Tests du suivi des poids des portées et des droits sur les reproducteurs (sans serveur).
import 'package:flutter_test/flutter_test.dart';
import 'package:lepus/data/croissance.dart';
import 'package:lepus/data/elevage.dart';
import 'package:lepus/data/reproduction.dart';

void main() {
  final naissance = DateTime(2026, 10, 1);
  final portee = PorteeVue(
    id: 'p1',
    code: 'P-J-A082-261001',
    mereId: 'm1',
    dateNaissance: naissance,
    nesVivants: 8,
    nesMorts: 1,
    effectif: 6,
    statut: 'allaitement',
    morts: 2,
  );
  final pesees = [
    // Volontairement dans le désordre, avec une pesée d'une autre portée et une de lot
    Pesee(id: '3', date: DateTime(2026, 10, 22), nbIndividus: 6, poidsMoyenKg: 0.42, porteeId: 'p1', ageJours: 21),
    Pesee(id: '1', date: DateTime(2026, 10, 8), nbIndividus: 7, poidsMoyenKg: 0.14, porteeId: 'p1'),
    Pesee(id: '2', date: DateTime(2026, 10, 15), nbIndividus: 6, poidsMoyenKg: 0.28, porteeId: 'p1', ageJours: 14),
    Pesee(id: '9', date: DateTime(2026, 10, 15), nbIndividus: 5, poidsMoyenKg: 0.3, porteeId: 'p2'),
    Pesee(id: '8', date: DateTime(2026, 10, 15), nbIndividus: 9, poidsMoyenKg: 1.2, lotId: 'l1'),
  ];

  test('pesées d\'une portée dans l\'ordre, âge et gain quotidien', () {
    final s = suiviPoids(pesees, porteeId: 'p1', naissance: naissance);
    expect(s.map((p) => p.ageJours).toList(), [7, 14, 21]); // âge calculé quand il manque
    expect(s.first.gainGJour, isNull);
    expect(s[1].gainGJour, closeTo(20, 0.001)); // (280 − 140) g / 7 j
    expect(s[2].gainGJour, closeTo(20, 0.001));
    expect(gainMoyen(s), closeTo(20, 0.001));
    expect(gainMoyen(s.take(1).toList()), isNull);
  });

  test('poids au sevrage : dernière pesée avant un âge', () {
    final s = suiviPoids(pesees, porteeId: 'p1', naissance: naissance);
    expect(peseeAvant(s, 15)?.poidsMoyenKg, 0.28);
    expect(peseeAvant(s, 33)?.ageJours, 21);
    expect(peseeAvant(s, 5), isNull);
  });

  test('jours entre deux dates (calendrier)', () {
    expect(joursEntre(DateTime(2026, 3, 1), DateTime(2026, 3, 31)), 30);
    expect(joursEntre(DateTime(2026, 10, 30, 23), DateTime(2026, 11, 2, 1)), 3);
  });

  test('mortalité sous la mère', () {
    expect(mortaliteSousLaMere(portee), 0.25);
  });

  test('poids attendu sur la courbe de référence (interpolation)', () {
    const courbe = [(28, 0.60), (35, 0.85), (42, 1.15)];
    expect(poidsAttendu(courbe, 28), 0.60);
    expect(poidsAttendu(courbe, 31), closeTo(0.7071, 0.001));
    expect(poidsAttendu(courbe, 42), 1.15);
    expect(poidsAttendu(courbe, 20), isNull);
    expect(poidsAttendu(courbe, 50), isNull);
    expect(poidsAttendu(const [], 30), isNull);
  });

  test('reproducteurs : qui peut ajouter et retirer', () {
    expect(peutAjouterReproducteur('animalier'), isTrue);
    expect(peutAjouterReproducteur('comptable'), isFalse);
    expect(motifsSortiePour('animalier'), ['mort']);
    expect(motifsSortiePour('agent_sante'), ['mort']);
    expect(motifsSortiePour('responsable_elevage'), ['mort', 'reforme', 'consommation', 'don']);
    expect(motifsSortiePour('consultation'), isEmpty);
  });
}
