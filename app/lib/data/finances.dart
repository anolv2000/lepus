// Ventes, encaissements, dépenses, clients et fournisseurs : lectures et saisies.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app/session.dart';
import 'depots.dart';
import 'elevage.dart';
import 'reproduction.dart';
import '../i18n/i18n.dart';

// ---------------------------------------------------------------------
// Modèles
// ---------------------------------------------------------------------

/// Vente avec ses totaux (vue v_ventes).
class VenteVue {
  const VenteVue({
    required this.id,
    required this.code,
    required this.date,
    required this.statut,
    required this.montant,
    required this.encaisse,
    required this.resteDu,
    this.lapins = 0,
    this.clientId,
    this.clientNom,
    this.clientTelephone,
    this.motifAnnulation,
  });

  final String id;
  final String code;
  final DateTime date;
  final String statut; // brouillon, validee, annulee
  final double montant;
  final double encaisse;
  final double resteDu;
  final int lapins;
  final String? clientId;
  final String? clientNom;
  final String? clientTelephone;
  final String? motifAnnulation;

  bool get validee => statut == 'validee';
  bool get annulee => statut == 'annulee';
  bool get aEncaisser => validee && resteDu > 0;

  factory VenteVue.depuisJson(Map<String, dynamic> j) => VenteVue(
        id: j['vente_id'] as String,
        code: j['code'] as String,
        date: DateTime.parse(j['date_vente'] as String),
        statut: j['statut'] as String,
        montant: (j['montant'] as num?)?.toDouble() ?? 0,
        encaisse: (j['encaisse'] as num?)?.toDouble() ?? 0,
        resteDu: (j['reste_du'] as num?)?.toDouble() ?? 0,
        lapins: (j['lapins'] as num?)?.toInt() ?? 0,
        clientId: j['client_id'] as String?,
        clientNom: j['client_nom'] as String?,
        clientTelephone: j['client_telephone'] as String?,
        motifAnnulation: j['motif_annulation'] as String?,
      );
}

/// Ligne d'une vente (vente_lignes).
class LigneVente {
  const LigneVente({
    required this.id,
    required this.type,
    required this.quantite,
    required this.montant,
    this.lotId,
    this.porteeId,
    this.animalId,
    this.poidsKg,
    this.prixUnitaire,
  });
  final String id;
  final String type;
  final double? quantite; // null : lapins abattus vendus au poids
  final double montant;
  final String? lotId;
  final String? porteeId;
  final String? animalId;
  final double? poidsKg;
  final double? prixUnitaire;

  factory LigneVente.depuisJson(Map<String, dynamic> j) => LigneVente(
        id: j['id'] as String,
        type: j['type_produit'] as String,
        quantite: (j['quantite'] as num?)?.toDouble(),
        montant: (j['montant'] as num).toDouble(),
        lotId: j['lot_id'] as String?,
        porteeId: j['portee_id'] as String?,
        animalId: j['animal_id'] as String?,
        poidsKg: (j['poids_total_kg'] as num?)?.toDouble(),
        prixUnitaire: (j['prix_unitaire'] as num?)?.toDouble(),
      );
}

/// Encaissement (paiement d'une vente ou autre recette).
class Encaissement {
  const Encaissement({
    required this.id,
    required this.date,
    required this.categorie,
    required this.montant,
    required this.mode,
    this.venteId,
    this.reference,
  });
  final String id;
  final DateTime date;
  final String categorie; // vente, subvention, autre
  final double montant;
  final String mode;
  final String? venteId;
  final String? reference;

  factory Encaissement.depuisJson(Map<String, dynamic> j) => Encaissement(
        id: j['id'] as String,
        date: DateTime.parse(j['date_encaissement'] as String),
        categorie: j['categorie_code'] as String,
        montant: (j['montant'] as num).toDouble(),
        mode: j['mode_paiement_code'] as String,
        venteId: j['vente_id'] as String?,
        reference: j['reference'] as String?,
      );
}

/// Client ou fournisseur (tiers, partagés par l'organisation).
class Tiers {
  const Tiers({required this.id, required this.nom, this.telephone, this.client = false, this.fournisseur = false});
  final String id;
  final String nom;
  final String? telephone;
  final bool client;
  final bool fournisseur;

  factory Tiers.depuisJson(Map<String, dynamic> j) => Tiers(
        id: j['id'] as String,
        nom: j['nom'] as String,
        telephone: j['telephone'] as String?,
        client: j['est_client'] as bool? ?? false,
        fournisseur: j['est_fournisseur'] as bool? ?? false,
      );
}

