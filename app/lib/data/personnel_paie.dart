// Personnel, comptes de la ferme et paie : lectures et saisies.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app/session.dart';
import 'reproduction.dart';
import 'sante_stock.dart';

// ---------------------------------------------------------------------
// Modèles
// ---------------------------------------------------------------------

/// Fiche du personnel (le salaire n'est lu que par le propriétaire et le comptable).
class FichePersonnel {
  const FichePersonnel({
    required this.id,
    required this.nom,
    required this.prenom,
    required this.fonction,
    required this.contrat,
    required this.dateDebut,
    required this.actif,
    this.telephone,
    this.email,
    this.adresse,
    this.dateFin,
    this.profilId,
    this.observations,
    this.salaire,
  });

  final String id;
  final String nom;
  final String prenom;
  final String fonction;
  final String contrat;
  final DateTime dateDebut;
  final bool actif;
  final String? telephone;
  final String? email;
  final String? adresse;
  final DateTime? dateFin;
  final String? profilId;
  final String? observations;
  final double? salaire;

  String get nomComplet => '$prenom $nom';
  bool get compteRelie => profilId != null;

  factory FichePersonnel.depuisJson(Map<String, dynamic> j, {double? salaire}) => FichePersonnel(
        id: j['id'] as String,
        nom: j['nom'] as String,
        prenom: j['prenom'] as String,
        fonction: j['fonction_code'] as String,
        contrat: j['type_contrat_code'] as String,
        dateDebut: DateTime.parse(j['date_debut'] as String),
        actif: j['actif'] as bool? ?? true,
        telephone: j['telephone'] as String?,
        email: j['email'] as String?,
        adresse: j['adresse'] as String?,
        dateFin: dateOuNull(j['date_fin']),
        profilId: j['profil_id'] as String?,
        observations: j['observations'] as String?,
        salaire: salaire,
      );
}

/// Compte de l'application membre de la ferme (v_membres).
class Membre {
  const Membre({
    required this.id,
    required this.profilId,
    required this.role,
    required this.actif,
    required this.nom,
    required this.prenom,
    this.email,
    this.telephone,
    this.personnelId,
  });
  final String id;
  final String profilId;
  final String role;
  final bool actif;
  final String nom;
  final String prenom;
  final String? email;
  final String? telephone;
  final String? personnelId;

  String get nomComplet => '$prenom $nom';

  factory Membre.depuisJson(Map<String, dynamic> j) => Membre(
        id: j['membre_id'] as String,
        profilId: j['profil_id'] as String,
        role: j['role'] as String,
        actif: j['actif'] as bool? ?? true,
        nom: j['nom'] as String,
        prenom: j['prenom'] as String,
        email: j['email'] as String?,
        telephone: j['telephone'] as String?,
        personnelId: j['personnel_id'] as String?,
      );
}

/// Bulletin de paie avec ce qui reste à payer (v_bulletins).
class BulletinVue {
  const BulletinVue({
    required this.id,
    required this.code,
    required this.personnelId,
    required this.personnelNom,
    required this.debut,
    required this.fin,
    required this.salaireBase,
    required this.gains,
    required this.retenues,
    required this.net,
    required this.statut,
    required this.paye,
    required this.reste,
  });
  final String id;
  final String code;
  final String personnelId;
  final String personnelNom;
  final DateTime debut;
  final DateTime fin;
  final double salaireBase;
  final double gains;
  final double retenues;
  final double net;
  final String statut; // brouillon, valide, paye_partiel, paye
  final double paye;
  final double reste;

  bool get brouillon => statut == 'brouillon';
  bool get aPayer => !brouillon && reste > 0;

  factory BulletinVue.depuisJson(Map<String, dynamic> j) => BulletinVue(
        id: j['bulletin_id'] as String,
        code: j['code'] as String,
        personnelId: j['personnel_id'] as String,
        personnelNom: j['personnel_nom'] as String,
        debut: DateTime.parse(j['periode_debut'] as String),
        fin: DateTime.parse(j['periode_fin'] as String),
        salaireBase: (j['salaire_base'] as num).toDouble(),
        gains: (j['total_gains'] as num).toDouble(),
        retenues: (j['total_retenues'] as num).toDouble(),
        net: (j['net_a_payer'] as num).toDouble(),
        statut: j['statut'] as String,
        paye: (j['paye'] as num?)?.toDouble() ?? 0,
        reste: (j['reste_a_payer'] as num?)?.toDouble() ?? 0,
      );
}

class LignePaie {
  const LignePaie({required this.type, required this.libelle, required this.montant, this.base, this.taux, this.avanceId});
  final String type;
  final String libelle;
  final double montant; // positif = gain, négatif = retenue
  final double? base;
  final double? taux;
  final String? avanceId;

