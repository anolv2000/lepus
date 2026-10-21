// Santé (soins, rappels, délais d'attente, investigations) et stock :
// lectures et saisies (fonctions RPC de la base).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app/session.dart';
import 'depots.dart';
import 'elevage.dart';
import 'reproduction.dart';

// ---------------------------------------------------------------------
// Modèles
// ---------------------------------------------------------------------

/// Produit de la ferme et son stock (produits + v_stock).
class Produit {
  const Produit({
    required this.id,
    required this.nom,
    required this.categorie,
    required this.uniteStock,
    this.uniteAchat,
    this.facteurAchat,
    this.destination,
    this.seuilMin = 0,
    this.suiviPeremption = false,
    this.delaiAttenteJours,
    this.stockable = true,
    this.actif = true,
    this.quantite = 0,
    this.coutMoyen,
    this.consommationJour = 0,
    this.joursRestants,
    this.sousSeuil = false,
  });

  final String id;
  final String nom;
  final String categorie; // aliment, medicament, vaccin, vitamine, desinfectant, consommable, materiel
  final String uniteStock; // kg, g, L, ml, dose, comprime, sachet, piece
  final String? uniteAchat; // sac…
  final double? facteurAchat; // 1 sac = 25 kg
  final String? destination;
  final double seuilMin;
  final bool suiviPeremption;
  final int? delaiAttenteJours;
  final bool stockable;
  final bool actif;
  final double quantite;
  final double? coutMoyen;
  final double consommationJour;
  final int? joursRestants;
  final bool sousSeuil;

  bool get estAliment => categorie == 'aliment';
  bool get estSanitaire => const {'medicament', 'vaccin', 'vitamine', 'desinfectant'}.contains(categorie);

  factory Produit.depuisJson(Map<String, dynamic> p, Map<String, dynamic>? s) => Produit(
        id: p['id'] as String,
        nom: p['nom'] as String,
        categorie: p['categorie'] as String,
        uniteStock: p['unite_stock'] as String,
        uniteAchat: p['unite_achat'] as String?,
        facteurAchat: (p['facteur_achat'] as num?)?.toDouble(),
        destination: p['destination'] as String?,
        seuilMin: (p['seuil_min'] as num?)?.toDouble() ?? 0,
        suiviPeremption: p['suivi_peremption'] as bool? ?? false,
        delaiAttenteJours: (p['delai_attente_jours'] as num?)?.toInt(),
        stockable: p['stockable'] as bool? ?? true,
        actif: p['actif'] as bool? ?? true,
        quantite: (s?['quantite'] as num?)?.toDouble() ?? 0,
        coutMoyen: (s?['cout_moyen'] as num?)?.toDouble(),
        consommationJour: (s?['consommation_jour_7j'] as num?)?.toDouble() ?? 0,
        joursRestants: (s?['jours_restants'] as num?)?.toInt(),
        sousSeuil: s?['sous_seuil'] as bool? ?? false,
      );
}

/// Lot de fabrication d'un produit et son stock restant (v_stock_lots).
class LotFabrication {
  const LotFabrication({required this.id, required this.produitId, required this.numero, this.peremption, this.quantite = 0});
  final String id;
  final String produitId;
  final String numero;
  final DateTime? peremption;
  final double quantite;

  factory LotFabrication.depuisJson(Map<String, dynamic> j) => LotFabrication(
        id: j['lot_fabrication_id'] as String,
        produitId: j['produit_id'] as String,
        numero: j['numero_lot'] as String,
        peremption: dateOuNull(j['date_peremption']),
        quantite: (j['quantite'] as num?)?.toDouble() ?? 0,
      );
}

/// Mouvement de stock (historique d'un produit).
class MouvementStock {
  const MouvementStock({
    required this.id,
    required this.date,
    required this.type,
    required this.quantite,
    this.cible,
    this.moment,
    this.motif,
    this.valeur,
  });
  final String id;
  final DateTime date;
  final String type; // entree, distribution, traitement, ajustement_plus, ajustement_moins, perte
  final double quantite;
  final String? cible;
  final String? moment;
  final String? motif;
  final double? valeur;