/// Ligne de dépense avec son en-tête (vue v_depense_lignes).
class LigneDepense {
  const LigneDepense({
    required this.id,
    required this.depenseId,
    required this.date,
    required this.categorie,
    required this.description,
    required this.montant,
    required this.modePaiement,
    required this.statutPaiement,
    this.fournisseurNom,
    this.reference,
    this.quantite,
    this.unite,
    this.produitId,
    this.salaire = false,
  });
  final String id;
  final String depenseId;
  final DateTime date;
  final String categorie;
  final String description;
  final double montant;
  final String modePaiement;
  final String statutPaiement; // payee, a_payer
  final String? fournisseurNom;
  final String? reference;
  final double? quantite;
  final String? unite;
  final String? produitId;
  final bool salaire;

  factory LigneDepense.depuisJson(Map<String, dynamic> j) => LigneDepense(
        id: j['ligne_id'] as String,
        depenseId: j['depense_id'] as String,
        date: DateTime.parse(j['date_depense'] as String),
        categorie: j['categorie_code'] as String,
        description: j['description'] as String,
        montant: (j['montant'] as num).toDouble(),
        modePaiement: j['mode_paiement_code'] as String,
        statutPaiement: j['statut_paiement'] as String,
        fournisseurNom: j['fournisseur_nom'] as String?,
        reference: j['reference_facture'] as String?,
        quantite: (j['quantite'] as num?)?.toDouble(),
        unite: j['unite'] as String?,
        produitId: j['produit_id'] as String?,
        salaire: j['paiement_salaire_id'] != null,
      );
}

/// Une dépense (en-tête) et ses lignes.
class Depense {
  Depense(this.lignes);
  final List<LigneDepense> lignes;

  LigneDepense get _p => lignes.first;
  String get id => _p.depenseId;
  DateTime get date => _p.date;
  String? get fournisseur => _p.fournisseurNom;
  String? get reference => _p.reference;
  String get modePaiement => _p.modePaiement;
  bool get aPayer => _p.statutPaiement == 'a_payer';
  double get total => lignes.fold<double>(0, (s, l) => s + l.montant);
}

// ---------------------------------------------------------------------
// Libellés et droits
// ---------------------------------------------------------------------

const libellesTypesVente = {
  'lapin_vif': 'Lapins vivants',
  'lapin_abattu': 'Lapins abattus',
  'reproducteur': 'Reproducteur',
  'carcasse': 'Carcasses',
  'viande': 'Viande (congélateur)',
  'fumier': 'Fumier',
  'peau': 'Peaux',
  'autre': 'Autre',
};

/// Types de vente qui font sortir des lapins d'un lot, d'une portée ou d'un animal.
const typesAvecLapins = {'lapin_vif', 'reproducteur', 'carcasse'};

const _financesSaisie = {'proprietaire', 'administrateur', 'responsable_elevage', 'comptable'};
const _financesValidation = {'proprietaire', 'administrateur', 'comptable'};

bool peutVendre(String role) => _financesSaisie.contains(role); // ventes, encaissements, dépenses
bool peutAnnulerVente(String role) => _financesValidation.contains(role); // annulation, dérogation

// ---------------------------------------------------------------------
// Aides pures (testées)
// ---------------------------------------------------------------------

/// « 18 000 FCFA » (espace fine insécable entre les milliers).
String montantTexte(num v) {
  final t = v.round().abs().toString();
  final b = StringBuffer(v < 0 ? '−' : '');
  for (var i = 0; i < t.length; i++) {
    if (i > 0 && (t.length - i) % 3 == 0) b.write(' ');
    b.write(t[i]);
  }
  return '$b FCFA';
}

/// Montant saisi « 18 000 », « 18.000 » ou « 18000 » → 18000.
double? lireMontant(String texte) {
  final t = texte.replaceAll(RegExp(r'[\s .]'), '').replaceAll(',', '.');
  return t.isEmpty ? null : double.tryParse(t);
}

/// Montant d'une ligne de vente : prix par tête × quantité, ou prix au kg × poids.
double? montantLigne({required double? quantite, required double? prix, double? poidsKg, bool parKg = false}) {
  if (prix == null) return null;
  if (parKg) return poidsKg == null ? null : (poidsKg * prix).roundToDouble();
  return quantite == null ? null : (quantite * prix).roundToDouble();
}

DateTime moisDe(DateTime d) => DateTime(d.year, d.month);
bool memeMois(DateTime a, DateTime b) => a.year == b.year && a.month == b.month;

