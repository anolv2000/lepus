import 'package:flutter_test/flutter_test.dart';
import 'package:lepus/data/abattage.dart';
import 'package:lepus/data/finances.dart';

CarcasseStock carcasse(String numero, double poids, DateTime limite) =>
    CarcasseStock(id: numero, numero: numero, poidsKg: poids, dateLimite: limite, abattageCode: numero.substring(0, 11));

void main() {
  test('lot prêt pour l\'abattage : dernière pesée au seuil', () {
    expect(lotPretAbattage(2.6, 2.5), isTrue);
    expect(lotPretAbattage(2.5, 2.5), isTrue);
    expect(lotPretAbattage(2.2, 2.5), isFalse);
    expect(lotPretAbattage(null, 2.5), isFalse);
  });

  test('poids de chaque carcasse saisis à la suite', () {
    expect(lirePoidsCarcasses('1,30 ; 1,25 ; 1.4'), [1.3, 1.25, 1.4]);
    expect(lirePoidsCarcasses('1,3 1,2\n1,25'), [1.3, 1.2, 1.25]);
    expect(lirePoidsCarcasses('1,3, 1,2'), [1.3, 1.2]);
    expect(lirePoidsCarcasses('1,3 ; abc'), isNull);
    expect(lirePoidsCarcasses('0 ; 1,2'), isNull);
    expect(lirePoidsCarcasses(''), isEmpty);
  });

  test('vente : carcasses les plus proches de leur date limite d\'abord, jamais périmées', () {
    final stock = [
      carcasse('AB-2026-001-01', 1.30, DateTime(2027, 4, 1)),
      carcasse('AB-2026-002-01', 1.25, DateTime(2026, 11, 10)),
      carcasse('AB-2026-002-02', 1.20, DateTime(2026, 11, 10)),
      carcasse('AB-2026-000-01', 1.10, DateTime(2026, 10, 1)), // périmée
    ];
    final vendables = carcassesVendables(stock, DateTime(2026, 10, 24, 15));
    expect(vendables.map((c) => c.numero), ['AB-2026-002-01', 'AB-2026-002-02', 'AB-2026-001-01']);
    expect(poidsPremieresCarcasses(vendables, 2), 2.45);
    expect(poidsPremieresCarcasses(vendables, 3), 3.75);
    expect(poidsPremieresCarcasses(vendables, 4), isNull);
    expect(poidsPremieresCarcasses(vendables, 0), isNull);
  });

  test('ligne de viande : prix au kg envoyé tel quel, contrôle du stock', () {
    final l = LigneVenteSaisie(type: 'viande', quantite: 2, prix: 4000, parKg: true, poidsKg: 2.45)..disponible = 3;
    expect(l.versJson(), {'type_produit': 'viande', 'quantite': 2.0, 'prix_unitaire': 4000.0, 'prix_au_kg': true, 'montant': 9800.0});
    expect(verifierVente([l]), isNull);
    expect(verifierVente([LigneVenteSaisie(type: 'viande', quantite: 4, prix: 4000)..disponible = 3]), contains('3'));
    expect(verifierVente([LigneVenteSaisie(type: 'viande', quantite: 1.5, prix: 4000)..disponible = 3]), contains('entier'));
    final parCarcasse = LigneVenteSaisie(type: 'viande', quantite: 2, prix: 5500)..disponible = 3;
    expect(parCarcasse.montant, 11000);
    expect(verifierVente([parCarcasse]), isNull);
  });

  test('rendement', () {
    expect(rendementTexte(0.52), '52 %');
  });
}