  factory LignePaie.depuisJson(Map<String, dynamic> j) => LignePaie(
        type: j['type'] as String,
        libelle: j['libelle'] as String,
        montant: (j['montant'] as num).toDouble(),
        base: (j['base'] as num?)?.toDouble(),
        taux: (j['taux'] as num?)?.toDouble(),
        avanceId: j['avance_id'] as String?,
      );
}

class PaiementSalaire {
  const PaiementSalaire({required this.date, required this.montant, required this.mode, this.reference});
  final DateTime date;
  final double montant;
  final String mode;
  final String? reference;

  factory PaiementSalaire.depuisJson(Map<String, dynamic> j) => PaiementSalaire(
        date: DateTime.parse(j['date_paiement'] as String),
        montant: (j['montant'] as num).toDouble(),
        mode: j['mode_paiement_code'] as String,
        reference: j['reference'] as String?,
      );
}

/// Avance sur salaire et ce qui reste à déduire (v_avances).
class AvanceVue {
  const AvanceVue({
    required this.id,
    required this.personnelId,
    required this.personnelNom,
    required this.date,
    required this.montant,
    required this.deduit,
    required this.reste,
    required this.mode,
  });
  final String id;
  final String personnelId;
  final String personnelNom;
  final DateTime date;
  final double montant;
  final double deduit;
  final double reste;
  final String mode;

  factory AvanceVue.depuisJson(Map<String, dynamic> j) => AvanceVue(
        id: j['avance_id'] as String,
        personnelId: j['personnel_id'] as String,
        personnelNom: j['personnel_nom'] as String,
        date: DateTime.parse(j['date_avance'] as String),
        montant: (j['montant'] as num).toDouble(),
        deduit: (j['deduit'] as num?)?.toDouble() ?? 0,
        reste: (j['reste'] as num?)?.toDouble() ?? 0,
        mode: j['mode_paiement_code'] as String,
      );
}

// ---------------------------------------------------------------------
// Libellés et droits
// ---------------------------------------------------------------------

const libellesTypesPaie = {
  'prime': 'Prime',
  'heures_supp': 'Heures supplémentaires',
  'indemnite': 'Indemnité',
  'retenue': 'Retenue',
  'cotisation_salariale': 'Cotisation sociale',
  'impot': 'Impôt',
  'avance_deduite': 'Avance déduite',
};

const libellesStatutsBulletin = {
  'brouillon': 'Brouillon',
  'valide': 'Validé, à payer',
  'paye_partiel': 'Payé en partie',
  'paye': 'Payé',
};

/// Rôles proposés pour un compte (le rôle « propriétaire » n'est proposé qu'à un propriétaire).
const rolesComptes = ['administrateur', 'responsable_elevage', 'animalier', 'agent_sante', 'comptable', 'consultation', 'proprietaire'];

bool peutGererPersonnel(String role) => role == 'proprietaire' || role == 'administrateur';
bool peutGererComptes(String role) => role == 'proprietaire' || role == 'administrateur';
bool peutGererPaie(String role) => role == 'proprietaire' || role == 'comptable';

// ---------------------------------------------------------------------
// Aides pures (testées)
// ---------------------------------------------------------------------

/// Premier et dernier jour du mois.
(DateTime, DateTime) periodeDuMois(DateTime mois) => (DateTime(mois.year, mois.month), DateTime(mois.year, mois.month + 1, 0));

/// Ligne variable d'un bulletin en cours de saisie (prime, heures supp., indemnité, retenue).
class LignePaieSaisie {
  LignePaieSaisie({this.type = 'prime', this.libelle = '', this.montant});
  String type;
  String libelle;
  double? montant;

  bool get estRetenue => type == 'retenue';

  Map<String, dynamic> versJson() => {
        'type': type,
        'libelle': libelle.trim().isEmpty ? libellesTypesPaie[type] : libelle.trim(),
        'montant': montant,
      };
}

/// Contrôle avant calcul (null = correct).
String? verifierBulletin({required double? salaireBase, required List<LignePaieSaisie> lignes, required Map<String, double> avances,
    required Map<String, double> restesAvances}) {
  if (salaireBase == null || salaireBase < 0) return 'Indiquez le salaire de base.';
  for (final l in lignes) {
    if (l.montant == null || l.montant! <= 0) return 'Indiquez le montant de chaque ligne (sans signe).';
  }
  for (final e in avances.entries) {
    if (e.value <= 0) return 'Montant d\'avance à déduire invalide.';
    if (e.value > (restesAvances[e.key] ?? 0)) return 'Vous déduisez plus que ce qui reste sur une avance.';
  }
  if (netEstime(salaireBase, lignes, avances) < 0) return 'Les retenues dépassent le salaire.';
  return null;
}