DateFormat get _mois => formatDate('MMMM yyyy');
String moisTexte(DateTime d) {
  final t = _mois.format(d);
  return '${t[0].toUpperCase()}${t.substring(1)}';
}

/// Regroupe les lignes en dépenses (une par en-tête), plus récentes d'abord.
List<Depense> grouperDepenses(Iterable<LigneDepense> lignes) {
  final parId = <String, List<LigneDepense>>{};
  for (final l in lignes) {
    parId.putIfAbsent(l.depenseId, () => []).add(l);
  }
  return parId.values.map(Depense.new).toList()..sort((a, b) => b.date.compareTo(a.date));
}

/// Total par catégorie de dépense pour un mois, du plus gros au plus petit.
List<MapEntry<String, double>> totalParCategorie(Iterable<LigneDepense> lignes, DateTime mois) {
  final t = <String, double>{};
  for (final l in lignes.where((l) => memeMois(l.date, mois))) {
    t[l.categorie] = (t[l.categorie] ?? 0) + l.montant;
  }
  return t.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
}

/// Chiffres du mois pour l'écran des ventes.
class ResumeVentes {
  const ResumeVentes({required this.vendu, required this.encaisse, required this.aEncaisser, required this.lapins});
  final double vendu; // ventes validées du mois
  final double encaisse; // encaissements datés du mois (ventes et autres recettes)
  final double aEncaisser; // reste dû de toutes les ventes validées
  final int lapins; // lapins vendus dans le mois
}

ResumeVentes resumeVentes(Iterable<VenteVue> ventes, Iterable<Encaissement> encaissements, DateTime mois) {
  final duMois = ventes.where((v) => v.validee && memeMois(v.date, mois));
  return ResumeVentes(
    vendu: duMois.fold<double>(0, (s, v) => s + v.montant),
    encaisse: encaissements.where((e) => memeMois(e.date, mois)).fold<double>(0, (s, e) => s + e.montant),
    aEncaisser: ventes.where((v) => v.aEncaisser).fold<double>(0, (s, v) => s + v.resteDu),
    lapins: duMois.fold<int>(0, (s, v) => s + v.lapins),
  );
}

/// Ligne de vente en cours de saisie.
class LigneVenteSaisie {
  LigneVenteSaisie({this.type = 'lapin_vif', this.sourceType = 'lot', this.sourceId, this.quantite, this.poidsKg, this.prix, this.parKg = false});
  String type;
  String sourceType; // lot, portee, animal
  String? sourceId;
  double? quantite;
  double? poidsKg;
  double? prix; // par tête (ou par unité), ou par kg si [parKg]
  bool parKg;

  /// Viande : carcasses vendables au congélateur (le poids est celui des carcasses qui sortiront).
  int? disponible;

  bool get avecLapins => typesAvecLapins.contains(type);
  bool get estViande => type == 'viande';

  /// Lapins abattus (sans congélateur) : au nombre OU au poids ([parKg]).
  bool get estAbattu => type == 'lapin_abattu';
  double? get montant => montantLigne(quantite: quantite, prix: prix, poidsKg: poidsKg, parKg: parKg);

  Map<String, dynamic> versJson() {
    final m = montant;
    final q = quantite;
    // Viande : la base choisit les carcasses et recalcule le montant au kg avec leur poids réel
    if (estViande) return {'type_produit': type, 'quantite': q, 'prix_unitaire': prix, 'prix_au_kg': parKg, 'montant': m};
    // Lapins abattus : le nombre (prix par lapin) ou le poids (prix du kg), pas les deux
    if (estAbattu) {
      return {
        'type_produit': type,
        if (parKg) 'poids_total_kg': poidsKg else 'quantite': q,
        'prix_unitaire': prix,
        'prix_au_kg': parKg,
        'montant': m,
      };
    }
    return {
      'type_produit': type,
      if (avecLapins) '${sourceType}_id': sourceId,
      'quantite': q,
      'poids_total_kg': ?poidsKg,
      // prix unitaire = prix par tête (calculé quand le prix est au kg)
      'prix_unitaire': parKg ? (m != null && q != null && q > 0 ? (m / q).roundToDouble() : null) : prix,
      'montant': m,
    };
  }
}

