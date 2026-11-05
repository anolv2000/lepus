// Reproduction : reproducteurs, saillies, portées (lecture) et saisies (fonctions RPC).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app/session.dart';
import 'depots.dart';
import '../i18n/i18n.dart';

// ---------------------------------------------------------------------
// Modèles
// ---------------------------------------------------------------------

/// Reproducteur actif (table animaux + couleur de boucle + race + statut reproductif).
class Animal {
  const Animal({
    required this.id,
    required this.code,
    required this.sexe,
    required this.dateNaissance,
    this.naissanceEstimee = false,
    this.couleurNom,
    this.couleurHex,
    this.raceNom,
    this.raceId,
    this.robe,
    this.statutReproductif,
    this.lapereauxSousMere,
    this.derniereSaillieId,
    this.palpationSuggeree,
    this.miseBasSuggeree,
  });

  final String id;
  final String code;
  final String sexe; // M, F
  final DateTime dateNaissance;
  final bool naissanceEstimee;
  final String? couleurNom;
  final String? couleurHex;
  final String? raceNom;
  final String? raceId;
  final String? robe;
  final String? statutReproductif; // vide, saillie, gestante, allaitante (femelles)
  final int? lapereauxSousMere;
  final String? derniereSaillieId;
  final DateTime? palpationSuggeree;
  final DateTime? miseBasSuggeree;

  bool get estFemelle => sexe == 'F';
  Color? get couleur => couleurDepuisHex(couleurHex);

  factory Animal.depuisJson(Map<String, dynamic> a, {Map<String, dynamic>? couleur, String? race, Map<String, dynamic>? statut}) =>
      Animal(
        id: a['id'] as String,
        code: a['code'] as String,
        sexe: a['sexe'] as String,
        dateNaissance: DateTime.parse(a['date_naissance'] as String),
        naissanceEstimee: (a['date_naissance_estimee'] as bool?) ?? false,
        couleurNom: couleur?['nom'] as String?,
        couleurHex: couleur?['couleur_affichage'] as String?,
        raceNom: race,
        raceId: a['race_id'] as String?,
        robe: a['robe'] as String?,
        statutReproductif: statut?['statut_reproductif'] as String?,
        lapereauxSousMere: (statut?['lapereaux_sous_mere'] as num?)?.toInt(),
        derniereSaillieId: statut?['derniere_saillie_id'] as String?,
        palpationSuggeree: dateOuNull(statut?['date_palpation_suggeree']),
        miseBasSuggeree: dateOuNull(statut?['date_mise_bas_suggeree']),
      );
}

/// Saillie vue par la base (v_saillies) : dates suggérées et issue.
class SaillieVue {
  const SaillieVue({
    required this.id,
    required this.femelleId,
    required this.maleId,
    required this.dateSaillie,
    required this.issue,
    this.datePalpation,
    this.resultat,
    this.palpationSuggeree,
    this.miseBasSuggeree,
    this.porteeId,
    this.miseBasReelle,
    this.dureeGestation,
  });

  final String id;
  final String femelleId;
  final String maleId;
  final DateTime dateSaillie;
  final String issue; // en_attente_palpation, gestante, palpation_negative, echec, mise_bas
  final DateTime? datePalpation;
  final String? resultat; // positive, negative, douteuse
  final DateTime? palpationSuggeree;
  final DateTime? miseBasSuggeree;
  final String? porteeId;
  final DateTime? miseBasReelle;
  final int? dureeGestation;

  factory SaillieVue.depuisJson(Map<String, dynamic> j) => SaillieVue(
        id: j['saillie_id'] as String,
        femelleId: j['femelle_id'] as String,
        maleId: j['male_id'] as String,
        dateSaillie: DateTime.parse(j['date_saillie'] as String),
        issue: j['issue'] as String,
        datePalpation: dateOuNull(j['date_palpation']),
        resultat: j['resultat_palpation'] as String?,
        palpationSuggeree: dateOuNull(j['date_palpation_suggeree']),
        miseBasSuggeree: dateOuNull(j['date_mise_bas_suggeree']),
        porteeId: j['portee_id'] as String?,
        miseBasReelle: dateOuNull(j['date_mise_bas_reelle']),
        dureeGestation: (j['duree_gestation_reelle'] as num?)?.toInt(),
      );
}

/// Portée et son effectif (v_effectif_portee).
class PorteeVue {
  const PorteeVue({
    required this.id,
    required this.code,
    required this.mereId,
    required this.dateNaissance,
    required this.nesVivants,
    required this.nesMorts,
    required this.effectif,
    required this.statut,
    this.morts = 0,
    this.sevres = 0,
  });

  final String id;
  final String code;
  final String mereId;
  final DateTime dateNaissance;
  final int nesVivants;
  final int nesMorts;
  final int effectif;
  final String statut; // allaitement, sevree, perdue
  final int morts; // morts sous la mère (après la naissance)
  final int sevres;

