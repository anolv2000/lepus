// Paramètres de la ferme : ferme, délais et seuils, boucles et races, bâtiments et cages, listes.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app/session.dart';
import 'depots.dart';
import 'elevage.dart';
import 'reproduction.dart';
import 'sante_stock.dart';

// ---------------------------------------------------------------------
// Modèles
// ---------------------------------------------------------------------

/// Délai ou seuil : valeur standard LEPUS et valeur de la ferme éventuelle.
class ParametreDetail {
  const ParametreDetail({required this.cle, required this.libelle, required this.unite, required this.defaut, this.valeurFerme});
  final String cle;
  final String libelle;
  final String unite; // jours, ratio, lapins
  final double defaut;
  final double? valeurFerme;

  double get valeur => valeurFerme ?? defaut;
  bool get personnalise => valeurFerme != null && valeurFerme != defaut;
}

class RaceVue {
  const RaceVue({required this.id, required this.code, required this.nom, required this.type, required this.standard});
  final String id;
  final String code;
  final String nom;
  final String type; // pure, croisement, locale
  final bool standard;
}

class CouleurDetail {
  const CouleurDetail({required this.id, required this.nom, required this.raceId, required this.actif, this.hex});
  final String id;
  final String nom;
  final String raceId;
  final bool actif;
  final String? hex;
}

class CageVue {
  const CageVue({required this.id, required this.batimentId, required this.code, required this.capacite, required this.actif, this.usage});
  final String id;
  final String batimentId;
  final String code;
  final int capacite;
  final bool actif;
  final String? usage;
}

class BatimentVue {
  const BatimentVue({required this.id, required this.nom, required this.actif, this.type, this.cages = const []});
  final String id;
  final String nom;
  final bool actif;
  final String? type;
  final List<CageVue> cages;
}

class ValeurListeDetail {
  const ValeurListeDetail({
    required this.id,
    required this.liste,
    required this.code,
    required this.libelle,
    required this.standard,
    required this.actif,
  });
  final String id;
  final String liste;
  final String code;
  final String libelle;
  final bool standard;
  final bool actif;
}

// ---------------------------------------------------------------------
// Libellés
// ---------------------------------------------------------------------

/// Groupes d'affichage des paramètres (les clés absentes vont dans « Autres »).
const groupesParametres = <String, List<String>>{
  'Reproduction': ['delai_palpation', 'duree_gestation', 'fenetre_mise_bas_min', 'fenetre_mise_bas_max',
                   'age_min_saillie_femelle', 'age_min_saillie_male'],
  'Portées et croissance': ['age_sevrage', 'intervalle_pesee_portee', 'fraicheur_pesee_croissance', 'tolerance_ecart_poids'],
  'Abattage et congélateur': ['poids_abattage', 'conservation_carcasses'],
  'Alertes de mortalité': ['seuil_mortalite_naissance', 'seuil_mortalite_lot', 'seuil_mortalite_reproducteurs',
                           'seuil_deces_jour_groupe'],
  'Rappels': ['delai_relance_tache', 'delai_alerte_rappel_soin', 'delai_alerte_peremption'],
  'Paie': ['taux_cotisation_salariale', 'taux_impot_salaire'],
};

/// Paramètres rangés par groupe, dans l'ordre ci-dessus.
List<(String, List<ParametreDetail>)> grouperParametres(List<ParametreDetail> parametres) {
  final parCle = {for (final p in parametres) p.cle: p};
  final vus = <String>{};
  final r = <(String, List<ParametreDetail>)>[];
  for (final e in groupesParametres.entries) {
    final l = [for (final c in e.value) ?parCle[c]];
    vus.addAll(e.value);
    if (l.isNotEmpty) r.add((e.key, l));
  }
  final autres = parametres.where((p) => !vus.contains(p.cle)).toList();
  if (autres.isNotEmpty) r.add(('Autres', autres));
  return r;
}

const libellesTypesRace = {'pure': 'Race pure', 'croisement': 'Croisement', 'locale': 'Locale'};
const libellesTypesBatiment = {
  'maternite': 'Maternité',
  'engraissement': 'Engraissement',
  'quarantaine': 'Quarantaine',
  'magasin': 'Magasin',
  'autre': 'Autre',
};
const libellesUsagesCage = {'maternite': 'Maternité', 'male': 'Mâle', 'engraissement': 'Engraissement', 'attente': 'Attente'};

/// Listes auxquelles la ferme peut ajouter ses valeurs.
const listesModifiables = {
  'cause_mortalite': 'Causes de mortalité',
  'type_intervention': 'Types de soin',
  'motif_adoption': 'Motifs d\'adoption',
  'categorie_depense': 'Catégories de dépense',
  'categorie_recette': 'Natures de recette',
  'mode_paiement': 'Modes de paiement',
};

