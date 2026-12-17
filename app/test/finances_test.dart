// LEPUS 2 — Tests des règles de gestion : ventes, encaissements, dépenses (sans serveur).
import 'package:flutter_test/flutter_test.dart';
import 'package:lepus/app/menu.dart';
import 'package:lepus/data/finances.dart';

VenteVue vente(String id, DateTime date, double montant, double encaisse, {String statut = 'validee', int lapins = 0}) => VenteVue(
    id: id, code: id, date: date, statut: statut, montant: montant, encaisse: encaisse,
    resteDu: statut == 'validee' ? montant - encaisse : 0, lapins: lapins);

LigneDepense ligne(String id, String depense, DateTime date, String cat, double montant, {String statut = 'payee'}) => LigneDepense(
    id: id, depenseId: depense, date: date, categorie: cat, description: id, montant: montant,
    modePaiement: 'especes', statutPaiement: statut);

void main() {
  test('montants en FCFA', () {
    expect(montantTexte(18000), '18 000 FCFA');
    expect(montantTexte(1500000), '1 500 000 FCFA');
    expect(montantTexte(950), '950 FCFA');
    expect(lireMontant('18 000'), 18000);
    expect(lireMontant('18.000'), 18000);
    expect(lireMontant(''), isNull);
  });

  test('montant d\'une ligne de vente : par tête ou au kg', () {
    expect(montantLigne(quantite: 3, prix: 5000), 15000);
    expect(montantLigne(quantite: 3, prix: 2000, poidsKg: 7.5, parKg: true), 15000);
    expect(montantLigne(quantite: 3, prix: 2000, parKg: true), isNull);
    expect(montantLigne(quantite: null, prix: 5000), isNull);
  });

  test('ligne de vente envoyée à la base', () {
    final l = LigneVenteSaisie(type: 'lapin_vif', sourceType: 'lot', sourceId: 'l1', quantite: 3, poidsKg: 7.5, prix: 2000, parKg: true);
    expect(l.versJson(), {
      'type_produit': 'lapin_vif', 'lot_id': 'l1', 'quantite': 3.0, 'poids_total_kg': 7.5, 'prix_unitaire': 5000.0, 'montant': 15000.0,
    });
    final f = LigneVenteSaisie(type: 'fumier', quantite: 2, prix: 1500);
    expect(f.versJson(), {'type_produit': 'fumier', 'quantite': 2.0, 'prix_unitaire': 1500.0, 'montant': 3000.0});
  });

  test('contrôle d\'une vente', () {
    expect(verifierVente([]), isNotNull);
    expect(verifierVente([LigneVenteSaisie(quantite: 2, prix: 5000)]), contains('lot'));
    expect(verifierVente([LigneVenteSaisie(sourceId: 'l1', quantite: 2.5, prix: 5000)]), contains('entier'));
    expect(verifierVente([LigneVenteSaisie(sourceType: 'animal', sourceId: 'a1', quantite: 2, prix: 5000)]), contains('1'));
    expect(verifierVente([LigneVenteSaisie(sourceId: 'l1', quantite: 2, prix: 2000, parKg: true)]), contains('poids'));
    expect(verifierVente([LigneVenteSaisie(sourceId: 'l1', quantite: 2)]), contains('prix'));
    expect(verifierVente([LigneVenteSaisie(sourceId: 'l1', quantite: 2, prix: 5000), LigneVenteSaisie(type: 'fumier', quantite: 1, prix: 1000)]), isNull);
  });

  test('lapins abattus : au nombre ou au poids', () {
    final auPoids = LigneVenteSaisie(type: 'lapin_abattu', quantite: 4, poidsKg: 3.5, prix: 3000, parKg: true);
    expect(auPoids.versJson(), {'type_produit': 'lapin_abattu', 'poids_total_kg': 3.5, 'prix_unitaire': 3000.0, 'prix_au_kg': true, 'montant': 10500.0});
    final auNombre = LigneVenteSaisie(type: 'lapin_abattu', quantite: 3, prix: 4000);
    expect(auNombre.versJson(), {'type_produit': 'lapin_abattu', 'quantite': 3.0, 'prix_unitaire': 4000.0, 'prix_au_kg': false, 'montant': 12000.0});
    expect(verifierVente([auPoids]), isNull);
    expect(verifierVente([auNombre]), isNull);
    expect(verifierVente([LigneVenteSaisie(type: 'lapin_abattu', prix: 3000, parKg: true)]), contains('poids'));
    expect(verifierVente([LigneVenteSaisie(type: 'lapin_abattu', prix: 3000)]), contains('nombre'));
    expect(verifierVente([LigneVenteSaisie(type: 'lapin_abattu', quantite: 2.5, prix: 3000)]), contains('entier'));
  });

  test('résumé des ventes du mois', () {
    final oct = DateTime(2026, 10);
    final r = resumeVentes([
      vente('a', DateTime(2026, 10, 3), 18000, 10000, lapins: 3),
      vente('b', DateTime(2026, 10, 20), 15000, 15000, lapins: 2),
      vente('c', DateTime(2026, 10, 21), 9000, 0, statut: 'annulee', lapins: 2),
      vente('d', DateTime(2026, 9, 28), 6000, 1000, lapins: 1),
    ], [
      Encaissement(id: 'e1', date: DateTime(2026, 10, 3), categorie: 'vente', montant: 10000, mode: 'especes', venteId: 'a'),
      Encaissement(id: 'e2', date: DateTime(2026, 10, 20), categorie: 'vente', montant: 15000, mode: 'especes', venteId: 'b'),
      Encaissement(id: 'e3', date: DateTime(2026, 10, 5), categorie: 'subvention', montant: 50000, mode: 'virement'),
      Encaissement(id: 'e4', date: DateTime(2026, 9, 28), categorie: 'vente', montant: 1000, mode: 'especes', venteId: 'd'),
    ], oct);
    expect([r.vendu, r.encaisse, r.aEncaisser, r.lapins], [33000, 75000, 13000, 5]);
  });

  test('dépenses : regroupement par facture et total par catégorie', () {
    final lignes = [
      ligne('Abreuvoirs', 'd1', DateTime(2026, 10, 5), 'materiel', 15000, statut: 'a_payer'),
      ligne('Livraison', 'd1', DateTime(2026, 10, 5), 'transport', 2000, statut: 'a_payer'),
      ligne('Taxi', 'd2', DateTime(2026, 10, 12), 'transport', 3000),
      ligne('Ancien', 'd3', DateTime(2026, 9, 30), 'materiel', 99000),
    ];
    final d = grouperDepenses(lignes);
    expect(d.map((x) => x.id), ['d2', 'd1', 'd3']);
    expect(d[1].total, 17000);
    expect(d[1].aPayer, isTrue);
    expect(totalParCategorie(lignes, DateTime(2026, 10)).map((e) => '${e.key}=${e.value}'), ['materiel=15000.0', 'transport=5000.0']);
  });

  test('contrôle d\'une dépense et ligne envoyée', () {
    expect(verifierDepense([LigneDepenseSaisie(categorie: 'personnel', description: 'x', montant: 1)]), contains('paie'));
    expect(verifierDepense([LigneDepenseSaisie(categorie: 'transport', montant: 1000)]), contains('Décrivez'));
    expect(verifierDepense([LigneDepenseSaisie(categorie: 'transport', description: 'Taxi')]), contains('montant'));
    final l = LigneDepenseSaisie(categorie: 'materiel', description: ' Abreuvoirs ', montant: 15000, quantite: 10, unite: 'pièce');
    expect(verifierDepense([l]), isNull);
    expect(l.versJson(), {
      'categorie_code': 'materiel', 'description': 'Abreuvoirs', 'montant': 15000.0, 'quantite': 10.0, 'unite': 'pièce', 'prix_unitaire': 1500.0,
    });
  });

  test('droits et menu', () {
    expect(peutVendre('responsable_elevage'), isTrue);
    expect(peutVendre('animalier'), isFalse);
    expect(peutAnnulerVente('responsable_elevage'), isFalse);
    expect(peutAnnulerVente('comptable'), isTrue);
    expect(rubriqueDe('/ventes')?.disponible, isTrue);
    expect(rubriqueDe('/depenses')?.disponible, isTrue);
    expect(rubriqueDe('/parametres')?.disponible, isTrue);
  });
}
