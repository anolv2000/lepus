// Portées et lots d'engraissement : lectures et saisies (fonctions RPC de la base).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app/session.dart';
import 'depots.dart';
import 'reproduction.dart';

// ---------------------------------------------------------------------
// Modèles
// ---------------------------------------------------------------------

/// Lot d'engraissement et son effectif (v_effectif_lot).
class LotVue {
  const LotVue({
    required this.id,
    required this.code,
    required this.dateConstitution,
    required this.statut,
    required this.objectif,
    required this.entrees,
    required this.morts,
    required this.vendus,
    required this.selectionnes,
    required this.effectif,
    this.tauxMortalite,
  });

  final String id;
  final String code;
  final DateTime dateConstitution;
  final String statut; // actif, cloture
  final String objectif; // engraissement, futurs_reproducteurs
  final int entrees;
  final int morts;
  final int vendus;
  final int selectionnes;
  final int effectif;
  final double? tauxMortalite;

  bool get actif => statut == 'actif';

  factory LotVue.depuisJson(Map<String, dynamic> j) => LotVue(
        id: j['lot_id'] as String,
        code: j['code'] as String,
        dateConstitution: DateTime.parse(j['date_constitution'] as String),
        statut: j['statut'] as String,
        objectif: j['objectif'] as String,
        entrees: (j['entrees'] as num).toInt(),
        morts: (j['morts'] as num).toInt(),
        vendus: (j['vendus'] as num).toInt(),
        selectionnes: (j['selectionnes'] as num).toInt(),
        effectif: (j['effectif'] as num).toInt(),
        tauxMortalite: (j['taux_mortalite'] as num?)?.toDouble(),
      );
}

/// Pesée d'une portée, d'un lot ou d'un animal.
class Pesee {
  const Pesee({
    required this.id,
    required this.date,
    required this.nbIndividus,
    required this.poidsMoyenKg,
    this.porteeId,
    this.lotId,
    this.ageJours,
  });

  final String id;
  final DateTime date;
  final int nbIndividus;
  final double poidsMoyenKg;
  final String? porteeId;
  final String? lotId;
  final int? ageJours;

  factory Pesee.depuisJson(Map<String, dynamic> j) => Pesee(
        id: j['id'] as String,
        date: DateTime.parse(j['date_pesee'] as String),
        nbIndividus: (j['nb_individus'] as num).toInt(),
        poidsMoyenKg: (j['poids_moyen_kg'] as num).toDouble(),
        porteeId: j['portee_id'] as String?,
        lotId: j['lot_id'] as String?,
        ageJours: (j['age_jours'] as num?)?.toInt(),
      );
}

/// Valeur d'une liste (causes de mortalité, motifs d'adoption…).
class ValeurListe {
  const ValeurListe(this.code, this.libelle);
  final String code;
  final String libelle;
}

/// Couleur de boucle de la ferme (pour un nouveau reproducteur).
class CouleurBoucle {
  const CouleurBoucle({required this.id, required this.nom, this.hex});
  final String id;
  final String nom;
  final String? hex;
}

// ---------------------------------------------------------------------
// Aides pures (testées)
// ---------------------------------------------------------------------

/// Poids lisible : 0,368 kg → « 368 g » ; 2,21 → « 2,21 kg ».
String poidsTexte(double kg) {
  if (kg < 1) return '${(kg * 1000).round()} g';
  final t = kg.toStringAsFixed(2).replaceAll('.', ',');
  return '${t.replaceAll(RegExp(r',?0+$'), '')} kg';
}

/// Prochain code de lot : codes numériques « 001 », « 04 » → « 005 ».
String prochainCodeLot(Iterable<String> codes) {
  var max = 0;
  for (final c in codes) {
    final n = int.tryParse(c.trim());
    if (n != null && n > max) max = n;
  }
  return (max + 1).toString().padLeft(3, '0');
}

/// Dernière pesée d'un sujet (portée ou lot), ou null.
Pesee? dernierePesee(Iterable<Pesee> pesees, {String? porteeId, String? lotId}) {
  Pesee? meilleure;
  for (final p in pesees) {
    if ((porteeId != null && p.porteeId == porteeId) || (lotId != null && p.lotId == lotId)) {
      if (meilleure == null || p.date.isAfter(meilleure.date)) meilleure = p;
    }
  }
  return meilleure;
}

