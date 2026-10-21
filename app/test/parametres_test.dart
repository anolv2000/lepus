// LEPUS 2 — Tests des paramètres de la ferme (sans serveur).
import 'package:flutter_test/flutter_test.dart';
import 'package:lepus/app/menu.dart';
import 'package:lepus/data/parametres.dart';

void main() {
  test('valeurs lisibles', () {
    expect(valeurTexte(12, 'jours'), '12 jours');
    expect(valeurTexte(1, 'jours'), '1 jour');
    expect(valeurTexte(0.15, 'ratio'), '15 %');
    expect(valeurTexte(0.036, 'ratio'), '3,6 %');
    expect(valeurTexte(3, 'lapins'), '3 lapins');
  });

  test('saisie : un pourcentage devient un ratio', () {
    expect(lireValeur('15', 'ratio'), 0.15);
    expect(lireValeur('3,6 %', 'ratio'), closeTo(0.036, 1e-12));
    expect(lireValeur('35', 'jours'), 35);
    expect(lireValeur('abc', 'jours'), isNull);
    expect(valeurSaisie(0.15, 'ratio'), '15');
    expect(valeurSaisie(30, 'jours'), '30');
  });

  test('valeur personnalisée ou standard', () {
    const p = ParametreDetail(cle: 'age_sevrage', libelle: 'Âge de sevrage', unite: 'jours', defaut: 30, valeurFerme: 35);
    const q = ParametreDetail(cle: 'age_sevrage', libelle: 'Âge de sevrage', unite: 'jours', defaut: 30, valeurFerme: 30);
    const r = ParametreDetail(cle: 'delai_palpation', libelle: 'Palpation', unite: 'jours', defaut: 12);
    expect([p.valeur, p.personnalise], [35, true]);
    expect([q.valeur, q.personnalise], [30, false]);
    expect([r.valeur, r.personnalise], [12, false]);
  });

  test('paramètres rangés par groupe', () {
    final g = grouperParametres(const [
      ParametreDetail(cle: 'taux_impot_salaire', libelle: 'Impôt', unite: 'ratio', defaut: 0),
      ParametreDetail(cle: 'delai_palpation', libelle: 'Palpation', unite: 'jours', defaut: 12),
      ParametreDetail(cle: 'nouveau', libelle: 'Nouveau', unite: 'jours', defaut: 1),
      ParametreDetail(cle: 'age_sevrage', libelle: 'Sevrage', unite: 'jours', defaut: 30),
    ]);
    expect(g.map((e) => e.$1), ['Reproduction', 'Portées et croissance', 'Paie', 'Autres']);
    expect(g.last.$2.single.cle, 'nouveau');
  });

  test('code de race', () {
    expect(codeRace('Locale de Tori'), 'LOCALE-DE-TORI');
    expect(codeRace('  Néo-Zélandais × Californien '), 'NEO-ZELANDAIS-CALIFORNIEN');
    expect(codeRace('!!'), '');
  });

  test('menu : toutes les rubriques sont disponibles', () {
    expect(rubriques.every((r) => r.disponible), isTrue);
    expect(rubriqueDe('/parametres')?.roles, ['proprietaire', 'administrateur']);
  });
}
