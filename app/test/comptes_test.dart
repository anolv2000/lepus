// LEPUS 2 — Tests des comptes et fermes (sans serveur) : lecture de « mes fermes », demandes, assistant.
import 'package:flutter_test/flutter_test.dart';
import 'package:lepus/data/comptes.dart';

void main() {
  test('mes fermes : statuts, demandes, administrateur LEPUS', () {
    final c = MonCompte.depuisJson({
      'fermes': [
        {'id': 'f1', 'nom': 'Ferme Bénin Lapin', 'localite': 'Tori-Bossito', 'role': 'proprietaire', 'statut': 'active', 'organisation_id': 'o1'},
        {'id': 'f2', 'nom': 'Ferme Sud', 'localite': null, 'role': 'proprietaire', 'statut': 'en_attente', 'organisation_id': 'o2'},
        {'id': 'f3', 'nom': 'Doublon', 'role': 'proprietaire', 'statut': 'refusee', 'organisation_id': 'o3', 'motif_refus': 'Doublon'},
      ],
      'demandes': [
        {'id': 'd1', 'ferme_nom': 'Ferme Houngbo', 'ferme_localite': 'Allada', 'role_demande': 'animalier', 'statut': 'en_attente',
         'cree_le': '2026-10-22T10:00:00Z'},
      ],
      'admin_lepus': true,
    });
    expect(c.fermes.where((f) => f.active).map((f) => f.ferme.nom), ['Ferme Bénin Lapin']);
    expect(c.fermes[0].ferme.libelleRole, 'Propriétaire');
    expect(c.fermes[2].motifRefus, 'Doublon');
    expect(c.demandes.single.role, 'animalier');
    expect(c.adminLepus, isTrue);
  });

  test('compte sans rien', () {
    final c = MonCompte.depuisJson({'fermes': [], 'demandes': [], 'admin_lepus': false});
    expect(c.fermes, isEmpty);
    expect(c.demandes, isEmpty);
    expect(c.adminLepus, isFalse);
  });

  test('inscription : propriétaire et administrateur ne se demandent pas', () {
    expect(rolesDemandables, isNot(contains('proprietaire')));
    expect(rolesDemandables, isNot(contains('administrateur')));
    for (final r in rolesDemandables) {
      expect(aidesRoles[r], isNotNull, reason: r);
    }
  });

  test('ferme proposée : libellé avec localité', () {
    expect(const FermeInscription(id: 'x', nom: 'Ferme A', localite: 'Allada').libelle, 'Ferme A · Allada');
    expect(const FermeInscription(id: 'x', nom: 'Ferme A').libelle, 'Ferme A');
  });

  test('assistant : bâtiment et couleur envoyés à la base', () {
    final b = BatimentDemarrage(nom: ' Maternité ', type: 'maternite', cages: 10, prefixe: 'm', usage: 'maternite', capacite: 1);
    expect(b.versJson(), {'nom': 'Maternité', 'type': 'maternite', 'cages': 10, 'prefixe': 'm', 'usage': 'maternite', 'capacite': 1});
    final c = CouleurDemarrage(nom: 'Bleu', hex: '#1E5AA8', raceId: 'r1');
    expect(c.versJson(), {'nom': 'Bleu', 'couleur_affichage': '#1E5AA8', 'race_id': 'r1'});
  });

  test('demande reçue : nom complet et e-mail non confirmé', () {
    final d = DemandeRecue.depuisJson({
      'id': 'd1', 'nom': 'Agossou', 'prenom': 'Koffi', 'email': 'koffi@exemple.bj', 'role_demande': 'agent_sante',
      'cree_le': '2026-10-22T10:00:00Z', 'email_confirme': false,
    });
    expect(d.nomComplet, 'Koffi Agossou');
    expect(d.emailConfirme, isFalse);
  });
}
