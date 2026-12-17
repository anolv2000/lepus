// Abattage des lots d'engraissement et congélateur (carcasses en stock).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app/session.dart';

// ---------------------------------------------------------------------
// Modèles
// ---------------------------------------------------------------------

/// Abattage (v_abattages) : rendement et carcasses restantes au congélateur.
class AbattageVue {
  const AbattageVue({
    required this.id,
    required this.code,
    required this.date,
    required this.lotCode,
    required this.nombre,
    required this.dateLimite,
    required this.enStock,
    required this.poidsEnStockKg,
    required this.vendues,
    required this.perdues,
    this.poidsCarcassesKg,
    this.poidsVifKg,
    this.rendement,
    this.cout,
  });

  final String id;
  final String code;
  final DateTime date;
  final String lotCode;
  final int nombre;
  final double? poidsCarcassesKg; // null : abattage compté sans poids, rien au congélateur
  final double? poidsVifKg;
  final double? rendement; // 0,52 = 52 %
  final DateTime dateLimite;
  final double? cout;
  final int enStock;
  final double poidsEnStockKg;
  final int vendues;
  final int perdues;

  double? get poidsMoyenKg => poidsCarcassesKg == null ? null : poidsCarcassesKg! / nombre;

  /// Abattage compté sans poids : les lapins ont quitté le lot, aucune carcasse au congélateur.
  bool get sansCongelateur => poidsCarcassesKg == null;

  /// Annulable tant qu'aucune carcasse n'est sortie du congélateur.
  bool get annulable => vendues == 0 && perdues == 0;

  factory AbattageVue.depuisJson(Map<String, dynamic> j) => AbattageVue(
        id: j['abattage_id'] as String,
        code: j['code'] as String,
        date: DateTime.parse(j['date_abattage'] as String),
        lotCode: j['lot_code'] as String,
        nombre: (j['nombre'] as num).toInt(),
        poidsVifKg: (j['poids_vif_kg'] as num?)?.toDouble(),
        poidsCarcassesKg: (j['poids_carcasses_kg'] as num?)?.toDouble(),
        rendement: (j['rendement'] as num?)?.toDouble(),
        dateLimite: DateTime.parse(j['date_limite'] as String),
        cout: (j['cout'] as num?)?.toDouble(),
        enStock: (j['en_stock'] as num).toInt(),
        poidsEnStockKg: (j['poids_en_stock_kg'] as num).toDouble(),
        vendues: (j['vendues'] as num).toInt(),
        perdues: (j['perdues'] as num).toInt(),
      );
}

/// Carcasse au congélateur (v_carcasses_stock), dans l'ordre de sortie.
class CarcasseStock {
  const CarcasseStock({required this.id, required this.numero, required this.poidsKg, required this.dateLimite, required this.abattageCode});

  final String id;
  final String numero;
  final double poidsKg;
  final DateTime dateLimite;
  final String abattageCode;

  factory CarcasseStock.depuisJson(Map<String, dynamic> j) => CarcasseStock(
        id: j['carcasse_id'] as String,
        numero: j['numero'] as String,
        poidsKg: (j['poids_kg'] as num).toDouble(),
        dateLimite: DateTime.parse(j['date_limite'] as String),
        abattageCode: j['abattage_code'] as String,
      );
}

// ---------------------------------------------------------------------
// Aides pures (testées)
// ---------------------------------------------------------------------

/// Lot prêt pour l'abattage : poids moyen de la dernière pesée au moins égal au seuil.
bool lotPretAbattage(double? poidsMoyenKg, double seuilKg) => poidsMoyenKg != null && poidsMoyenKg >= seuilKg;

/// « 1,3 ; 1,25 ; 1.4 » → [1.3, 1.25, 1.4] ; null si un poids est illisible ou nul.
List<double>? lirePoidsCarcasses(String texte) {
  final morceaux = texte.split(RegExp(r'[;\s/]+')).map((m) => m.trim().replaceAll(RegExp(r',+$'), '')).where((m) => m.isNotEmpty);
  final poids = <double>[];
  for (final m in morceaux) {
    final p = double.tryParse(m.replaceAll(',', '.'));
    if (p == null || p <= 0) return null;
    poids.add(p);
  }
  return poids;
}

/// Carcasses vendables à une date (non périmées), dans l'ordre de sortie.
List<CarcasseStock> carcassesVendables(Iterable<CarcasseStock> stock, DateTime date) {
  final jour = DateTime(date.year, date.month, date.day);
  return stock.where((c) => !c.dateLimite.isBefore(jour)).toList()
    ..sort((a, b) {
      final d = a.dateLimite.compareTo(b.dateLimite);
      return d != 0 ? d : a.numero.compareTo(b.numero);
    });
}