/// Couleurs proposées pour les boucles.
const paletteBoucles = <String, String>{
  'Jaune': '#E8C547',
  'Bleu': '#1E5AA8',
  'Vert': '#2E7D32',
  'Rouge': '#C62828',
  'Orange': '#EF6C00',
  'Violet': '#6A1B9A',
  'Rose': '#D81B60',
  'Blanc': '#F5F5F5',
  'Noir': '#212121',
  'Gris': '#757575',
  'Marron': '#6D4C41',
  'Turquoise': '#00897B',
};

// ---------------------------------------------------------------------
// Aides pures (testées)
// ---------------------------------------------------------------------

/// « 12 jours », « 15 % », « 3 lapins ».
String valeurTexte(double valeur, String unite) => switch (unite) {
      'ratio' => '${nombreTexte(valeur * 100)} %',
      'jours' => '${nombreTexte(valeur)} jour${valeur >= 2 ? 's' : ''}',
      'lapins' => '${nombreTexte(valeur)} lapin${valeur >= 2 ? 's' : ''}',
      'kg' => '${nombreTexte(valeur)} kg',
      _ => nombreTexte(valeur),
    };

/// Valeur saisie → valeur stockée (un pourcentage devient un ratio). null si illisible.
double? lireValeur(String texte, String unite) {
  final v = double.tryParse(texte.trim().replaceAll('%', '').replaceAll(',', '.').trim());
  if (v == null) return null;
  return unite == 'ratio' ? v / 100 : v;
}

/// Valeur affichée dans le champ de saisie (un ratio en pourcentage).
String valeurSaisie(double valeur, String unite) => nombreTexte(unite == 'ratio' ? valeur * 100 : valeur);

/// Code de race : « Locale de Tori » → « LOCALE-DE-TORI » (lettres, chiffres, tirets).
String codeRace(String nom) {
  const accents = {'à': 'a', 'â': 'a', 'ä': 'a', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'î': 'i', 'ï': 'i', 'ô': 'o', 'ö': 'o',
                   'ù': 'u', 'û': 'u', 'ü': 'u', 'ç': 'c'};
  final sans = nom.toLowerCase().split('').map((c) => accents[c] ?? c).join();
  return sans.replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '').toUpperCase();
}

Color couleurHex(String? hex) => couleurDepuisHex(hex) ?? Colors.grey;

// ---------------------------------------------------------------------
// Lectures
// ---------------------------------------------------------------------

final parametresDetailProvider = FutureProvider.family<List<ParametreDetail>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('parametres')
      .select('cle, valeur, unite, libelle, ferme_id')
      .or('ferme_id.eq.$fermeId,ferme_id.is.null');
  final defauts = lignes.where((l) => l['ferme_id'] == null).toList();
  final ferme = {for (final l in lignes.where((l) => l['ferme_id'] != null)) l['cle'] as String: (l['valeur'] as num).toDouble()};
  return [
    for (final d in defauts)
      ParametreDetail(
        cle: d['cle'] as String,
        libelle: d['libelle'] as String,
        unite: (d['unite'] as String?) ?? '',
        defaut: (d['valeur'] as num).toDouble(),
        valeurFerme: ferme[d['cle']],
      ),
  ];
});

final racesProvider = FutureProvider.family<List<RaceVue>, String>((ref, fermeId) async {
  final lignes = await ref.watch(supabaseProvider).from('races').select('id, code, nom, type, organisation_id').eq('actif', true).order('nom');
  return [
    for (final r in lignes)
      RaceVue(
          id: r['id'] as String,
          code: r['code'] as String,
          nom: r['nom'] as String,
          type: r['type'] as String,
          standard: r['organisation_id'] == null),
  ];
});

final couleursDetailProvider = FutureProvider.family<List<CouleurDetail>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('couleurs_boucle')
      .select('id, nom, couleur_affichage, race_id, actif')
      .eq('ferme_id', fermeId)
      .order('actif', ascending: false)
      .order('nom');
  return [
    for (final c in lignes)
      CouleurDetail(
          id: c['id'] as String,
          nom: c['nom'] as String,
          hex: c['couleur_affichage'] as String?,
          raceId: c['race_id'] as String,
          actif: c['actif'] as bool? ?? true),
  ];
});

final batimentsDetailProvider = FutureProvider.family<List<BatimentVue>, String>((ref, fermeId) async {
  final client = ref.watch(supabaseProvider);
  final resultats = await Future.wait<List<Map<String, dynamic>>>([
    client.from('batiments').select('id, nom, type, actif').eq('ferme_id', fermeId).isFilter('annule_le', null).order('nom'),
    client.from('cages').select('id, batiment_id, code, usage, capacite, actif').eq('ferme_id', fermeId).isFilter('annule_le', null).order('code'),
  ]);
  final cages = [
    for (final c in resultats[1])
      CageVue(
          id: c['id'] as String,
          batimentId: c['batiment_id'] as String,
          code: c['code'] as String,
          usage: c['usage'] as String?,
          capacite: (c['capacite'] as num).toInt(),
          actif: c['actif'] as bool? ?? true),
  ];
  return [
    for (final b in resultats[0])
      BatimentVue(
          id: b['id'] as String,
          nom: b['nom'] as String,
          type: b['type'] as String?,
          actif: b['actif'] as bool? ?? true,
          cages: cages.where((c) => c.batimentId == b['id']).toList()),
  ];
});

