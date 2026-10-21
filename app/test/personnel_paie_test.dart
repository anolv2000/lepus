// LEPUS 2 — Tests des règles du personnel et de la paie (sans serveur).
import 'package:flutter_test/flutter_test.dart';
import 'package:lepus/app/menu.dart';
import 'package:lepus/data/personnel_paie.dart';

BulletinVue bulletin(String id, String personne, DateTime debut, {String statut = 'brouillon', double net = 80000, double paye = 0}) =>
    BulletinVue(
        id: id, code: id, personnelId: personne, personnelNom: personne, debut: debut,
        fin: DateTime(debut.year, debut.month + 1, 0), salaireBase: 85000, gains: 10000, retenues: 15000, net: net,
        statut: statut, paye: paye, reste: net - paye);

void main() {
  test('période d\'un mois', () {
    expect(periodeDuMois(DateTime(2026, 10, 21)), (DateTime(2026, 10, 1), DateTime(2026, 10, 31)));
    expect(periodeDuMois(DateTime(2026, 2)), (DateTime(2026, 2, 1), DateTime(2026, 2, 28)));
    expect(periodeDuMois(DateTime(2026, 12, 5)).$2, DateTime(2026, 12, 31));
  });

  test('net estimé : base + gains − retenues − avances', () {
    final lignes = [
      LignePaieSaisie(type: 'prime', montant: 10000),
      LignePaieSaisie(type: 'heures_supp', montant: 5000),
      LignePaieSaisie(type: 'retenue', libelle: 'Absence', montant: 3000),
    ];
    expect(netEstime(85000, lignes, {'a1': 15000}), 82000);
  });

  test('ligne de bulletin envoyée : libellé par défaut', () {
    expect(LignePaieSaisie(type: 'indemnite', montant: 2000).versJson(), {'type': 'indemnite', 'libelle': 'Indemnité', 'montant': 2000.0});
    expect(LignePaieSaisie(type: 'prime', libelle: ' Rendement ', montant: 1).versJson()['libelle'], 'Rendement');
  });

  test('contrôle d\'un bulletin', () {
    expect(verifierBulletin(salaireBase: null, lignes: [], avances: {}, restesAvances: {}), contains('salaire'));
    expect(verifierBulletin(salaireBase: 85000, lignes: [LignePaieSaisie()], avances: {}, restesAvances: {}), contains('montant'));
    expect(verifierBulletin(salaireBase: 85000, lignes: [], avances: {'a1': 6000}, restesAvances: {'a1': 5000}), contains('plus que'));
    expect(
        verifierBulletin(salaireBase: 10000, lignes: [LignePaieSaisie(type: 'retenue', montant: 20000)], avances: {}, restesAvances: {}),
        contains('dépassent'));
    expect(verifierBulletin(salaireBase: 85000, lignes: [], avances: {'a1': 5000}, restesAvances: {'a1': 5000}), isNull);
  });

  test('bulletin du mois d\'une personne et état', () {
    final l = [
      bulletin('b-sept', 'p1', DateTime(2026, 9, 1), statut: 'paye', paye: 80000),
      bulletin('b-oct', 'p1', DateTime(2026, 10, 1), statut: 'valide', paye: 30000),
      bulletin('b-oct2', 'p2', DateTime(2026, 10, 1)),
    ];
    expect(bulletinDuMois(l, 'p1', DateTime(2026, 10))?.id, 'b-oct');
    expect(bulletinDuMois(l, 'p2', DateTime(2026, 9)), isNull);
    expect([l[0].aPayer, l[1].aPayer, l[2].aPayer, l[2].brouillon], [false, true, false, true]);
    expect(l[1].reste, 50000);
  });

  test('lecture d\'une fiche (sans salaire visible) et d\'un compte', () {
    final f = FichePersonnel.depuisJson({
      'id': 'p1', 'nom': 'Saffo', 'prenom': 'Olivier', 'fonction_code': 'animalier', 'type_contrat_code': 'salarie',
      'date_debut': '2026-01-15', 'date_fin': null, 'actif': true, 'profil_id': null,
    });
    expect([f.nomComplet, f.salaire, f.compteRelie, f.actif], ['Olivier Saffo', null, false, true]);
    final m = Membre.depuisJson({
      'membre_id': 'm1', 'profil_id': 'u1', 'role': 'animalier', 'actif': false, 'nom': 'Agossou', 'prenom': 'Koffi',
      'email': 'koffi@exemple.bj', 'personnel_id': 'p9',
    });
    expect([m.nomComplet, m.actif, m.personnelId], ['Koffi Agossou', false, 'p9']);
  });

  test('droits et menu', () {
    expect(peutGererPersonnel('administrateur'), isTrue);
    expect(peutGererPersonnel('comptable'), isFalse);
    expect(peutGererPaie('comptable'), isTrue);
    expect(peutGererPaie('administrateur'), isFalse);
    expect(peutGererComptes('responsable_elevage'), isFalse);
    expect(rubriqueDe('/paie')?.disponible, isTrue);
    expect(rubriqueDe('/personnel')?.disponible, isTrue);
    expect(rubriqueDe('/parametres')?.disponible, isFalse);
  });
}