  bool get estEntree => type == 'entree' || type == 'ajustement_plus';

  factory MouvementStock.depuisJson(Map<String, dynamic> j) => MouvementStock(
        id: j['id'] as String,
        date: DateTime.parse(j['date_mouvement'] as String),
        type: j['type'] as String,
        quantite: (j['quantite'] as num).toDouble(),
        cible: j['cible'] as String?,
        moment: j['moment'] as String?,
        motif: j['motif'] as String?,
        valeur: (j['valeur'] as num?)?.toDouble(),
      );
}

/// Soin, vaccin, traitement (interventions_sanitaires).
class Intervention {
  const Intervention({
    required this.id,
    required this.date,
    required this.typeCode,
    required this.nbSujets,
    required this.intervenantId,
    this.animalId,
    this.porteeId,
    this.lotId,
    this.batimentId,
    this.produitId,
    this.quantiteProduit,
    this.dose,
    this.symptomes,
    this.diagnostic,
    this.cout,
    this.finDelaiAttente,
    this.dateRappel,
    this.rappelFait = false,
  });

  final String id;
  final DateTime date;
  final String typeCode;
  final int nbSujets;
  final String intervenantId;
  final String? animalId;
  final String? porteeId;
  final String? lotId;
  final String? batimentId;
  final String? produitId;
  final double? quantiteProduit;
  final String? dose;
  final String? symptomes;
  final String? diagnostic;
  final double? cout;
  final DateTime? finDelaiAttente;
  final DateTime? dateRappel;
  final bool rappelFait;

  String? get sujetType => animalId != null
      ? 'animal'
      : porteeId != null
          ? 'portee'
          : lotId != null
              ? 'lot'
              : batimentId != null
                  ? 'batiment'
                  : null;
  String? get sujetId => animalId ?? porteeId ?? lotId ?? batimentId;
  bool get rappelAFaire => dateRappel != null && !rappelFait;

  factory Intervention.depuisJson(Map<String, dynamic> j) => Intervention(
        id: j['id'] as String,
        date: DateTime.parse(j['date_intervention'] as String),
        typeCode: j['type_code'] as String,
        nbSujets: (j['nb_sujets'] as num?)?.toInt() ?? 1,
        intervenantId: j['intervenant_id'] as String,
        animalId: j['animal_id'] as String?,
        porteeId: j['portee_id'] as String?,
        lotId: j['lot_id'] as String?,
        batimentId: j['batiment_id'] as String?,
        produitId: j['produit_id'] as String?,
        quantiteProduit: (j['quantite_produit'] as num?)?.toDouble(),
        dose: j['dose'] as String?,
        symptomes: j['symptomes'] as String?,
        diagnostic: j['diagnostic'] as String?,
        cout: (j['cout'] as num?)?.toDouble(),
        finDelaiAttente: dateOuNull(j['fin_delai_attente']),
        dateRappel: dateOuNull(j['date_rappel']),
        rappelFait: j['rappel_fait'] as bool? ?? false,
      );
}

/// Personne pouvant intervenir (rpc_intervenants, sans salaire).
class Intervenant {
  const Intervenant({required this.id, required this.nom, required this.fonction, this.moi = false});
  final String id;
  final String nom;
  final String fonction;
  final bool moi;

  factory Intervenant.depuisJson(Map<String, dynamic> j) => Intervenant(
        id: j['personnel_id'] as String,
        nom: j['nom_complet'] as String,
        fonction: j['fonction_code'] as String,
        moi: j['moi'] as bool? ?? false,
      );
}

class Batiment {
  const Batiment({required this.id, required this.nom});
  final String id;
  final String nom;
}

/// Investigation de mortalité.
class Investigation {
  const Investigation({
    required this.id,
    required this.code,
    required this.ouverteLe,
    required this.perimetre,
    required this.statut,
    required this.responsableId,
    this.lotId,
    this.porteeId,
    this.batimentId,
    this.alerteId,
    this.hypotheses,
    this.examens,
    this.causeRetenue,
    this.conclusion,
    this.closeLe,
  });