/// Net avant cotisations et impôt (ceux-ci, s'ils sont paramétrés, sont calculés par la base).
double netEstime(double salaireBase, List<LignePaieSaisie> lignes, Map<String, double> avances) {
  var net = salaireBase;
  for (final l in lignes) {
    net += l.estRetenue ? -(l.montant ?? 0) : (l.montant ?? 0);
  }
  for (final v in avances.values) {
    net -= v;
  }
  return net;
}

/// Bulletin d'un employé pour un mois (null s'il n'existe pas).
BulletinVue? bulletinDuMois(Iterable<BulletinVue> bulletins, String personnelId, DateTime mois) =>
    bulletins.where((b) => b.personnelId == personnelId && b.debut.year == mois.year && b.debut.month == mois.month).firstOrNull;

/// Message d'erreur d'une fonction serveur (« {code, message} »).
String messageFonction(Object e) {
  if (e is FunctionException) {
    final d = e.details;
    if (d is Map && d['message'] != null) {
      final m = d['message'].toString();
      return m.isEmpty ? 'Erreur inconnue' : '${m[0].toUpperCase()}${m.substring(1)}';
    }
    return e.reasonPhrase ?? 'Erreur du serveur (${e.status})';
  }
  return e.toString();
}

// ---------------------------------------------------------------------
// Lectures
// ---------------------------------------------------------------------

/// Personnel de la ferme ; salaires joints quand le rôle les voit (propriétaire, comptable).
final personnelProvider = FutureProvider.family<List<FichePersonnel>, String>((ref, fermeId) async {
  final client = ref.watch(supabaseProvider);
  final resultats = await Future.wait<List<dynamic>>([
    client
        .from('personnel')
        // Colonnes listées : le salaire n'est pas lisible directement
        .select('id, nom, prenom, fonction_code, type_contrat_code, date_debut, date_fin, actif, telephone, email, adresse, '
            'profil_id, observations')
        .eq('ferme_id', fermeId)
        .isFilter('annule_le', null)
        .order('actif', ascending: false)
        .order('nom'),
    // f_salaires ne renvoie rien aux rôles qui ne voient pas les salaires
    client.rpc('f_salaires', params: {'p_ferme_id': fermeId}).then((v) => v as List<dynamic>, onError: (_) => <dynamic>[]),
  ]);
  final salaires = {
    for (final s in resultats[1]) (s as Map)['personnel_id'] as String: (s['salaire_base'] as num?)?.toDouble(),
  };
  return [
    for (final p in resultats[0])
      FichePersonnel.depuisJson(Map<String, dynamic>.from(p as Map), salaire: salaires[p['id']]),
  ];
});

final membresProvider = FutureProvider.family<List<Membre>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('v_membres')
      .select('membre_id, profil_id, role, actif, nom, prenom, email, telephone, personnel_id')
      .eq('ferme_id', fermeId)
      .order('actif', ascending: false)
      .order('nom');
  return lignes.map(Membre.depuisJson).toList();
});

final bulletinsProvider = FutureProvider.family<List<BulletinVue>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('v_bulletins')
      .select('bulletin_id, code, personnel_id, personnel_nom, periode_debut, periode_fin, salaire_base, total_gains, '
          'total_retenues, net_a_payer, statut, paye, reste_a_payer')
      .eq('ferme_id', fermeId)
      .order('periode_debut', ascending: false)
      .order('code');
  return lignes.map(BulletinVue.depuisJson).toList();
});

final lignesPaieProvider = FutureProvider.family<List<LignePaie>, String>((ref, bulletinId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('lignes_paie')
      .select('type, libelle, base, taux, montant, avance_id')
      .eq('bulletin_id', bulletinId)
      .isFilter('annule_le', null)
      .order('montant', ascending: false);
  return lignes.map(LignePaie.depuisJson).toList();
});

final paiementsSalaireProvider = FutureProvider.family<List<PaiementSalaire>, String>((ref, bulletinId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('paiements_salaire')
      .select('date_paiement, montant, mode_paiement_code, reference')
      .eq('bulletin_id', bulletinId)
      .isFilter('annule_le', null)
      .order('date_paiement');
  return lignes.map(PaiementSalaire.depuisJson).toList();
});

final avancesProvider = FutureProvider.family<List<AvanceVue>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('v_avances')
      .select('avance_id, personnel_id, personnel_nom, date_avance, montant, deduit, reste, mode_paiement_code')
      .eq('ferme_id', fermeId)
      .order('date_avance', ascending: false);
  return lignes.map(AvanceVue.depuisJson).toList();
});

/// Après une saisie sur le personnel, un compte ou la paie.
void rafraichirPersonnel(WidgetRef ref, String fermeId) {
  ref.invalidate(personnelProvider(fermeId));
  ref.invalidate(membresProvider(fermeId));
  ref.invalidate(bulletinsProvider(fermeId));
  ref.invalidate(lignesPaieProvider);
  ref.invalidate(paiementsSalaireProvider);
  ref.invalidate(avancesProvider(fermeId));
  ref.invalidate(intervenantsProvider(fermeId));
}