/// Contrôle d'une vente avant envoi (null = correcte).
String? verifierVente(List<LigneVenteSaisie> lignes) {
  if (lignes.isEmpty) return 'Ajoutez au moins une ligne.';
  for (final l in lignes) {
    final q = l.quantite;
    if (l.estAbattu) {
      if (l.parKg) {
        if (l.poidsKg == null || l.poidsKg! <= 0) return 'Indiquez le poids vendu (kg).';
      } else {
        if (q == null || q <= 0) return 'Indiquez le nombre de lapins vendus.';
        if (q != q.roundToDouble()) return 'Le nombre de lapins doit être entier.';
      }
      if (l.montant == null) return 'Indiquez le prix de chaque ligne.';
      continue;
    }
    if (q == null || q <= 0) return l.avecLapins ? 'Indiquez le nombre de lapins vendus.' : 'Indiquez la quantité de chaque ligne.';
    if (l.avecLapins) {
      if (l.sourceId == null) return 'Choisissez le lot, la portée ou l\'animal vendu.';
      if (q != q.roundToDouble()) return 'Le nombre de lapins doit être entier.';
      if (l.sourceType == 'animal' && q != 1) return 'Un animal identifié compte pour 1.';
    }
    if (l.estViande) {
      if (q != q.roundToDouble()) return 'Le nombre de carcasses doit être entier.';
      final dispo = l.disponible ?? 0;
      if (q > dispo) return 'Il ne reste que $dispo carcasse(s) au congélateur.';
    }
    if (l.parKg && (l.poidsKg == null || l.poidsKg! <= 0)) return 'Indiquez le poids total pour un prix au kg.';
    if (l.montant == null) return 'Indiquez le prix de chaque ligne.';
  }
  return null;
}

/// Ligne de dépense en cours de saisie.
class LigneDepenseSaisie {
  LigneDepenseSaisie({this.categorie, this.description = '', this.montant, this.quantite, this.unite});
  String? categorie;
  String description;
  double? montant;
  double? quantite;
  String? unite;

  Map<String, dynamic> versJson() => {
        'categorie_code': categorie,
        'description': description.trim(),
        'montant': montant,
        'quantite': ?quantite,
        if (quantite != null && unite != null && unite!.trim().isNotEmpty) 'unite': unite!.trim(),
        if (quantite != null && quantite! > 0 && montant != null) 'prix_unitaire': ((montant! / quantite!) * 100).round() / 100,
      };
}

/// Contrôle d'une dépense avant envoi (null = correcte).
String? verifierDepense(List<LigneDepenseSaisie> lignes) {
  if (lignes.isEmpty) return 'Ajoutez au moins une ligne.';
  for (final l in lignes) {
    if (l.categorie == null) return 'Choisissez la catégorie de chaque ligne.';
    if (l.categorie == 'personnel') return 'Les salaires s\'enregistrent par la paie.';
    if (l.description.trim().isEmpty) return 'Décrivez chaque ligne (ex. « Abreuvoirs »).';
    if (l.montant == null || l.montant! <= 0) return 'Indiquez le montant de chaque ligne.';
    if (l.quantite != null && l.quantite! <= 0) return 'Quantité invalide.';
  }
  return null;
}

// ---------------------------------------------------------------------
// Lectures
// ---------------------------------------------------------------------

final ventesProvider = FutureProvider.family<List<VenteVue>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('v_ventes')
      .select('vente_id, code, date_vente, statut, client_id, client_nom, client_telephone, montant, lapins, '
          'encaisse, reste_du, motif_annulation')
      .eq('ferme_id', fermeId)
      .order('date_vente', ascending: false)
      .order('code', ascending: false)
      .limit(1000);
  return lignes.map(VenteVue.depuisJson).toList();
});

final lignesVenteProvider = FutureProvider.family<List<LigneVente>, String>((ref, venteId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('vente_lignes')
      .select('id, type_produit, quantite, montant, lot_id, portee_id, animal_id, poids_total_kg, prix_unitaire')
      .eq('vente_id', venteId)
      .isFilter('annule_le', null);
  return lignes.map(LigneVente.depuisJson).toList();
});

final encaissementsProvider = FutureProvider.family<List<Encaissement>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('encaissements')
      .select('id, date_encaissement, categorie_code, montant, mode_paiement_code, vente_id, reference')
      .eq('ferme_id', fermeId)
      .isFilter('annule_le', null)
      .order('date_encaissement', ascending: false)
      .limit(2000);
  return lignes.map(Encaissement.depuisJson).toList();
});