  final String id;
  final String code;
  final DateTime ouverteLe;
  final String perimetre; // lot, portee, batiment, ferme
  final String statut; // ouverte, en_cours, close
  final String responsableId;
  final String? lotId;
  final String? porteeId;
  final String? batimentId;
  final String? alerteId;
  final String? hypotheses;
  final String? examens;
  final String? causeRetenue;
  final String? conclusion;
  final DateTime? closeLe;

  bool get close => statut == 'close';

  factory Investigation.depuisJson(Map<String, dynamic> j) => Investigation(
        id: j['id'] as String,
        code: j['code'] as String,
        ouverteLe: DateTime.parse(j['ouverte_le'] as String),
        perimetre: j['perimetre'] as String,
        statut: j['statut'] as String,
        responsableId: j['responsable_id'] as String,
        lotId: j['lot_id'] as String?,
        porteeId: j['portee_id'] as String?,
        batimentId: j['batiment_id'] as String?,
        alerteId: j['alerte_id'] as String?,
        hypotheses: j['hypotheses'] as String?,
        examens: j['examens'] as String?,
        causeRetenue: j['cause_retenue_code'] as String?,
        conclusion: j['conclusion'] as String?,
        closeLe: dateOuNull(j['close_le']),
      );
}

class ActionCorrective {
  const ActionCorrective({
    required this.id,
    required this.investigationId,
    required this.description,
    required this.responsableId,
    required this.echeance,
    required this.statut,
    this.faiteLe,
    this.resultat,
  });
  final String id;
  final String investigationId;
  final String description;
  final String responsableId;
  final DateTime echeance;
  final String statut; // a_faire, en_cours, faite, abandonnee
  final DateTime? faiteLe;
  final String? resultat;

  bool get terminee => statut == 'faite' || statut == 'abandonnee';

  factory ActionCorrective.depuisJson(Map<String, dynamic> j) => ActionCorrective(
        id: j['id'] as String,
        investigationId: j['investigation_id'] as String,
        description: j['description'] as String,
        responsableId: j['responsable_id'] as String,
        echeance: DateTime.parse(j['echeance'] as String),
        statut: j['statut'] as String,
        faiteLe: dateOuNull(j['faite_le']),
        resultat: j['resultat'] as String?,
      );
}

/// Décès rattaché à une investigation.
class Deces {
  const Deces({required this.id, required this.date, required this.quantite, required this.cause, this.lotId, this.porteeId, this.animalId});
  final String id;
  final DateTime date;
  final int quantite;
  final String cause;
  final String? lotId;
  final String? porteeId;
  final String? animalId;

  factory Deces.depuisJson(Map<String, dynamic> j) => Deces(
        id: j['id'] as String,
        date: DateTime.parse(j['date_deces'] as String),
        quantite: (j['quantite'] as num).toInt(),
        cause: j['cause_code'] as String,
        lotId: j['lot_id'] as String?,
        porteeId: j['portee_id'] as String?,
        animalId: j['animal_id'] as String?,
      );
}

// ---------------------------------------------------------------------
// Libellés
// ---------------------------------------------------------------------

const libellesCategories = {
  'aliment': 'Aliment',
  'medicament': 'Médicament',
  'vaccin': 'Vaccin',
  'vitamine': 'Vitamine',
  'desinfectant': 'Désinfectant',
  'consommable': 'Consommable',
  'materiel': 'Matériel',
};

const libellesMouvements = {
  'entree': 'Entrée (achat)',
  'distribution': 'Distribution',
  'traitement': 'Soin',
  'ajustement_plus': 'Inventaire (+)',
  'ajustement_moins': 'Inventaire (−)',
  'perte': 'Perte',
};

const libellesCibles = {
  'reproducteurs': 'Reproducteurs',
  'maternite': 'Maternité',
  'engraissement': 'Engraissement',
  'lot': 'Un lot',
  'batiment': 'Un bâtiment',
};

const libellesMoments = {'matin': 'Matin', 'soir': 'Soir', 'journee': 'Journée'};

const libellesPerimetres = {'lot': 'Lot', 'portee': 'Portée', 'batiment': 'Bâtiment', 'ferme': 'Toute la ferme'};

const libellesStatutsInvestigation = {'ouverte': 'Ouverte', 'en_cours': 'En cours', 'close': 'Close'};

