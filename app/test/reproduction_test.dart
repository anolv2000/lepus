// LEPUS 2 — Tests des règles de reproduction (sans serveur).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lepus/app/menu.dart';
import 'package:lepus/data/reproduction.dart';

SaillieVue saillie(String id, String issue, DateTime date,
        {DateTime? palpation, DateTime? miseBas, DateTime? miseBasReelle}) =>
    SaillieVue(
      id: id, femelleId: 'f-$id', maleId: 'm', dateSaillie: date, issue: issue,
      palpationSuggeree: palpation, miseBasSuggeree: miseBas, miseBasReelle: miseBasReelle,
    );

class _Erreur {
  _Erreur(this.message);
  final String message;
}

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));
  final maintenant = DateTime(2026, 10, 21);

  test('âge lisible', () {
    expect(ageTexte(DateTime(2026, 10, 1), maintenant), '2 sem.');
    expect(ageTexte(DateTime(2026, 5, 31), maintenant), '4 mois');
    expect(ageTexte(DateTime(2025, 8, 16), maintenant), '1 an 2 mois');
    expect(ageTexte(DateTime(2024, 10, 21), maintenant), '2 ans');
  });

  test('couleur de boucle', () {
    expect(couleurDepuisHex('#F2C200'), const Color(0xFFF2C200));
    expect(couleurDepuisHex('jaune'), isNull);
    expect(couleurDepuisHex(null), isNull);
  });

  test('lecture de v_saillies', () {
    final s = SaillieVue.depuisJson({
      'saillie_id': 's1', 'femelle_id': 'f1', 'male_id': 'm1', 'date_saillie': '2026-10-01',
      'issue': 'gestante', 'date_palpation': '2026-10-13', 'resultat_palpation': 'positive',
      'date_palpation_suggeree': '2026-10-13', 'date_mise_bas_suggeree': '2026-11-01',
      'portee_id': null, 'date_mise_bas_reelle': null, 'duree_gestation_reelle': null,
    });
    expect(s.miseBasSuggeree, DateTime(2026, 11, 1));
    expect(s.resultat, 'positive');
  });

  test('lecture d\'un reproducteur avec couleur, race et statut', () {
    final a = Animal.depuisJson(
      {'id': 'a1', 'code': 'J-A016', 'sexe': 'F', 'date_naissance': '2026-01-15', 'date_naissance_estimee': false, 'robe': 'Blanc Noire'},
      couleur: {'nom': 'Jaune', 'couleur_affichage': '#F2C200'},
      race: 'Hybride',
      statut: {'statut_reproductif': 'gestante', 'lapereaux_sous_mere': 0, 'date_mise_bas_suggeree': '2026-11-01'},
    );
    expect([a.code, a.couleurNom, a.raceNom, a.statutReproductif], ['J-A016', 'Jaune', 'Hybride', 'gestante']);
    expect(a.estFemelle, isTrue);
    expect(a.couleur, const Color(0xFFF2C200));
  });

  test('regroupement : à palper, gestantes, à vérifier, mises bas récentes', () {
    final g = regrouperSaillies([
      saillie('p2', 'en_attente_palpation', DateTime(2026, 10, 12), palpation: DateTime(2026, 10, 24)),
      saillie('p1', 'en_attente_palpation', DateTime(2026, 9, 30), palpation: DateTime(2026, 10, 12)),
      saillie('g1', 'gestante', DateTime(2026, 10, 1), miseBas: DateTime(2026, 11, 1)),
      saillie('e1', 'echec', DateTime(2026, 8, 13)),
      saillie('n1', 'palpation_negative', DateTime(2026, 9, 5)),
      saillie('mb1', 'mise_bas', DateTime(2026, 9, 12), miseBasReelle: DateTime(2026, 10, 14)),
      saillie('mb-vieille', 'mise_bas', DateTime(2026, 8, 12), miseBasReelle: DateTime(2026, 9, 13)),
    ], maintenant);
    expect(g[SectionReproduction.aPalper]!.map((s) => s.id), ['p1', 'p2']);
    expect(g[SectionReproduction.gestantes]!.map((s) => s.id), ['g1']);
    expect(g[SectionReproduction.aVerifier]!.map((s) => s.id), ['e1']);
    expect(g[SectionReproduction.misesBas]!.map((s) => s.id), ['mb1']);
  });

  test('codes d\'erreur de la base et dérogation possible', () {
    final e = _Erreur('FEMELLE_TROP_JEUNE: A096 a 100 jours (minimum 150) ; un motif de dérogation est obligatoire');
    expect(codeErreur(e), 'FEMELLE_TROP_JEUNE');
    expect(codesDerogeables.contains(codeErreur(e)), isTrue);
    expect(codesDerogeables.contains(codeErreur(_Erreur('ACCES_REFUSE: votre rôle…'))), isFalse);
    expect(codeErreur(_Erreur('Erreur réseau')), isNull);
  });

  test('rubrique d\'une sous-page', () {
    expect(racineDe('/reproducteurs/abc-123'), '/reproducteurs');
    expect(rubriqueDe('/reproducteurs/abc-123')?.libelle, 'Reproducteurs');
    expect(rubriqueDe('/reproduction')?.disponible, isTrue);
    expect(dateIso(DateTime(2026, 10, 5)), '2026-10-05');
  });
}