/// Clients et fournisseurs de l'organisation de la ferme.
final tiersProvider = FutureProvider.family<List<Tiers>, String>((ref, fermeId) async {
  final client = ref.watch(supabaseProvider);
  final ferme = await client.from('fermes').select('organisation_id').eq('id', fermeId).single();
  final lignes = await client
      .from('tiers')
      .select('id, nom, telephone, est_client, est_fournisseur')
      .eq('organisation_id', ferme['organisation_id'] as String)
      .eq('actif', true)
      .order('nom');
  return lignes.map(Tiers.depuisJson).toList();
});

final lignesDepensesProvider = FutureProvider.family<List<LigneDepense>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('v_depense_lignes')
      .select('ligne_id, depense_id, date_depense, categorie_code, description, montant, mode_paiement_code, '
          'statut_paiement, fournisseur_nom, reference_facture, quantite, unite, produit_id, paiement_salaire_id')
      .eq('ferme_id', fermeId)
      .order('date_depense', ascending: false)
      .limit(5000);
  return lignes.map(LigneDepense.depuisJson).toList();
});

/// Après une vente, un encaissement ou une dépense.
Future<void> rafraichirFinances(WidgetRef ref, String fermeId) async {
  ref.invalidate(ventesProvider(fermeId));
  ref.invalidate(lignesVenteProvider);
  ref.invalidate(encaissementsProvider(fermeId));
  ref.invalidate(tiersProvider(fermeId));
  ref.invalidate(lignesDepensesProvider(fermeId));
  // Une vente fait sortir des lapins
  ref.invalidate(lotsProvider(fermeId));
  ref.invalidate(porteesProvider(fermeId));
  ref.invalidate(animauxProvider(fermeId));
  try {
    await actualiserTout(ref, fermeId);
  } catch (_) {
    // non indispensable
  }
}

// ---------------------------------------------------------------------
// Saisies
// ---------------------------------------------------------------------

Map<String, dynamic> _map(Object? r) => Map<String, dynamic>.from(r as Map);

/// Vente en une saisie (rpc_enregistrer_vente) : [vente] suit le format de la fonction.
Future<Map<String, dynamic>> enregistrerVente(SupabaseClient c,
        {required String operationId, required String fermeId, required Map<String, dynamic> vente}) async =>
    _map(await c.rpc('rpc_enregistrer_vente', params: {'p_operation_id': operationId, 'p_ferme_id': fermeId, 'p_vente': vente}));

Future<Map<String, dynamic>> encaisser(SupabaseClient c,
        {required String operationId,
        required String fermeId,
        required double montant,
        required String mode,
        required DateTime date,
        String? venteId,
        String categorie = 'vente',
        String? reference}) async =>
    _map(await c.rpc('rpc_encaisser', params: {
      'p_operation_id': operationId,
      'p_ferme_id': fermeId,
      'p_montant': montant,
      'p_mode_paiement_code': mode,
      'p_date': dateIso(date),
      'p_vente_id': venteId,
      'p_categorie_code': categorie,
      'p_reference': reference,
    }));

Future<Map<String, dynamic>> annulerVente(SupabaseClient c,
        {required String operationId, required String venteId, required String motif}) async =>
    _map(await c.rpc('rpc_annuler_vente', params: {'p_operation_id': operationId, 'p_vente_id': venteId, 'p_motif': motif}));

/// Client ou fournisseur : la fiche existante du même nom est réutilisée.
Future<String> creerTiers(SupabaseClient c,
    {required String fermeId, required String nom, String? telephone, bool client = false, bool fournisseur = false}) async {
  final id = await c.rpc('rpc_tiers', params: {
    'p_ferme_id': fermeId,
    'p_nom': nom,
    'p_telephone': telephone,
    'p_client': client,
    'p_fournisseur': fournisseur,
  });
  return id as String;
}

/// Dépense (rpc_enregistrer_depense) : [depense] suit le format de la fonction.
Future<Map<String, dynamic>> enregistrerDepense(SupabaseClient c,
        {required String operationId, required String fermeId, required Map<String, dynamic> depense}) async =>
    _map(await c.rpc('rpc_enregistrer_depense',
        params: {'p_operation_id': operationId, 'p_ferme_id': fermeId, 'p_depense': depense}));

Future<Map<String, dynamic>> reglerDepense(SupabaseClient c,
        {required String operationId, required String fermeId, required String depenseId, required String mode, DateTime? date}) async =>
    _map(await c.rpc('rpc_regler_depense', params: {
      'p_operation_id': operationId,
      'p_ferme_id': fermeId,
      'p_depense_id': depenseId,
      'p_mode_paiement_code': mode,
      'p_date': date == null ? null : dateIso(date),
    }));