const libellesStatutsAction = {'a_faire': 'À faire', 'en_cours': 'En cours', 'faite': 'Faite', 'abandonnee': 'Abandonnée'};

// ---------------------------------------------------------------------
// Droits (reprennent les groupes de rôles de la base)
// ---------------------------------------------------------------------

const _sante = {'proprietaire', 'administrateur', 'responsable_elevage', 'animalier', 'agent_sante'};
const _responsables = {'proprietaire', 'administrateur', 'responsable_elevage'};
const _investigation = {'proprietaire', 'administrateur', 'responsable_elevage', 'agent_sante'};
const _finances = {'proprietaire', 'administrateur', 'responsable_elevage', 'comptable'};

bool peutSoigner(String role) => _sante.contains(role);
bool peutMouvementerStock(String role) => _sante.contains(role); // ration, perte
bool peutFaireInventaire(String role) => _responsables.contains(role); // inventaire, nouveau produit
bool peutInvestiguer(String role) => _investigation.contains(role);
bool peutAcheter(String role) => _finances.contains(role); // achat = dépense

// ---------------------------------------------------------------------
// Aides pures (testées)
// ---------------------------------------------------------------------

/// Nombre lisible : 46 → « 46 », 2.5 → « 2,5 », 1.125 → « 1,13 ».
String nombreTexte(double v) {
  final t = v.toStringAsFixed(2).replaceAll('.', ',');
  return t.contains(',') ? t.replaceAll(RegExp(r',?0+$'), '') : t;
}

/// Unité lisible et accordée : dose(s), comprimé(s), sachet(s), pièce(s).
String uniteTexte(String unite, double quantite) {
  final pluriel = quantite.abs() >= 2;
  return switch (unite) {
    'dose' => pluriel ? 'doses' : 'dose',
    'comprime' => pluriel ? 'comprimés' : 'comprimé',
    'sachet' => pluriel ? 'sachets' : 'sachet',
    'piece' => pluriel ? 'pièces' : 'pièce',
    'sac' => pluriel ? 'sacs' : 'sac',
    _ => unite,
  };
}

String quantiteTexte(double q, String unite) => '${nombreTexte(q)} ${uniteTexte(unite, q)}';

/// Stock d'un produit, avec son équivalent en unité d'achat : « 46 kg (1,84 sac) ».
String stockTexte(Produit p) {
  final base = quantiteTexte(p.quantite, p.uniteStock);
  if (p.uniteAchat == null || p.facteurAchat == null || p.facteurAchat! <= 0 || p.quantite <= 0) return base;
  final n = p.quantite / p.facteurAchat!;
  return '$base (${quantiteTexte(n, p.uniteAchat!)})';
}

enum EtatStock { rupture, bas, ok }

EtatStock etatStock(Produit p) => p.quantite <= 0
    ? EtatStock.rupture
    : p.sousSeuil
        ? EtatStock.bas
        : EtatStock.ok;

/// Catégorie de dépense d'un achat de produit.
String categorieDepense(String categorieProduit) => switch (categorieProduit) {
      'aliment' => 'aliments',
      'medicament' || 'vaccin' || 'vitamine' || 'desinfectant' => 'sante',
      _ => 'materiel',
    };

/// Quantité en unité de stock (1 sac → 25 kg).
double enUniteStock(Produit p, double quantite, String unite) =>
    p.uniteAchat != null && unite == p.uniteAchat && p.facteurAchat != null ? quantite * p.facteurAchat! : quantite;

/// Produits à afficher en premier : rupture, puis stock bas, puis par nom.
List<Produit> trierProduits(Iterable<Produit> produits) {
  final l = produits.toList();
  l.sort((a, b) {
    final e = etatStock(a).index.compareTo(etatStock(b).index);
    return e != 0 ? e : a.nom.toLowerCase().compareTo(b.nom.toLowerCase());
  });
  return l;
}

