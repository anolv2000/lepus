// Rapports : tableau de bord d'une période (calculé par la base) et exports CSV.
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app/session.dart';
import 'reproduction.dart';

// ---------------------------------------------------------------------
// Périodes
// ---------------------------------------------------------------------

enum Periode { mois, moisPrecedent, trimestre, annee }

const libellesPeriodes = {
  Periode.mois: 'Ce mois',
  Periode.moisPrecedent: 'Mois dernier',
  Periode.trimestre: '3 derniers mois',
  Periode.annee: 'Cette année',
};

/// Bornes d'une période (inclusives) par rapport à [jour].
(DateTime, DateTime) bornes(Periode p, DateTime jour) => switch (p) {
      Periode.mois => (DateTime(jour.year, jour.month), DateTime(jour.year, jour.month + 1, 0)),
      Periode.moisPrecedent => (DateTime(jour.year, jour.month - 1), DateTime(jour.year, jour.month, 0)),
      Periode.trimestre => (DateTime(jour.year, jour.month - 2), DateTime(jour.year, jour.month + 1, 0)),
      Periode.annee => (DateTime(jour.year), DateTime(jour.year, 12, 31)),
    };

// ---------------------------------------------------------------------
// Tableau de bord
// ---------------------------------------------------------------------

/// Ligne d'une répartition (cause de mortalité, catégorie de dépense, aliment).
class Part {
  const Part(this.libelle, this.valeur, {this.unite});
  final String libelle;
  final double valeur;
  final String? unite;
}

class Mois {
  const Mois(this.mois, this.ventes, this.depenses);
  final DateTime mois;
  final double ventes;
  final double depenses;
}

/// Réponse de rpc_tableau_de_bord, lue avec des valeurs par défaut sûres.
class TableauDeBord {
  TableauDeBord(this.brut);
  final Map<String, dynamic> brut;

  Map<String, dynamic> _section(String nom) => Map<String, dynamic>.from((brut[nom] as Map?) ?? const {});
  static double _n(Object? v) => (v as num?)?.toDouble() ?? 0;
  static double? _nn(Object? v) => (v as num?)?.toDouble();

  Map<String, dynamic> get effectifs => _section('effectifs');
  int effectif(String cle) => _n(effectifs[cle]).toInt();

  Map<String, dynamic> get reproduction => _section('reproduction');
  int repro(String cle) => _n(reproduction[cle]).toInt();
  double? get tauxPalpationPositive => _nn(reproduction['taux_palpation_positive']);
  double? get nesVivantsParPortee => _nn(reproduction['nes_vivants_par_portee']);
  double? get tauxMortinatalite => _nn(reproduction['taux_mortinatalite']);

  Map<String, dynamic> get mortalite => _section('mortalite');
  int morts(String cle) => _n(mortalite[cle]).toInt();
  List<Part> get mortsParCause => [
        for (final c in (mortalite['par_cause'] as List?) ?? const []) Part(c['libelle'] as String, _n(c['quantite'])),
      ];

  List<Part> get alimentation => [
        for (final a in (brut['alimentation'] as List?) ?? const [])
          Part(a['produit'] as String, _n(a['quantite']), unite: a['unite'] as String?),
      ];
  double get valeurAlimentation =>
      ((brut['alimentation'] as List?) ?? const []).fold<double>(0, (s, a) => s + _n((a as Map)['valeur']));

  Map<String, dynamic> get sante => _section('sante');

  /// null si le rôle ne lit pas les finances.
  Map<String, dynamic>? get finances => brut['finances'] == null ? null : _section('finances');
  double finance(String cle) => _n(finances?[cle]);
  List<Part> get depensesParCategorie => [
        for (final c in (finances?['depenses_par_categorie'] as List?) ?? const []) Part(c['libelle'] as String, _n(c['montant'])),
      ];
  List<Mois> get parMois => [
        for (final m in (finances?['par_mois'] as List?) ?? const [])
          Mois(DateTime.parse('${m['mois']}-01'), _n(m['ventes']), _n(m['depenses'])),
      ];
}

/// Pourcentage lisible : 0.125 → « 12,5 % ».
String pourcentTexte(double? ratio) =>
    ratio == null ? '—' : '${(ratio * 100).toStringAsFixed(1).replaceAll('.', ',').replaceAll(RegExp(r',0$'), '')} %';

typedef CleTableau = ({String ferme, DateTime debut, DateTime fin});

final tableauDeBordProvider = FutureProvider.family<TableauDeBord, CleTableau>((ref, cle) async {
  final r = await ref.watch(supabaseProvider).rpc('rpc_tableau_de_bord',
      params: {'p_ferme_id': cle.ferme, 'p_debut': dateIso(cle.debut), 'p_fin': dateIso(cle.fin)});
  return TableauDeBord(Map<String, dynamic>.from(r as Map));
});

// ---------------------------------------------------------------------
// Exports CSV
// ---------------------------------------------------------------------

class JeuExport {
  const JeuExport(this.code, this.libelle, {this.finances = false});
  final String code;
  final String libelle;
  final bool finances; // réservé aux rôles qui lisent les finances
}

const jeuxExport = [
  JeuExport('reproducteurs', 'Reproducteurs'),
  JeuExport('portees', 'Portées'),
  JeuExport('lots', 'Lots d\'engraissement'),
  JeuExport('mortalites', 'Mortalités'),
  JeuExport('soins', 'Soins'),
  JeuExport('stock', 'Mouvements de stock'),
  JeuExport('ventes', 'Ventes', finances: true),
  JeuExport('depenses', 'Dépenses', finances: true),
];

const _lecteursFinances = {'proprietaire', 'administrateur', 'responsable_elevage', 'comptable', 'consultation'};
bool litFinances(String role) => _lecteursFinances.contains(role);

/// Nom du fichier : « depenses-20261021-1530.csv ».
String nomFichierExport(String jeu, DateTime quand) => '$jeu-${DateFormat('yyyyMMdd-HHmm').format(quand)}.csv';

/// Produit le CSV (droits de l'utilisateur appliqués), le dépose dans le stockage privé
/// « exports/<ferme>/… » et renvoie un lien de téléchargement valable 1 heure.
Future<String> exporterCsv(SupabaseClient c, {required String fermeId, required String jeu}) async {
  final csv = await c.rpc('rpc_export_csv', params: {'p_ferme_id': fermeId, 'p_jeu': jeu}) as String;
  final chemin = '$fermeId/${nomFichierExport(jeu, DateTime.now())}';
  final stockage = c.storage.from('exports');
  await stockage.uploadBinary(chemin, utf8.encode(csv), fileOptions: const FileOptions(contentType: 'text/csv'));
  return stockage.createSignedUrl(chemin, 3600);
}