  factory PorteeVue.depuisJson(Map<String, dynamic> j) => PorteeVue(
        id: j['portee_id'] as String,
        code: j['code'] as String,
        mereId: j['mere_id'] as String,
        dateNaissance: DateTime.parse(j['date_naissance'] as String),
        nesVivants: (j['nes_vivants'] as num).toInt(),
        nesMorts: (j['nes_morts'] as num).toInt(),
        effectif: (j['effectif'] as num).toInt(),
        statut: j['statut'] as String,
        morts: (j['morts'] as num?)?.toInt() ?? 0,
        sevres: (j['sevres'] as num?)?.toInt() ?? 0,
      );
}

// ---------------------------------------------------------------------
// Aides (pures, testées)
// ---------------------------------------------------------------------

DateTime? dateOuNull(Object? v) => v == null ? null : DateTime.parse(v as String);

String dateIso(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

DateFormat get _dateCourte => formatDate('d MMM yyyy', 'MMM d, yyyy');
String dateFr(DateTime? d) => d == null ? '' : _dateCourte.format(d);

Color? couleurDepuisHex(String? hex) {
  if (hex == null || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(hex)) return null;
  return Color(int.parse('FF${hex.substring(1)}', radix: 16));
}

/// Âge lisible : « 3 sem. », « 5 mois », « 1 an 2 mois ».
String ageTexte(DateTime naissance, DateTime maintenant) {
  final jours = maintenant.difference(naissance).inDays;
  if (jours < 0) return '';
  if (jours < 60) return '${(jours / 7).floor()} sem.';
  var mois = (maintenant.year - naissance.year) * 12 + maintenant.month - naissance.month;
  if (maintenant.day < naissance.day) mois--;
  if (mois < 12) return '$mois mois';
  final ans = mois ~/ 12, reste = mois % 12;
  return '$ans an${ans > 1 ? 's' : ''}${reste > 0 ? ' $reste mois' : ''}';
}

const libellesStatut = {
  'vide': 'Vide',
  'saillie': 'Saillie, à palper',
  'gestante': 'Gestante',
  'allaitante': 'Allaitante',
};

const libellesIssue = {
  'en_attente_palpation': 'À palper',
  'gestante': 'Gestante',
  'palpation_negative': 'Palpation négative',
  'echec': 'Pas de mise bas',
  'mise_bas': 'Mise bas',
};

enum SectionReproduction { aPalper, gestantes, aVerifier, misesBas }

/// Saillies regroupées pour l'écran Reproduction.
/// Mises bas : celles des [joursMisesBas] derniers jours.
Map<SectionReproduction, List<SaillieVue>> regrouperSaillies(List<SaillieVue> saillies, DateTime maintenant,
    {int joursMisesBas = 30}) {
  final g = {for (final s in SectionReproduction.values) s: <SaillieVue>[]};
  final limite = maintenant.subtract(Duration(days: joursMisesBas));
  for (final s in saillies) {
    switch (s.issue) {
      case 'en_attente_palpation':
        g[SectionReproduction.aPalper]!.add(s);
      case 'gestante':
        g[SectionReproduction.gestantes]!.add(s);
      case 'echec':
        g[SectionReproduction.aVerifier]!.add(s);
      case 'mise_bas':
        if (s.miseBasReelle != null && !s.miseBasReelle!.isBefore(limite)) g[SectionReproduction.misesBas]!.add(s);
    }
  }
  int parDate(DateTime? a, DateTime? b) => (a ?? DateTime(2100)).compareTo(b ?? DateTime(2100));
  g[SectionReproduction.aPalper]!.sort((a, b) => parDate(a.palpationSuggeree, b.palpationSuggeree));
  g[SectionReproduction.gestantes]!.sort((a, b) => parDate(a.miseBasSuggeree, b.miseBasSuggeree));
  g[SectionReproduction.aVerifier]!.sort((a, b) => a.dateSaillie.compareTo(b.dateSaillie));
  g[SectionReproduction.misesBas]!.sort((a, b) => parDate(b.miseBasReelle, a.miseBasReelle));
  return g;
}

/// Code d'erreur stable renvoyé par la base (« FEMELLE_TROP_JEUNE: … »).
String? codeErreur(Object erreur) {
  String brut;
  try {
    brut = ((erreur as dynamic).message as Object?)?.toString() ?? erreur.toString();
  } catch (_) {
    brut = erreur.toString();
  }
  return RegExp(r'^([A-Z][A-Z0-9_]+):').firstMatch(brut.trim())?.group(1);
}

/// Refus que l'utilisateur peut lever en donnant un motif (tracé dans la base).
const codesDerogeables = {
  'FEMELLE_TROP_JEUNE',
  'MALE_TROP_JEUNE',
  'GESTATION_EN_COURS',
  'GESTATION_HORS_FENETRE',
  'PALPATION_NEGATIVE',
};

// ---------------------------------------------------------------------
// Lectures
// ---------------------------------------------------------------------

/// Reproducteurs actifs de la ferme, triés par code.
final animauxProvider = FutureProvider.family<List<Animal>, String>((ref, fermeId) async {
  final client = ref.watch(supabaseProvider);
  final resultats = await Future.wait<List<Map<String, dynamic>>>([
    client
        .from('animaux')
        .select('id, code, sexe, date_naissance, date_naissance_estimee, couleur_boucle_id, race_id, robe')
        .eq('ferme_id', fermeId)
        .eq('statut', 'actif')
        .isFilter('annule_le', null),
    client.from('couleurs_boucle').select('id, nom, couleur_affichage').eq('ferme_id', fermeId),
    client.from('races').select('id, nom'),
    client
        .from('v_statut_femelle')
        .select('animal_id, statut_reproductif, derniere_saillie_id, date_palpation_suggeree, '
            'date_mise_bas_suggeree, lapereaux_sous_mere')
        .eq('ferme_id', fermeId),
  ]);
  final couleurs = {for (final c in resultats[1]) c['id'] as String: c};
  final races = {for (final r in resultats[2]) r['id'] as String: r['nom'] as String};
  final statuts = {for (final s in resultats[3]) s['animal_id'] as String: s};
  return resultats[0]
      .map((a) => Animal.depuisJson(a,
          couleur: couleurs[a['couleur_boucle_id']], race: races[a['race_id']], statut: statuts[a['id']]))
      .toList()
    ..sort((a, b) => a.code.compareTo(b.code));
});

/// Saillies de la ferme (plus récentes d'abord).
final sailliesProvider = FutureProvider.family<List<SaillieVue>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('v_saillies')
      .select()
      .eq('ferme_id', fermeId)
      .order('date_saillie', ascending: false)
      .limit(500);
  return lignes.map(SaillieVue.depuisJson).toList();
});