/// Lot de fabrication à utiliser en premier (FEFO : non périmé, péremption la plus proche, non vide).
LotFabrication? lotAUtiliser(Iterable<LotFabrication> lots, DateTime jour) {
  final j = DateTime(jour.year, jour.month, jour.day);
  final valides = lots.where((l) => l.quantite > 0 && (l.peremption == null || !l.peremption!.isBefore(j))).toList()
    ..sort((a, b) => (a.peremption ?? DateTime(9999)).compareTo(b.peremption ?? DateTime(9999)));
  return valides.firstOrNull;
}

/// Rappels de soin à faire, les plus urgents d'abord.
List<Intervention> rappelsAFaire(Iterable<Intervention> soins) =>
    soins.where((s) => s.rappelAFaire).toList()..sort((a, b) => a.dateRappel!.compareTo(b.dateRappel!));

/// Délais d'attente en cours : dernier soin de chaque sujet dont la fin n'est pas passée.
List<Intervention> delaisEnCours(Iterable<Intervention> soins, DateTime jour) {
  final j = DateTime(jour.year, jour.month, jour.day);
  final parSujet = <String, Intervention>{};
  for (final s in soins) {
    if (s.finDelaiAttente == null || s.finDelaiAttente!.isBefore(j) || s.sujetId == null) continue;
    final cle = '${s.sujetType}:${s.sujetId}';
    final actuel = parSujet[cle];
    if (actuel == null || s.finDelaiAttente!.isAfter(actuel.finDelaiAttente!)) parSujet[cle] = s;
  }
  return parSujet.values.toList()..sort((a, b) => a.finDelaiAttente!.compareTo(b.finDelaiAttente!));
}

/// Jours entre aujourd'hui et une date (négatif = passée).
int joursAvant(DateTime date, DateTime jour) =>
    DateTime.utc(date.year, date.month, date.day).difference(DateTime.utc(jour.year, jour.month, jour.day)).inDays;

// ---------------------------------------------------------------------
// Lectures
// ---------------------------------------------------------------------

final produitsProvider = FutureProvider.family<List<Produit>, String>((ref, fermeId) async {
  final client = ref.watch(supabaseProvider);
  final resultats = await Future.wait<List<Map<String, dynamic>>>([
    client
        .from('produits')
        .select('id, nom, categorie, destination, unite_stock, unite_achat, facteur_achat, seuil_min, '
            'suivi_peremption, delai_attente_jours, stockable, actif')
        .eq('ferme_id', fermeId)
        .isFilter('annule_le', null)
        .order('nom'),
    client
        .from('v_stock')
        .select('produit_id, quantite, cout_moyen, consommation_jour_7j, jours_restants, sous_seuil')
        .eq('ferme_id', fermeId),
  ]);
  final stock = {for (final s in resultats[1]) s['produit_id'] as String: s};
  return resultats[0].map((p) => Produit.depuisJson(p, stock[p['id']])).toList();
});

final lotsFabricationProvider = FutureProvider.family<List<LotFabrication>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('v_stock_lots')
      .select('lot_fabrication_id, produit_id, numero_lot, date_peremption, quantite')
      .eq('ferme_id', fermeId)
      .order('date_peremption');
  return lignes.map(LotFabrication.depuisJson).toList();
});

final mouvementsProduitProvider = FutureProvider.family<List<MouvementStock>, String>((ref, produitId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('mouvements_stock')
      .select('id, date_mouvement, type, quantite, cible, moment, motif, valeur')
      .eq('produit_id', produitId)
      .isFilter('annule_le', null)
      .order('date_mouvement', ascending: false)
      .order('cree_le', ascending: false)
      .limit(100);
  return lignes.map(MouvementStock.depuisJson).toList();
});

final interventionsProvider = FutureProvider.family<List<Intervention>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('interventions_sanitaires')
      .select('id, date_intervention, type_code, nb_sujets, intervenant_id, animal_id, portee_id, lot_id, batiment_id, '
          'produit_id, quantite_produit, dose, symptomes, diagnostic, cout, fin_delai_attente, date_rappel, rappel_fait')
      .eq('ferme_id', fermeId)
      .isFilter('annule_le', null)
      .order('date_intervention', ascending: false)
      .order('cree_le', ascending: false)
      .limit(500);
  return lignes.map(Intervention.depuisJson).toList();
});