/// Poids des [nombre] premières carcasses vendables (celles qui sortiront) ; null si le stock ne suffit pas.
double? poidsPremieresCarcasses(List<CarcasseStock> vendables, int nombre) {
  if (nombre <= 0 || nombre > vendables.length) return null;
  final total = vendables.take(nombre).fold<double>(0, (s, c) => s + c.poidsKg);
  return (total * 1000).roundToDouble() / 1000;
}

/// « 52 % » (rendement carcasse / poids vif).
String rendementTexte(double r) => '${(r * 100).toStringAsFixed(0)} %';

// ---------------------------------------------------------------------
// Droits (groupes de rôles de la base)
// ---------------------------------------------------------------------

const _elevageSaisie = {'proprietaire', 'administrateur', 'responsable_elevage', 'animalier'};
const _elevageValidation = {'proprietaire', 'administrateur', 'responsable_elevage'};
const _stock = {'proprietaire', 'administrateur', 'responsable_elevage', 'animalier', 'agent_sante'};

bool peutAbattre(String role) => _elevageSaisie.contains(role);
bool peutDerogerAbattage(String role) => _elevageValidation.contains(role); // délai d'attente
bool peutAnnulerAbattage(String role) => _elevageValidation.contains(role);
bool peutPerteCarcasses(String role) => _stock.contains(role);

// ---------------------------------------------------------------------
// Lectures
// ---------------------------------------------------------------------

final abattagesProvider = FutureProvider.family<List<AbattageVue>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('v_abattages')
      .select('abattage_id, code, date_abattage, lot_code, nombre, poids_vif_kg, poids_carcasses_kg, rendement, '
          'date_limite, cout, en_stock, poids_en_stock_kg, vendues, perdues')
      .eq('ferme_id', fermeId)
      .order('date_abattage', ascending: false)
      .limit(500);
  return lignes.map(AbattageVue.depuisJson).toList();
});

final carcassesStockProvider = FutureProvider.family<List<CarcasseStock>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('v_carcasses_stock')
      .select('carcasse_id, numero, poids_kg, date_limite, abattage_code')
      .eq('ferme_id', fermeId)
      .order('date_limite')
      .order('numero')
      .limit(5000);
  return lignes.map(CarcasseStock.depuisJson).toList();
});

void rafraichirCongelateur(WidgetRef ref, String fermeId) {
  ref.invalidate(abattagesProvider(fermeId));
  ref.invalidate(carcassesStockProvider(fermeId));
}

// ---------------------------------------------------------------------
// Saisies
// ---------------------------------------------------------------------

Future<Map<String, dynamic>> enregistrerAbattage(
  SupabaseClient c, {
  required String operationId,
  required String fermeId,
  required String lotId,
  required DateTime date,
  required int nombre,
  double? poidsVifKg,
  double? poidsCarcassesKg,
  List<double>? poidsCarcasses,
  DateTime? dateLimite,
  double? cout,
  String? modePaiement,
  String? motifDerogation,
  String? observations,
}) async {
  final res = await c.rpc('rpc_enregistrer_abattage', params: {
    'p_operation_id': operationId,
    'p_ferme_id': fermeId,
    'p_abattage': {
      'lot_id': lotId,
      'date_abattage': _iso(date),
      'nombre': nombre,
      'poids_vif_kg': ?poidsVifKg,
      if (poidsCarcasses != null && poidsCarcasses.isNotEmpty) 'poids_carcasses': poidsCarcasses else 'poids_carcasses_kg': poidsCarcassesKg,
      if (dateLimite != null) 'date_limite': _iso(dateLimite),
      'cout': ?cout,
      'mode_paiement_code': ?modePaiement,
      'motif_derogation': ?motifDerogation,
      'observations': ?observations,
    },
  });
  return Map<String, dynamic>.from(res as Map);
}

Future<Map<String, dynamic>> perteCarcasses(SupabaseClient c,
    {required String operationId, required String abattageId, required int nombre, required String motif}) async {
  final res = await c.rpc('rpc_perte_carcasses', params: {
    'p_operation_id': operationId,
    'p_abattage_id': abattageId,
    'p_nombre': nombre,
    'p_motif': motif,
  });
  return Map<String, dynamic>.from(res as Map);
}

Future<void> annulerAbattage(SupabaseClient c, {required String operationId, required String abattageId, required String motif}) async {
  await c.rpc('rpc_annuler_abattage', params: {'p_operation_id': operationId, 'p_abattage_id': abattageId, 'p_motif': motif});
}

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