/// Portées de la ferme avec leur effectif.
final porteesProvider = FutureProvider.family<List<PorteeVue>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('v_effectif_portee')
      .select('portee_id, code, mere_id, date_naissance, nes_vivants, nes_morts, effectif, statut, morts, sevres')
      .eq('ferme_id', fermeId)
      .order('date_naissance', ascending: false);
  return lignes.map(PorteeVue.depuisJson).toList();
});

/// Après une saisie : tout ce qui en dépend est relu, et les alertes recalculées.
Future<void> rafraichirReproduction(WidgetRef ref, String fermeId) async {
  ref.invalidate(animauxProvider(fermeId));
  ref.invalidate(sailliesProvider(fermeId));
  ref.invalidate(porteesProvider(fermeId));
  try {
    await actualiserTout(ref, fermeId);
  } catch (_) {
    // l'actualisation des alertes n'est pas indispensable à la saisie
  }
}

// ---------------------------------------------------------------------
// Saisies (fonctions de la base : contrôles, idempotence, tâches)
// ---------------------------------------------------------------------

Future<Map<String, dynamic>> enregistrerSaillie(
  SupabaseClient client, {
  required String operationId,
  required String fermeId,
  required String femelleId,
  required String maleId,
  required DateTime date,
  String type = 'naturelle',
  String? motifDerogation,
}) async =>
    Map<String, dynamic>.from(await client.rpc('rpc_enregistrer_saillie', params: {
      'p_operation_id': operationId,
      'p_ferme_id': fermeId,
      'p_femelle_id': femelleId,
      'p_male_id': maleId,
      'p_date': dateIso(date),
      'p_type': type,
      'p_motif_derogation': motifDerogation,
    }) as Map);

Future<Map<String, dynamic>> enregistrerPalpation(
  SupabaseClient client, {
  required String operationId,
  required String saillieId,
  required DateTime date,
  required String resultat,
}) async =>
    Map<String, dynamic>.from(await client.rpc('rpc_enregistrer_palpation', params: {
      'p_operation_id': operationId,
      'p_saillie_id': saillieId,
      'p_date': dateIso(date),
      'p_resultat': resultat,
    }) as Map);

Future<Map<String, dynamic>> enregistrerMiseBas(
  SupabaseClient client, {
  required String operationId,
  required String saillieId,
  required DateTime date,
  required int nesVivants,
  required int nesMorts,
  String? motifDerogation,
}) async =>
    Map<String, dynamic>.from(await client.rpc('rpc_enregistrer_mise_bas', params: {
      'p_operation_id': operationId,
      'p_saillie_id': saillieId,
      'p_date': dateIso(date),
      'p_nes_vivants': nesVivants,
      'p_nes_morts': nesMorts,
      'p_motif_derogation': motifDerogation,
    }) as Map);