final intervenantsProvider = FutureProvider.family<List<Intervenant>, String>((ref, fermeId) async {
  final lignes = await ref.watch(supabaseProvider).rpc('rpc_intervenants', params: {'p_ferme_id': fermeId});
  return (lignes as List).map((l) => Intervenant.depuisJson(Map<String, dynamic>.from(l as Map))).toList();
});

final batimentsProvider = FutureProvider.family<List<Batiment>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('batiments')
      .select('id, nom')
      .eq('ferme_id', fermeId)
      .eq('actif', true)
      .isFilter('annule_le', null)
      .order('nom');
  return lignes.map((b) => Batiment(id: b['id'] as String, nom: b['nom'] as String)).toList();
});

final investigationsProvider = FutureProvider.family<List<Investigation>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('investigations_mortalite')
      .select('id, code, ouverte_le, perimetre, statut, responsable_id, lot_id, portee_id, batiment_id, alerte_id, '
          'hypotheses, examens, cause_retenue_code, conclusion, close_le')
      .eq('ferme_id', fermeId)
      .isFilter('annule_le', null)
      .order('ouverte_le', ascending: false)
      .order('code', ascending: false);
  return lignes.map(Investigation.depuisJson).toList();
});

final actionsCorrectivesProvider = FutureProvider.family<List<ActionCorrective>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('actions_correctives')
      .select('id, investigation_id, description, responsable_id, echeance, statut, faite_le, resultat')
      .eq('ferme_id', fermeId)
      .isFilter('annule_le', null)
      .order('echeance');
  return lignes.map(ActionCorrective.depuisJson).toList();
});

/// Décès rattachés à une investigation.
final decesInvestigationProvider = FutureProvider.family<List<Deces>, String>((ref, investigationId) async {
  final client = ref.watch(supabaseProvider);
  final liens = await client.from('investigation_mortalites').select('mortalite_id').eq('investigation_id', investigationId);
  final ids = liens.map((l) => l['mortalite_id'] as String).toList();
  if (ids.isEmpty) return const [];
  final lignes = await client
      .from('mortalites')
      .select('id, date_deces, quantite, cause_code, lot_id, portee_id, animal_id')
      .inFilter('id', ids)
      .order('date_deces', ascending: false);
  return lignes.map(Deces.depuisJson).toList();
});