/// Ligne de répartition d'un sevrage : vers un lot existant ou un nouveau lot.
class LigneSevrage {
  LigneSevrage({this.lotId, this.nouveauCode, this.quantite = 0});
  String? lotId;
  String? nouveauCode;
  int quantite;

  Map<String, dynamic> versJson() => lotId != null
      ? {'lot_id': lotId, 'quantite': quantite}
      : {'nouveau_lot_code': nouveauCode, 'quantite': quantite};
}

/// Contrôle de la répartition avant envoi (null = correcte).
String? verifierRepartition(List<LigneSevrage> lignes, int effectif) {
  if (lignes.isEmpty) return 'Ajoutez au moins un lot.';
  for (final l in lignes) {
    if (l.quantite <= 0) return 'Chaque quantité doit être supérieure à 0.';
    if (l.lotId == null && (l.nouveauCode == null || l.nouveauCode!.trim().isEmpty)) {
      return 'Indiquez le code du nouveau lot.';
    }
  }
  final total = lignes.fold<int>(0, (s, l) => s + l.quantite);
  if (total > effectif) return 'La portée ne compte que $effectif lapereaux ($total répartis).';
  final nouveaux = lignes.where((l) => l.lotId == null).map((l) => l.nouveauCode!.trim().toUpperCase()).toList();
  if (nouveaux.toSet().length != nouveaux.length) return 'Deux nouveaux lots portent le même code.';
  return null;
}

// ---------------------------------------------------------------------
// Lectures
// ---------------------------------------------------------------------

final lotsProvider = FutureProvider.family<List<LotVue>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('v_effectif_lot')
      .select('lot_id, code, date_constitution, statut, objectif, entrees, morts, vendus, selectionnes, effectif, taux_mortalite')
      .eq('ferme_id', fermeId)
      .order('date_constitution', ascending: false);
  return lignes.map(LotVue.depuisJson).toList();
});

final peseesProvider = FutureProvider.family<List<Pesee>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('pesees')
      .select('id, date_pesee, nb_individus, poids_moyen_kg, portee_id, lot_id, age_jours')
      .eq('ferme_id', fermeId)
      .isFilter('annule_le', null)
      .order('date_pesee', ascending: false)
      .limit(2000);
  return lignes.map(Pesee.depuisJson).toList();
});

/// Paramètres de la ferme (valeur de la ferme, sinon valeur par défaut LEPUS).
final parametresProvider = FutureProvider.family<Map<String, double>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('parametres')
      .select('cle, valeur, ferme_id')
      .or('ferme_id.eq.$fermeId,ferme_id.is.null');
  final defauts = <String, double>{}, ferme = <String, double>{};
  for (final l in lignes) {
    (l['ferme_id'] == null ? defauts : ferme)[l['cle'] as String] = (l['valeur'] as num).toDouble();
  }
  return {...defauts, ...ferme};
});

/// Listes de valeurs (standard + propres à l'organisation), par nom de liste.
final listesProvider = FutureProvider<Map<String, List<ValeurListe>>>((ref) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('listes_valeurs')
      .select('liste, code, libelle, ordre')
      .eq('actif', true)
      .order('ordre');
  final r = <String, List<ValeurListe>>{};
  for (final l in lignes) {
    r.putIfAbsent(l['liste'] as String, () => []).add(ValeurListe(l['code'] as String, l['libelle'] as String));
  }
  return r;
});

final couleursProvider = FutureProvider.family<List<CouleurBoucle>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('couleurs_boucle')
      .select('id, nom, couleur_affichage')
      .eq('ferme_id', fermeId)
      .eq('actif', true)
      .order('nom');
  return lignes
      .map((c) => CouleurBoucle(id: c['id'] as String, nom: c['nom'] as String, hex: c['couleur_affichage'] as String?))
      .toList();
});

