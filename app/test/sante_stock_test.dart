// LEPUS 2 — Tests des règles de santé et de stock (sans serveur).
import 'package:flutter_test/flutter_test.dart';
import 'package:lepus/app/menu.dart';
import 'package:lepus/data/modeles.dart';
import 'package:lepus/data/sante_stock.dart';

Produit granules({double quantite = 46, bool sousSeuil = true}) => Produit(
    id: 'g', nom: 'Granulés reproducteurs', categorie: 'aliment', uniteStock: 'kg',
    uniteAchat: 'sac', facteurAchat: 25, seuilMin: 50, quantite: quantite, sousSeuil: sousSeuil);

Intervention soin(String id,
        {String? lotId, String? porteeId, DateTime? fin, DateTime? rappel, bool fait = false}) =>
    Intervention(
        id: id, date: DateTime(2026, 10, 1), typeCode: 'vaccin', nbSujets: 1, intervenantId: 'x',
        lotId: lotId, porteeId: porteeId, finDelaiAttente: fin, dateRappel: rappel, rappelFait: fait);

void main() {
  test('quantités lisibles et accordées', () {
    expect(nombreTexte(46), '46');
    expect(nombreTexte(2.5), '2,5');
    expect(nombreTexte(1.126), '1,13');
    expect(quantiteTexte(1, 'dose'), '1 dose');
    expect(quantiteTexte(10, 'dose'), '10 doses');
    expect(quantiteTexte(0.5, 'L'), '0,5 L');
    expect(stockTexte(granules()), '46 kg (1,84 sac)');
    expect(stockTexte(granules(quantite: 50)), '50 kg (2 sacs)');
    expect(stockTexte(granules(quantite: 0)), '0 kg');
  });

  test('état du stock et ordre d\'affichage', () {
    final vaccin = Produit(id: 'v', nom: 'Vaccin', categorie: 'vaccin', uniteStock: 'dose', quantite: 0, sousSeuil: true);
    final vit = Produit(id: 'c', nom: 'Complexe vitaminé', categorie: 'vitamine', uniteStock: 'L', quantite: 3);
    expect(etatStock(vaccin), EtatStock.rupture);
    expect(etatStock(granules()), EtatStock.bas);
    expect(etatStock(vit), EtatStock.ok);
    expect(trierProduits([vit, granules(), vaccin]).map((p) => p.id), ['v', 'g', 'c']);
  });

  test('achat : catégorie de dépense et conversion en unité de stock', () {
    expect(categorieDepense('aliment'), 'aliments');
    expect(categorieDepense('vaccin'), 'sante');
    expect(categorieDepense('desinfectant'), 'sante');
    expect(categorieDepense('materiel'), 'materiel');
    expect(enUniteStock(granules(), 2, 'sac'), 50);
    expect(enUniteStock(granules(), 12, 'kg'), 12);
  });

  test('lot de fabrication à utiliser : non périmé, qui périme le premier', () {
    final jour = DateTime(2026, 10, 21);
    final lots = [
      LotFabrication(id: 'perime', produitId: 'v', numero: 'A', peremption: DateTime(2026, 10, 20), quantite: 5),
      LotFabrication(id: 'vide', produitId: 'v', numero: 'B', peremption: DateTime(2026, 10, 25), quantite: 0),
      LotFabrication(id: 'tard', produitId: 'v', numero: 'C', peremption: DateTime(2027, 3, 1), quantite: 5),
      LotFabrication(id: 'bientot', produitId: 'v', numero: 'D', peremption: DateTime(2026, 10, 21), quantite: 2),
    ];
    expect(lotAUtiliser(lots, jour)?.id, 'bientot');
    expect(lotAUtiliser(lots.take(2), jour), isNull);
  });

  test('rappels à faire et délais d\'attente en cours', () {
    final jour = DateTime(2026, 10, 21);
    final soins = [
      soin('r-tard', rappel: DateTime(2026, 11, 1)),
      soin('r-urgent', rappel: DateTime(2026, 10, 19)),
      soin('r-fait', rappel: DateTime(2026, 10, 10), fait: true),
      soin('d-lot-1', lotId: 'l1', fin: DateTime(2026, 10, 25)),
      soin('d-lot-2', lotId: 'l1', fin: DateTime(2026, 10, 28)),
      soin('d-fini', porteeId: 'p1', fin: DateTime(2026, 10, 20)),
      soin('d-portee', porteeId: 'p2', fin: DateTime(2026, 10, 21)),
    ];
    expect(rappelsAFaire(soins).map((s) => s.id), ['r-urgent', 'r-tard']);
    expect(delaisEnCours(soins, jour).map((s) => s.id), ['d-portee', 'd-lot-2']);
    expect(joursAvant(DateTime(2026, 10, 28), jour), 7);
    expect(joursAvant(DateTime(2026, 10, 19), jour), -2);
  });

  test('droits par rôle (comme la base)', () {
    expect(peutSoigner('animalier'), isTrue);
    expect(peutSoigner('comptable'), isFalse);
    expect(peutFaireInventaire('animalier'), isFalse);
    expect(peutFaireInventaire('responsable_elevage'), isTrue);
    expect(peutInvestiguer('agent_sante'), isTrue);
    expect(peutInvestiguer('animalier'), isFalse);
    expect(peutAcheter('comptable'), isTrue);
    expect(peutAcheter('agent_sante'), isFalse);
  });

  test('lecture d\'un soin et de son sujet', () {
    final s = Intervention.depuisJson({
      'id': 's1', 'date_intervention': '2026-10-01', 'type_code': 'curatif', 'nb_sujets': 6,
      'intervenant_id': 'i1', 'lot_id': 'l1', 'produit_id': null, 'quantite_produit': null,
      'fin_delai_attente': '2026-10-08', 'date_rappel': null, 'rappel_fait': false,
    });
    expect([s.sujetType, s.sujetId, s.nbSujets, s.rappelAFaire], ['lot', 'l1', 6, false]);
    expect(s.finDelaiAttente, DateTime(2026, 10, 8));
  });

  test('alerte : sujet lu (pour ouvrir une investigation)', () {
    final a = Alerte.depuisJson({
      'id': 'a1', 'type': 'mortalite_anormale', 'gravite': 'critique', 'message': 'm', 'statut': 'active',
      'cree_le': '2026-10-21T08:00:00Z', 'objet_type': 'lot', 'objet_id': 'l1',
    });
    expect([a.objetType, a.objetId], ['lot', 'l1']);
  });

  group('Aliments servis', () {
    Distribution servi(String id, DateTime date, String moment, double kg, {String produit = 'g', DateTime? cree, String? par}) =>
        Distribution(id: id, date: date, produitId: produit, quantite: kg, moment: moment,
            creeLe: cree ?? date.add(Duration(hours: moment == 'soir' ? 17 : 7)), creePar: par);

    test('regroupement par jour : récent d\'abord, matin avant soir, total par aliment', () {
      final jours = grouperParJour([
        servi('s20', DateTime(2026, 10, 20), 'soir', 6),
        servi('m21', DateTime(2026, 10, 21), 'matin', 12),
        servi('s21', DateTime(2026, 10, 21), 'soir', 6),
        servi('e21', DateTime(2026, 10, 21), 'matin', 7, produit: 'e', cree: DateTime(2026, 10, 21, 8)),
        servi('m20', DateTime(2026, 10, 20), 'matin', 12),
      ]);
      expect(jours.map((j) => j.jour), [DateTime(2026, 10, 21), DateTime(2026, 10, 20)]);
      expect(jours.first.distributions.map((d) => d.id), ['m21', 'e21', 's21']);
      expect(jours.first.totalParProduit, {'g': 18.0, 'e': 7.0});
      expect(jours.last.distributions.map((d) => d.id), ['m20', 's20']);
    });

    test('annulation : responsable toujours, auteur pendant 24 h seulement', () {
      final maintenant = DateTime(2026, 10, 21, 14);
      final recent = servi('a', DateTime(2026, 10, 21), 'matin', 12, cree: DateTime(2026, 10, 21, 7), par: 'u1');
      final ancien = servi('b', DateTime(2026, 10, 19), 'matin', 12, cree: DateTime(2026, 10, 19, 7), par: 'u1');
      expect(peutAnnulerDistribution(recent, 'animalier', 'u1', maintenant), isTrue);
      expect(peutAnnulerDistribution(recent, 'animalier', 'u2', maintenant), isFalse);
      expect(peutAnnulerDistribution(ancien, 'animalier', 'u1', maintenant), isFalse);
      expect(peutAnnulerDistribution(ancien, 'responsable_elevage', 'u9', maintenant), isTrue);
    });
  });

  test('santé et stock disponibles dans le menu', () {
    expect(rubriqueDe('/aliments')?.disponible, isTrue);
    expect(rubriqueDe('/sante')?.disponible, isTrue);
    expect(rubriqueDe('/stock')?.disponible, isTrue);
    expect(rubriqueDe('/parametres')?.disponible, isFalse);
  });
}