// ---------------------------------------------------------------------
// Saisies
// ---------------------------------------------------------------------

Map<String, dynamic> _map(Object? r) => Map<String, dynamic>.from(r as Map);

/// Création (sans "id") ou modification d'une fiche ; clés absentes = inchangées.
Future<Map<String, dynamic>> enregistrerPersonnel(SupabaseClient c,
        {required String operationId, required String fermeId, required Map<String, dynamic> fiche}) async =>
    _map(await c.rpc('rpc_enregistrer_personnel', params: {'p_operation_id': operationId, 'p_ferme_id': fermeId, 'p_fiche': fiche}));

/// Supprime une fiche saisie par erreur (annulée, jamais effacée). Refusé si la personne
/// a un historique (paie, avances, soins…) : il faut alors enregistrer son départ.
Future<Map<String, dynamic>> supprimerPersonnel(SupabaseClient c,
        {required String operationId,
        required String fermeId,
        required String personnelId,
        required String motif,
        bool retirerAcces = false}) async =>
    _map(await c.rpc('rpc_supprimer_personnel', params: {
      'p_operation_id': operationId,
      'p_ferme_id': fermeId,
      'p_personnel_id': personnelId,
      'p_motif': motif,
      'p_retirer_acces': retirerAcces,
    }));

Future<Map<String, dynamic>> enregistrerAvance(SupabaseClient c,
        {required String operationId,
        required String fermeId,
        required String personnelId,
        required double montant,
        required String mode,
        required DateTime date}) async =>
    _map(await c.rpc('rpc_enregistrer_avance', params: {
      'p_operation_id': operationId,
      'p_ferme_id': fermeId,
      'p_personnel_id': personnelId,
      'p_montant': montant,
      'p_mode_paiement_code': mode,
      'p_date': dateIso(date),
    }));

Future<Map<String, dynamic>> calculerBulletin(SupabaseClient c,
        {required String operationId,
        required String fermeId,
        required String personnelId,
        required DateTime mois,
        required double salaireBase,
        required List<LignePaieSaisie> lignes,
        required Map<String, double> avances}) async {
  final (debut, fin) = periodeDuMois(mois);
  return _map(await c.rpc('rpc_calculer_bulletin', params: {
    'p_operation_id': operationId,
    'p_ferme_id': fermeId,
    'p_personnel_id': personnelId,
    'p_periode_debut': dateIso(debut),
    'p_periode_fin': dateIso(fin),
    'p_lignes': lignes.map((l) => l.versJson()).toList(),
    'p_avances': [for (final e in avances.entries) {'avance_id': e.key, 'montant': e.value}],
    'p_salaire_base': salaireBase,
  }));
}

Future<Map<String, dynamic>> validerBulletin(SupabaseClient c, {required String operationId, required String bulletinId}) async =>
    _map(await c.rpc('rpc_valider_bulletin', params: {'p_operation_id': operationId, 'p_bulletin_id': bulletinId}));

Future<Map<String, dynamic>> payerBulletin(SupabaseClient c,
        {required String operationId,
        required String bulletinId,
        required double montant,
        required String mode,
        required DateTime date,
        String? reference}) async =>
    _map(await c.rpc('rpc_payer_bulletin', params: {
      'p_operation_id': operationId,
      'p_bulletin_id': bulletinId,
      'p_montant': montant,
      'p_mode_paiement_code': mode,
      'p_date': dateIso(date),
      'p_reference': reference,
    }));

Future<Map<String, dynamic>> ajouterMembre(SupabaseClient c,
        {required String operationId, required String fermeId, required String email, required String role}) async =>
    _map(await c.rpc('rpc_ajouter_membre',
        params: {'p_operation_id': operationId, 'p_ferme_id': fermeId, 'p_email': email, 'p_role': role}));

Future<Map<String, dynamic>> modifierMembre(SupabaseClient c,
        {required String operationId, required String fermeId, required String membreId, required String role, required bool actif}) async =>
    _map(await c.rpc('rpc_modifier_membre', params: {
      'p_operation_id': operationId,
      'p_ferme_id': fermeId,
      'p_membre_id': membreId,
      'p_role': role,
      'p_actif': actif,
    }));

/// Bulletin PDF (fonction serveur) : renvoie un lien de téléchargement valable 1 heure.
Future<String> lienBulletinPdf(SupabaseClient c, String bulletinId) async {
  final r = await c.functions.invoke('bulletin-pdf', body: {'bulletin_id': bulletinId});
  final data = r.data;
  if (data is Map && data['url'] is String) return data['url'] as String;
  throw Exception('Réponse inattendue du serveur');
}