/// Après une saisie de santé ou de stock.
Future<void> rafraichirSanteStock(WidgetRef ref, String fermeId) async {
  ref.invalidate(produitsProvider(fermeId));
  ref.invalidate(lotsFabricationProvider(fermeId));
  ref.invalidate(mouvementsProduitProvider);
  ref.invalidate(interventionsProvider(fermeId));
  ref.invalidate(investigationsProvider(fermeId));
  ref.invalidate(actionsCorrectivesProvider(fermeId));
  ref.invalidate(decesInvestigationProvider);
  ref.invalidate(distributionsProvider(fermeId));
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

/// Soin. [soin] suit le format de rpc_enregistrer_intervention (clés absentes = non renseignées).
Future<Map<String, dynamic>> enregistrerSoin(SupabaseClient c,
        {required String operationId, required String fermeId, required Map<String, dynamic> soin}) async =>
    _map(await c.rpc('rpc_enregistrer_intervention',
        params: {'p_operation_id': operationId, 'p_ferme_id': fermeId, 'p_soin': soin}));

/// Ration, inventaire ou perte (rpc_mouvement_stock).
Future<Map<String, dynamic>> mouvementStock(SupabaseClient c,
        {required String operationId, required String fermeId, required String mode, required Map<String, dynamic> donnees}) async =>
    _map(await c.rpc('rpc_mouvement_stock',
        params: {'p_operation_id': operationId, 'p_ferme_id': fermeId, 'p_mode': mode, 'p_donnees': donnees}));

/// Achat d'un produit : une dépense d'une ligne, qui crée l'entrée en stock.
Future<Map<String, dynamic>> enregistrerAchat(SupabaseClient c,
        {required String operationId,
        required String fermeId,
        required Produit produit,
        required DateTime date,
        required double quantite,
        required String unite,
        required double montant,
        String? numeroLot,
        DateTime? peremption,
        String? reference}) async =>
    _map(await c.rpc('rpc_enregistrer_depense', params: {
      'p_operation_id': operationId,
      'p_ferme_id': fermeId,
      'p_depense': {
        'date_depense': dateIso(date),
        'reference_facture': ?reference,
        'lignes': [
          {
            'categorie_code': categorieDepense(produit.categorie),
            'produit_id': produit.id,
            'quantite': quantite,
            'unite': unite,
            'montant': montant,
            'numero_lot': ?numeroLot,
            if (peremption != null) 'date_peremption': dateIso(peremption),
          }
        ],
      },
    }));

/// Nouveau produit (écriture directe, autorisée par la base aux responsables).
Future<void> creerProduit(SupabaseClient c, {required String fermeId, required Map<String, dynamic> produit}) async {
  await c.from('produits').insert({...produit, 'ferme_id': fermeId});
}

Future<Map<String, dynamic>> ouvrirInvestigationRpc(SupabaseClient c,
        {required String operationId, required String fermeId, required Map<String, dynamic> donnees}) async =>
    _map(await c.rpc('rpc_ouvrir_investigation',
        params: {'p_operation_id': operationId, 'p_ferme_id': fermeId, 'p_donnees': donnees}));

Future<Map<String, dynamic>> suivreInvestigation(SupabaseClient c,
        {required String operationId,
        required String fermeId,
        required String investigationId,
        String? hypotheses,
        String? examens}) async =>
    _map(await c.rpc('rpc_suivre_investigation', params: {
      'p_operation_id': operationId,
      'p_ferme_id': fermeId,
      'p_investigation_id': investigationId,
      'p_hypotheses': hypotheses,
      'p_examens': examens,
    }));

Future<Map<String, dynamic>> cloturerInvestigation(SupabaseClient c,
        {required String operationId,
        required String fermeId,
        required String investigationId,
        required String cause,
        required String conclusion,
        required DateTime date}) async =>
    _map(await c.rpc('rpc_cloturer_investigation', params: {
      'p_operation_id': operationId,
      'p_ferme_id': fermeId,
      'p_investigation_id': investigationId,
      'p_cause_code': cause,
      'p_conclusion': conclusion,
      'p_date': dateIso(date),
    }));

Future<Map<String, dynamic>> ajouterActionCorrective(SupabaseClient c,
        {required String operationId, required String fermeId, required Map<String, dynamic> donnees}) async =>
    _map(await c.rpc('rpc_ajouter_action_corrective',
        params: {'p_operation_id': operationId, 'p_ferme_id': fermeId, 'p_donnees': donnees}));

Future<Map<String, dynamic>> suivreActionCorrective(SupabaseClient c,
        {required String operationId,
        required String fermeId,
        required String actionId,
        required String statut,
        String? resultat,
        DateTime? date}) async =>
    _map(await c.rpc('rpc_suivre_action_corrective', params: {
      'p_operation_id': operationId,
      'p_ferme_id': fermeId,
      'p_action_id': actionId,
      'p_statut': statut,
      'p_resultat': resultat,
      'p_date': date == null ? null : dateIso(date),
    }));

/// Libellé d'un sujet (lot, portée, animal, bâtiment) à partir des listes déjà chargées.
String libelleSujet(
  String? type,
  String? id, {
  List<LotVue> lots = const [],
  List<PorteeVue> portees = const [],
  List<Animal> animaux = const [],
  List<Batiment> batiments = const [],
}) {
  if (type == null || id == null) return 'Ferme';
  return switch (type) {
    'lot' => 'Lot ${lots.where((l) => l.id == id).firstOrNull?.code ?? '?'}',
    'portee' => 'Portée ${portees.where((p) => p.id == id).firstOrNull?.code ?? '?'}',
    'animal' => animaux.where((a) => a.id == id).firstOrNull?.code ?? 'Animal ?',
    'batiment' => batiments.where((b) => b.id == id).firstOrNull?.nom ?? 'Bâtiment ?',
    _ => type,
  };
}

// ---------------------------------------------------------------------
// Aliments servis (distributions de granulés)
// ---------------------------------------------------------------------

/// Aliment servi : mouvement de stock « distribution ».
class Distribution {
  const Distribution({
    required this.id,
    required this.date,
    required this.produitId,
    required this.quantite,
    required this.creeLe,
    this.cible,
    this.lotId,
    this.moment,
    this.valeur,
    this.creePar,
  });

  final String id;
  final DateTime date;
  final String produitId;
  final double quantite; // en unité de stock (kg)
  final DateTime creeLe;
  final String? cible;
  final String? lotId;
  final String? moment; // matin, soir, journee
  final double? valeur;
  final String? creePar;

  factory Distribution.depuisJson(Map<String, dynamic> j) => Distribution(
        id: j['id'] as String,
        date: DateTime.parse(j['date_mouvement'] as String),
        produitId: j['produit_id'] as String,
        quantite: (j['quantite'] as num).toDouble(),
        creeLe: DateTime.parse(j['cree_le'] as String).toLocal(),
        cible: j['cible'] as String?,
        lotId: j['lot_id'] as String?,
        moment: j['moment'] as String?,
        valeur: (j['valeur'] as num?)?.toDouble(),
        creePar: j['cree_par'] as String?,
      );
}

/// Une journée d'aliments servis : distributions et total par produit.
class JourneeAliments {
  JourneeAliments(this.jour, this.distributions);
  final DateTime jour;
  final List<Distribution> distributions;

  Map<String, double> get totalParProduit {
    final t = <String, double>{};
    for (final d in distributions) {
      t[d.produitId] = (t[d.produitId] ?? 0) + d.quantite;
    }
    return t;
  }

  double get valeur => distributions.fold<double>(0, (s, d) => s + (d.valeur ?? 0));
}

const _ordreMoments = {'matin': 0, 'journee': 1, 'soir': 2};

/// Regroupe les distributions par jour (plus récent d'abord) ; dans un jour : matin, journée, soir.
List<JourneeAliments> grouperParJour(Iterable<Distribution> distributions) {
  final parJour = <DateTime, List<Distribution>>{};
  for (final d in distributions) {
    parJour.putIfAbsent(DateTime(d.date.year, d.date.month, d.date.day), () => []).add(d);
  }
  final jours = parJour.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final j in jours)
      JourneeAliments(
          j,
          parJour[j]!
            ..sort((a, b) {
              final m = (_ordreMoments[a.moment] ?? 1).compareTo(_ordreMoments[b.moment] ?? 1);
              return m != 0 ? m : a.creeLe.compareTo(b.creeLe);
            })),
  ];
}