/// Après une saisie sur une portée ou un lot.
Future<void> rafraichirElevage(WidgetRef ref, String fermeId) async {
  ref.invalidate(porteesProvider(fermeId));
  ref.invalidate(lotsProvider(fermeId));
  ref.invalidate(peseesProvider(fermeId));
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

Future<Map<String, dynamic>> controlerPortee(SupabaseClient c,
        {required String operationId,
        required String porteeId,
        required DateTime date,
        required int vivants,
        double? poids,
        String unite = 'kg',
        int? nbPeses,
        String etat = 'normal',
        String? observations}) async =>
    _map(await c.rpc('rpc_controler_portee', params: {
      'p_operation_id': operationId,
      'p_portee_id': porteeId,
      'p_date': dateIso(date),
      'p_vivants_comptes': vivants,
      'p_poids_total': poids,
      'p_unite': unite,
      'p_nb_peses': nbPeses,
      'p_etat': etat,
      'p_observations': observations,
    }));

Future<Map<String, dynamic>> sevrerPortee(SupabaseClient c,
        {required String operationId, required String porteeId, required DateTime date, required List<LigneSevrage> lignes}) async =>
    _map(await c.rpc('rpc_sevrer_portee', params: {
      'p_operation_id': operationId,
      'p_portee_id': porteeId,
      'p_date': dateIso(date),
      'p_repartition': lignes.map((l) => l.versJson()).toList(),
    }));

/// Adoption (portée → portée) ou transfert (lot → lot).
Future<Map<String, dynamic>> transferer(SupabaseClient c,
        {required String operationId,
        required String fermeId,
        required String type,
        required String sourceId,
        required String destinationId,
        required int quantite,
        required DateTime date,
        String? motif}) async =>
    _map(await c.rpc('rpc_transferer', params: {
      'p_operation_id': operationId,
      'p_ferme_id': fermeId,
      'p_type': type,
      'p_source_id': sourceId,
      'p_destination_id': destinationId,
      'p_quantite': quantite,
      'p_date': dateIso(date),
      'p_motif': motif,
    }));

Future<Map<String, dynamic>> enregistrerMortalite(SupabaseClient c,
        {required String operationId,
        required String fermeId,
        required String sujetType,
        required String sujetId,
        required DateTime date,
        required int quantite,
        required String cause,
        String? observations}) async =>
    _map(await c.rpc('rpc_enregistrer_mortalite', params: {
      'p_operation_id': operationId,
      'p_ferme_id': fermeId,
      'p_sujet_type': sujetType,
      'p_sujet_id': sujetId,
      'p_date': dateIso(date),
      'p_quantite': quantite,
      'p_cause_code': cause,
      'p_observations': observations,
    }));

Future<Map<String, dynamic>> peser(SupabaseClient c,
        {required String operationId,
        required String fermeId,
        required String sujetType,
        required String sujetId,
        required DateTime date,
        required int nb,
        required double poids,
        String unite = 'kg'}) async =>
    _map(await c.rpc('rpc_enregistrer_pesee', params: {
      'p_operation_id': operationId,
      'p_ferme_id': fermeId,
      'p_sujet_type': sujetType,
      'p_sujet_id': sujetId,
      'p_date': dateIso(date),
      'p_nb_individus': nb,
      'p_poids': poids,
      'p_unite': unite,
    }));

/// Sélection d'un lapin d'un lot ou d'une portée comme futur reproducteur.
Future<Map<String, dynamic>> selectionnerReproducteur(SupabaseClient c,
        {required String operationId,
        required String fermeId,
        required String sourceType,
        required String sourceId,
        required String code,
        required String sexe,
        required String couleurId,
        required DateTime dateEntree,
        DateTime? dateNaissance}) async =>
    _map(await c.rpc('rpc_enregistrer_animal', params: {
      'p_operation_id': operationId,
      'p_ferme_id': fermeId,
      'p_animal': {
        'code': code,
        'sexe': sexe,
        'couleur_boucle_id': couleurId,
        'date_entree': dateIso(dateEntree),
        sourceType == 'lot' ? 'source_lot_id' : 'source_portee_id': sourceId,
        if (dateNaissance != null) 'date_naissance': dateIso(dateNaissance),
        if (dateNaissance != null) 'date_naissance_estimee': true,
      },
    }));

// ---------------------------------------------------------------------
// Reproducteurs : achat ou don, sortie du cheptel
// ---------------------------------------------------------------------

/// Origines possibles d'un reproducteur venu de l'extérieur (rpc_enregistrer_animal).
const originesReproducteur = {'achete': 'Acheté', 'don': 'Reçu en don'};

/// Motifs de sortie d'un reproducteur. La vente passe par Ventes (produit « Reproducteur »).
const motifsSortie = {'mort': 'Mort', 'reforme': 'Réforme', 'consommation': 'Consommé', 'don': 'Donné'};

const _elevageSaisieRoles = {'proprietaire', 'administrateur', 'responsable_elevage', 'animalier'};
const _elevageValidationRoles = {'proprietaire', 'administrateur', 'responsable_elevage'};
const _mortaliteRoles = {'proprietaire', 'administrateur', 'responsable_elevage', 'animalier', 'agent_sante'};

/// Ajouter un reproducteur acheté ou reçu (groupe « elevage_s » de la base).
bool peutAjouterReproducteur(String role) => _elevageSaisieRoles.contains(role);

/// Motifs de sortie permis pour un rôle : décès (« mortalite_s »), autres sorties (« elevage_v »).
List<String> motifsSortiePour(String role) => [
      if (_mortaliteRoles.contains(role)) 'mort',
      if (_elevageValidationRoles.contains(role)) ...['reforme', 'consommation', 'don'],
    ];

/// Reproducteur acheté ou reçu en don : entre dans le cheptel à [dateEntree].
Future<Map<String, dynamic>> ajouterReproducteur(SupabaseClient c,
        {required String operationId,
        required String fermeId,
        required String code,
        required String sexe,
        required String couleurId,
        required String origine,
        required DateTime dateNaissance,
        required bool naissanceEstimee,
        required DateTime dateEntree,
        String? observations}) async =>
    _map(await c.rpc('rpc_enregistrer_animal', params: {
      'p_operation_id': operationId,
      'p_ferme_id': fermeId,
      'p_animal': {
        'code': code,
        'sexe': sexe,
        'couleur_boucle_id': couleurId,
        'origine': origine,
        'date_naissance': dateIso(dateNaissance),
        'date_naissance_estimee': naissanceEstimee,
        'date_entree': dateIso(dateEntree),
        'categorie': 'reproducteur',
        'observations': ?observations,
      },
    }));

/// Sortie d'un reproducteur pour réforme, consommation ou don (le décès passe par [enregistrerMortalite]).
Future<Map<String, dynamic>> sortirAnimal(SupabaseClient c,
        {required String operationId,
        required String animalId,
        required DateTime date,
        required String motif,
        String? observations}) async =>
    _map(await c.rpc('rpc_sortir_animal', params: {
      'p_operation_id': operationId,
      'p_animal_id': animalId,
      'p_date': dateIso(date),
      'p_motif': motif,
      'p_observations': observations,
    }));

// ---------------------------------------------------------------------
// Gestion des lots à la main : constituer (saisie élevage),
// modifier, clôturer, supprimer (propriétaire et administrateur)
// ---------------------------------------------------------------------

/// Origines d'un lot constitué à la main.
const originesLot = {
  'transfert': 'Lapins d\'autres lots',
  'reprise': 'Lapins déjà à la ferme (pas encore dans Lepus)',
  'achat': 'Lapins achetés',
};

/// Constituer un lot : animalier, responsable d'élevage, administrateur, propriétaire.
bool peutConstituerLot(String role) => _elevageSaisieRoles.contains(role);

/// Modifier, clôturer ou supprimer un lot : propriétaire et administrateur seulement.
bool peutGererLot(String role) => role == 'proprietaire' || role == 'administrateur';

/// Lot d'origine d'un lot constitué depuis d'autres lots.
class SourceLot {
  SourceLot({this.lotId, this.quantite = 0});
  String? lotId;
  int quantite;
}

/// Contrôle avant envoi de la constitution (null = correcte).
String? verifierConstitution({
  required String code,
  required String origine,
  required Iterable<String> codesExistants,
  List<SourceLot> sources = const [],
  int quantite = 0,
  Map<String, int> effectifs = const {},
}) {
  final c = code.trim().toUpperCase();
  if (c.isEmpty) return 'Indiquez le code du lot.';
  if (codesExistants.any((x) => x.trim().toUpperCase() == c)) return 'Le lot $c existe déjà.';
  if (origine != 'transfert') return quantite > 0 ? null : 'Indiquez le nombre de lapins.';
  if (sources.isEmpty) return 'Ajoutez au moins un lot d\'origine.';
  final vus = <String>{};
  for (final s in sources) {
    if (s.lotId == null) return 'Choisissez chaque lot d\'origine.';
    if (!vus.add(s.lotId!)) return 'Un lot d\'origine est choisi deux fois.';
    if (s.quantite <= 0) return 'Chaque nombre doit être supérieur à 0.';
    final dispo = effectifs[s.lotId] ?? 0;
    if (s.quantite > dispo) return 'Un lot d\'origine ne compte que $dispo lapin(s).';
  }
  return null;
}

Future<Map<String, dynamic>> constituerLot(SupabaseClient c,
        {required String operationId,
        required String fermeId,
        required String code,
        required DateTime date,
        required String origine,
        String objectif = 'engraissement',
        String? raceId,
        List<SourceLot> sources = const [],
        int? quantite,
        String? motif,
        String? observations}) async =>
    _map(await c.rpc('rpc_constituer_lot', params: {
      'p_operation_id': operationId,
      'p_ferme_id': fermeId,
      'p_lot': {
        'code': code.trim().toUpperCase(),
        'date_constitution': dateIso(date),
        'origine': origine,
        'objectif': objectif,
        'race_id': ?raceId,
        if (origine == 'transfert') 'sources': [for (final s in sources) {'lot_id': s.lotId, 'quantite': s.quantite}],
        if (origine != 'transfert') 'quantite': quantite,
        'motif': ?motif,
        'observations': ?observations,
      },
    }));

/// Détails modifiables d'un lot (race, observations), lus dans la table.
Future<({String? raceId, String? observations})> detailsLot(SupabaseClient c, String lotId) async {
  final l = await c.from('lots').select('race_id, observations').eq('id', lotId).single();
  return (raceId: l['race_id'] as String?, observations: l['observations'] as String?);
}

Future<void> modifierLot(SupabaseClient c, String lotId,
        {required String code, required DateTime date, required String objectif, String? raceId, String? observations}) async =>
    c.rpc('rpc_modifier_lot', params: {
      'p_lot_id': lotId,
      'p_modifs': {
        'code': code.trim().toUpperCase(),
        'date_constitution': dateIso(date),
        'objectif': objectif,
        'race_id': raceId,
        'observations': observations ?? '',
      },
    });

/// Clôture ; s'il reste des lapins comptés, [motif] est obligatoire (écart d'inventaire). Renvoie l'écart.
Future<int> cloturerLot(SupabaseClient c, {required String operationId, required String lotId, required DateTime date, String? motif}) async {
  final r = _map(await c.rpc('rpc_cloturer_lot',
      params: {'p_operation_id': operationId, 'p_lot_id': lotId, 'p_date': dateIso(date), 'p_motif': motif}));
  return (r['ecart'] as num).toInt();
}

/// Suppression d'un lot créé par erreur (sans historique) : ses lapins retournent à leur origine.
Future<void> supprimerLot(SupabaseClient c, {required String operationId, required String lotId, required String motif}) async =>
    c.rpc('rpc_supprimer_lot', params: {'p_operation_id': operationId, 'p_lot_id': lotId, 'p_motif': motif});

// ---------------------------------------------------------------------
// Portées : modifier, supprimer (propriétaire et administrateur)
// ---------------------------------------------------------------------

/// Modifier ou supprimer une portée : propriétaire et administrateur seulement.
bool peutGererPortee(String role) => peutGererLot(role);

/// Observations d'une portée, lues dans la table.
Future<String?> observationsPortee(SupabaseClient c, String porteeId) async =>
    (await c.from('portees').select('observations').eq('id', porteeId).single())['observations'] as String?;

Future<void> modifierPortee(SupabaseClient c, String porteeId,
        {required String code, required DateTime date, required int nesVivants, required int nesMorts, String? observations}) async =>
    c.rpc('rpc_modifier_portee', params: {
      'p_portee_id': porteeId,
      'p_modifs': {
        'code': code.trim().toUpperCase(),
        'date_naissance': dateIso(date),
        'nes_vivants': nesVivants,
        'nes_morts': nesMorts,
        'observations': observations ?? '',
      },
    });

/// Suppression d'une mise bas saisie par erreur (sans suivi) : la saillie attend de nouveau sa mise bas.
Future<void> supprimerPortee(SupabaseClient c, {required String operationId, required String porteeId, required String motif}) async =>
    c.rpc('rpc_supprimer_portee', params: {'p_operation_id': operationId, 'p_portee_id': porteeId, 'p_motif': motif});