/// Toutes les valeurs des listes modifiables (actives ou non), standard et de l'organisation.
final valeursListesProvider = FutureProvider.family<List<ValeurListeDetail>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('listes_valeurs')
      .select('id, liste, code, libelle, actif, organisation_id')
      .inFilter('liste', listesModifiables.keys.toList())
      .order('ordre')
      .order('libelle');
  return [
    for (final v in lignes)
      ValeurListeDetail(
          id: v['id'] as String,
          liste: v['liste'] as String,
          code: v['code'] as String,
          libelle: v['libelle'] as String,
          standard: v['organisation_id'] == null,
          actif: v['actif'] as bool? ?? true),
  ];
});

// ---------------------------------------------------------------------
// Écritures
// ---------------------------------------------------------------------

/// Écriture directe (autorisée par la sécurité) : vérifie qu'une ligne a bien été modifiée.
Future<void> _exiger(Future<List<Map<String, dynamic>>> requete) async {
  final r = await requete;
  if (r.isEmpty) throw Exception('ACCES_REFUSE: votre rôle ne permet pas cette modification');
}

Future<void> modifierFerme(SupabaseClient c, {required String fermeId, required String nom, String? localite}) =>
    _exiger(c.from('fermes').update({'nom': nom, 'localite': localite}).eq('id', fermeId).select('id'));

Future<Map<String, dynamic>> modifierParametre(SupabaseClient c, {required String fermeId, required String cle, double? valeur}) async =>
    Map<String, dynamic>.from(
        await c.rpc('rpc_modifier_parametre', params: {'p_ferme_id': fermeId, 'p_cle': cle, 'p_valeur': valeur}) as Map);

Future<void> enregistrerCouleur(SupabaseClient c,
    {required String fermeId, String? id, required String nom, required String hex, required String raceId, bool actif = true}) {
  final donnees = {'nom': nom, 'couleur_affichage': hex, 'race_id': raceId, 'actif': actif};
  return id == null
      ? _exiger(c.from('couleurs_boucle').insert({...donnees, 'ferme_id': fermeId}).select('id'))
      : _exiger(c.from('couleurs_boucle').update(donnees).eq('id', id).select('id'));
}

Future<void> creerRace(SupabaseClient c, {required String fermeId, required String nom, required String type}) async {
  final ferme = await c.from('fermes').select('organisation_id').eq('id', fermeId).single();
  await _exiger(c.from('races').insert({
    'organisation_id': ferme['organisation_id'],
    'code': codeRace(nom),
    'nom': nom,
    'type': type,
  }).select('id'));
}

Future<void> enregistrerBatiment(SupabaseClient c,
    {required String fermeId, String? id, required String nom, String? type, bool actif = true}) {
  final donnees = {'nom': nom, 'type': type, 'actif': actif};
  return id == null
      ? _exiger(c.from('batiments').insert({...donnees, 'ferme_id': fermeId}).select('id'))
      : _exiger(c.from('batiments').update(donnees).eq('id', id).select('id'));
}

Future<void> enregistrerCage(SupabaseClient c,
    {required String fermeId,
    String? id,
    required String batimentId,
    required String code,
    String? usage,
    required int capacite,
    bool actif = true}) {
  final donnees = {'batiment_id': batimentId, 'code': code, 'usage': usage, 'capacite': capacite, 'actif': actif};
  return id == null
      ? _exiger(c.from('cages').insert({...donnees, 'ferme_id': fermeId}).select('id'))
      : _exiger(c.from('cages').update(donnees).eq('id', id).select('id'));
}

Future<Map<String, dynamic>> ajouterValeurListe(SupabaseClient c, {required String fermeId, required String liste, required String libelle}) async =>
    Map<String, dynamic>.from(await c.rpc('rpc_ajouter_valeur_liste',
        params: {'p_ferme_id': fermeId, 'p_liste': liste, 'p_libelle': libelle}) as Map);

Future<void> activerValeurListe(SupabaseClient c, {required String fermeId, required String valeurId, required bool actif}) async {
  await c.rpc('rpc_activer_valeur_liste', params: {'p_ferme_id': fermeId, 'p_valeur_id': valeurId, 'p_actif': actif});
}

/// Après une modification des paramètres : relit ce qui en dépend.
void rafraichirParametres(WidgetRef ref, String fermeId) {
  ref.invalidate(parametresDetailProvider(fermeId));
  ref.invalidate(parametresProvider(fermeId));
  ref.invalidate(racesProvider(fermeId));
  ref.invalidate(couleursDetailProvider(fermeId));
  ref.invalidate(couleursProvider(fermeId));
  ref.invalidate(animauxProvider(fermeId));
  ref.invalidate(batimentsDetailProvider(fermeId));
  ref.invalidate(batimentsProvider(fermeId));
  ref.invalidate(valeursListesProvider(fermeId));
  ref.invalidate(listesProvider);
  ref.invalidate(mesFermesProvider);
}