/// Annulation possible depuis l'application : responsable, ou auteur de la saisie dans les 24 h
/// (même règle que la base, qui reste seule juge).
bool peutAnnulerDistribution(Distribution d, String role, String? moi, DateTime maintenant) =>
    peutFaireInventaire(role) ||
    role == 'comptable' ||
    (moi != null && d.creePar == moi && maintenant.difference(d.creeLe) < const Duration(hours: 24));

/// Aliments servis des 30 derniers jours.
final distributionsProvider = FutureProvider.family<List<Distribution>, String>((ref, fermeId) async {
  final depuis = DateTime.now().subtract(const Duration(days: 30));
  final lignes = await ref
      .watch(supabaseProvider)
      .from('mouvements_stock')
      .select('id, date_mouvement, produit_id, quantite, cible, lot_id, moment, valeur, cree_le, cree_par')
      .eq('ferme_id', fermeId)
      .eq('type', 'distribution')
      .isFilter('annule_le', null)
      .gte('date_mouvement', dateIso(depuis))
      .order('date_mouvement', ascending: false)
      .order('cree_le', ascending: false);
  return lignes.map(Distribution.depuisJson).toList();
});

/// Annule une saisie erronée (rien n'est effacé : la ligne est marquée annulée, avec le motif).
Future<Map<String, dynamic>> annulerMouvementStock(SupabaseClient c,
        {required String operationId, required String mouvementId, required String motif}) async =>
    _map(await c.rpc('rpc_annuler_operation', params: {
      'p_operation_id': operationId,
      'p_objet_type': 'mouvement_stock',
      'p_objet_id': mouvementId,
      'p_motif': motif,
    }));
