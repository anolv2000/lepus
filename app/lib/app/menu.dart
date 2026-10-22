import 'package:flutter/material.dart';

/// Une rubrique du menu principal.
class Rubrique {
  const Rubrique({
    required this.route,
    required this.libelle,
    required this.icone,
    required this.section,
    this.roles,
    this.etape,
    this.contenu = const [],
    this.libelleCourt,
  });

  final String route;
  final String libelle;
  final IconData icone;
  final String section;

  /// Rôles qui voient la rubrique (null = tous les membres). Reprend les droits de la base.
  final List<String>? roles;

  /// Étape de la phase 3 où l'écran arrive (null = déjà disponible).
  final int? etape;

  /// Ce que contiendra l'écran (affiché tant qu'il n'est pas construit).
  final List<String> contenu;

  /// Libellé des tuiles du Menu (court, sur deux lignes au plus).
  final String? libelleCourt;

  String get court => libelleCourt ?? libelle;

  bool get disponible => etape == null;
}

const _finances = ['proprietaire', 'administrateur', 'responsable_elevage', 'comptable'];

const rubriques = <Rubrique>[
  Rubrique(route: '/accueil', libelle: 'Aujourd\'hui', icone: Icons.calendar_today_outlined, section: 'Terrain'),
  Rubrique(route: '/alertes', libelle: 'Alertes', icone: Icons.notifications_outlined, section: 'Terrain'),
  Rubrique(
    route: '/reproducteurs', libelle: 'Reproducteurs', icone: Icons.pets_outlined, section: 'Terrain',
    contenu: ['Liste des mâles et femelles par couleur de boucle', 'Fiche : statut reproductif, saillies, portées, pesées',
              'Achat ou sélection d\'un reproducteur'],
  ),
  Rubrique(
    route: '/reproduction', libelle: 'Reproduction', icone: Icons.favorite_border, section: 'Terrain',
    contenu: ['Saillie (date de palpation proposée)', 'Palpation : positive, négative, douteuse',
              'Mise bas : création de la portée et de ses pesées'],
  ),
  Rubrique(
    route: '/portees', libelle: 'Portées', icone: Icons.child_friendly_outlined, section: 'Terrain',
    contenu: ['Contrôle et pesée hebdomadaire', 'Adoption entre mères', 'Sevrage vers un lot', 'Mortalité'],
  ),
  Rubrique(
    route: '/lots', libelle: 'Lots d\'engraissement', libelleCourt: 'Engraissement', icone: Icons.groups_outlined, section: 'Terrain',
    contenu: ['Effectif et mortalité de chaque lot', 'Pesées, transferts', 'Sélection de futurs reproducteurs'],
  ),
  Rubrique(
    route: '/aliments', libelle: 'Aliments servis', libelleCourt: 'Aliments', icone: Icons.grass_outlined, section: 'Terrain',
    contenu: ['Granulés servis matin et soir', 'Stock restant des aliments', 'Historique des 30 derniers jours'],
  ),
  Rubrique(
    route: '/sante', libelle: 'Santé', icone: Icons.medical_services_outlined, section: 'Terrain',
    contenu: ['Soins, vaccins, traitements', 'Délais d\'attente', 'Rappels', 'Investigations de mortalité'],
  ),
  Rubrique(
    route: '/stock', libelle: 'Stock', icone: Icons.inventory_2_outlined, section: 'Terrain',
    contenu: ['Rations du jour (granulés)', 'Entrées, inventaire, pertes', 'Péremptions des médicaments'],
  ),
  Rubrique(
    route: '/ventes', libelle: 'Ventes', icone: Icons.point_of_sale_outlined, section: 'Gestion', roles: _finances,
    contenu: ['Vente de lapins, reproducteurs, fumier…', 'Encaissements', 'Clients'],
  ),
  Rubrique(
    route: '/depenses', libelle: 'Dépenses', icone: Icons.receipt_long_outlined, section: 'Gestion', roles: _finances,
    contenu: ['Saisie d\'une dépense (entrée en stock automatique)', 'Fournisseurs', 'Totaux par catégorie'],
  ),
  Rubrique(
    route: '/paie', libelle: 'Paie', icone: Icons.payments_outlined, section: 'Gestion',
    roles: ['proprietaire', 'comptable'],
    contenu: ['Bulletins : calcul, validation, paiement', 'Avances', 'Bulletin PDF'],
  ),
  Rubrique(
    route: '/personnel', libelle: 'Personnel', icone: Icons.badge_outlined, section: 'Gestion',
    roles: ['proprietaire', 'administrateur', 'comptable'],
    contenu: ['Fiches du personnel', 'Membres de la ferme et leurs rôles', 'Invitation par e-mail'],
  ),
  Rubrique(
    route: '/graphiques', libelle: 'Graphiques', icone: Icons.show_chart, section: 'Gestion',
    contenu: ['Évolution de l\'effectif', 'Mortalité par groupe et taux', 'Naissances, sevrages, aliments', 'Ventes et charges'],
  ),
  Rubrique(
    route: '/rapports', libelle: 'Rapports et exports', libelleCourt: 'Rapports', icone: Icons.insights_outlined, section: 'Gestion',
    contenu: ['Tableau de bord : effectifs, mortalité, croissance', 'Coûts et marges', 'Exports Excel (CSV)'],
  ),
  Rubrique(
    route: '/parametres', libelle: 'Paramètres de la ferme', libelleCourt: 'Paramètres', icone: Icons.settings_outlined, section: 'Administration',
    roles: ['proprietaire', 'administrateur'],
    contenu: ['Couleurs de boucle et races', 'Délais (palpation, sevrage…) et seuils d\'alerte', 'Bâtiments et cages'],
  ),
];

/// Rubriques visibles pour un rôle, dans l'ordre du menu.
List<Rubrique> rubriquesPour(String role) =>
    rubriques.where((r) => r.roles == null || r.roles!.contains(role)).toList();

/// Rubrique d'un chemin, y compris ses sous-pages (`/reproducteurs/<id>` → Reproducteurs).
Rubrique? rubriqueDe(String chemin) {
  final racine = racineDe(chemin);
  for (final r in rubriques) {
    if (r.route == racine) return r;
  }
  return null;
}

String racineDe(String chemin) {
  final segments = chemin.split('/').where((s) => s.isNotEmpty).toList();
  return segments.isEmpty ? '/' : '/${segments.first}';
}
