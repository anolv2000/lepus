// Comptes et fermes : inscription, demandes d'adhésion, validation des fermes par LEPUS, logo.
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app/session.dart';
import 'depots.dart';
import 'modeles.dart';

/// Rôles que le personnel peut demander en s'inscrivant (propriétaire et administrateur exclus).
const rolesDemandables = ['responsable_elevage', 'animalier', 'agent_sante', 'comptable', 'consultation'];

/// Ce que chaque rôle permet, en une ligne (aide au choix).
const aidesRoles = {
  'proprietaire': 'Tous les droits, y compris la paie et les comptes',
  'administrateur': 'Gère la ferme, le personnel et les comptes',
  'responsable_elevage': 'Suit l\'élevage, corrige et valide les saisies',
  'animalier': 'Saisit les soins quotidiens, aliments, pesées, mises bas',
  'agent_sante': 'Soins, vaccins, traitements et stock de santé',
  'comptable': 'Ventes, dépenses et paie',
  'consultation': 'Lecture seule de l\'élevage',
};

DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String).toLocal();

/// Ferme proposée à l'inscription (nom et localité seulement).
class FermeInscription {
  const FermeInscription({required this.id, required this.nom, this.localite, this.logo});
  final String id;
  final String nom;
  final String? localite;
  final String? logo;

  String get libelle => localite == null || localite!.isEmpty ? nom : '$nom · $localite';
}

/// Une de mes fermes, quel que soit son statut (en_attente, active, refusee).
class FermeDuCompte {
  const FermeDuCompte({required this.ferme, required this.statut, required this.organisationId, this.motifRefus});
  final MaFerme ferme;
  final String statut;
  final String organisationId;
  final String? motifRefus;

  bool get active => statut == 'active';
}

/// Une de mes demandes d'adhésion (en attente, ou refusée récemment).
class MaDemande {
  const MaDemande({
    required this.id,
    required this.fermeNom,
    this.fermeLocalite,
    required this.role,
    required this.statut,
    this.motifRefus,
    required this.creeLe,
  });
  final String id;
  final String fermeNom;
  final String? fermeLocalite;
  final String role;
  final String statut;
  final String? motifRefus;
  final DateTime creeLe;
}

class MonCompte {
  const MonCompte({required this.fermes, required this.demandes, required this.adminLepus});
  final List<FermeDuCompte> fermes;
  final List<MaDemande> demandes;
  final bool adminLepus;

  factory MonCompte.depuisJson(Map<String, dynamic> j) => MonCompte(
        fermes: [
          for (final f in (j['fermes'] as List? ?? const []).cast<Map<String, dynamic>>())
            FermeDuCompte(
              ferme: MaFerme(
                id: f['id'] as String,
                nom: f['nom'] as String,
                localite: f['localite'] as String?,
                role: f['role'] as String,
                logo: f['logo'] as String?,
              ),
              statut: f['statut'] as String,
              organisationId: f['organisation_id'] as String,
              motifRefus: f['motif_refus'] as String?,
            ),
        ],
        demandes: [
          for (final d in (j['demandes'] as List? ?? const []).cast<Map<String, dynamic>>())
            MaDemande(
              id: d['id'] as String,
              fermeNom: d['ferme_nom'] as String,
              fermeLocalite: d['ferme_localite'] as String?,
              role: d['role_demande'] as String,
              statut: d['statut'] as String,
              motifRefus: d['motif_refus'] as String?,
              creeLe: _date(d['cree_le'])!,
            ),
        ],
        adminLepus: j['admin_lepus'] == true,
      );
}

/// Demande reçue par le propriétaire ou l'administrateur.
class DemandeRecue {
  const DemandeRecue({
    required this.id,
    required this.nom,
    required this.prenom,
    this.email,
    this.telephone,
    required this.role,
    this.message,
    required this.creeLe,
    required this.emailConfirme,
  });
  final String id;
  final String nom;
  final String prenom;
  final String? email;
  final String? telephone;
  final String role;
  final String? message;
  final DateTime creeLe;
  final bool emailConfirme;

  String get nomComplet => '$prenom $nom'.trim();

  factory DemandeRecue.depuisJson(Map<String, dynamic> d) => DemandeRecue(
        id: d['id'] as String,
        nom: d['nom'] as String? ?? '',
        prenom: d['prenom'] as String? ?? '',
        email: d['email'] as String?,
        telephone: d['telephone'] as String?,
        role: d['role_demande'] as String,
        message: d['message'] as String?,
        creeLe: _date(d['cree_le'])!,
        emailConfirme: d['email_confirme'] == true,
      );
}

/// Ferme en attente de validation (administrateurs LEPUS).
class FermeAValider {
  const FermeAValider({
    required this.id,
    required this.nom,
    this.localite,
    required this.organisation,
    this.createur,
    this.email,
    this.telephone,
    required this.creeLe,
    required this.batiments,
    required this.cages,
    this.logo,
  });
  final String id;
  final String nom;
  final String? localite;
  final String organisation;
  final String? createur;
  final String? email;
  final String? telephone;
  final DateTime creeLe;
  final int batiments;
  final int cages;
  final String? logo;

  factory FermeAValider.depuisJson(Map<String, dynamic> f) => FermeAValider(
        id: f['id'] as String,
        nom: f['nom'] as String,
        localite: f['localite'] as String?,
        organisation: f['organisation'] as String? ?? '',
        createur: f['createur'] as String?,
        email: f['email'] as String?,
        telephone: f['telephone'] as String?,
        creeLe: _date(f['cree_le'])!,
        batiments: (f['batiments'] as num?)?.toInt() ?? 0,
        cages: (f['cages'] as num?)?.toInt() ?? 0,
        logo: f['logo'] as String?,
      );
}

// ---------------------------------------------------------------------
// Lectures
// ---------------------------------------------------------------------

/// Liste des fermes de l'écran d'inscription (accessible sans être connecté).
final fermesInscriptionProvider = FutureProvider.autoDispose<List<FermeInscription>>((ref) async {
  final lignes = await ref.watch(supabaseProvider).rpc('rpc_fermes_inscription') as List;
  return [
    for (final l in lignes.cast<Map<String, dynamic>>())
      FermeInscription(
          id: l['id'] as String, nom: l['nom'] as String, localite: l['localite'] as String?, logo: l['logo'] as String?),
  ];
});

/// Mes fermes (avec statut), mes demandes, administrateur LEPUS ou non.
final monCompteProvider = FutureProvider<MonCompte>((ref) async {
  final client = ref.watch(supabaseProvider);
  if (client.auth.currentUser == null) return const MonCompte(fermes: [], demandes: [], adminLepus: false);
  final j = await client.rpc('rpc_mes_fermes');
  return MonCompte.depuisJson(Map<String, dynamic>.from(j as Map));
});

final demandesRecuesProvider = FutureProvider.family<List<DemandeRecue>, String>((ref, fermeId) async {
  final j = await ref.watch(supabaseProvider).rpc('rpc_demandes_adhesion', params: {'p_ferme_id': fermeId});
  return [for (final d in (j as List).cast<Map<String, dynamic>>()) DemandeRecue.depuisJson(d)];
});

final codeFermeProvider = FutureProvider.family<String, String>((ref, fermeId) async {
  return await ref.watch(supabaseProvider).rpc('rpc_code_ferme', params: {'p_ferme_id': fermeId}) as String;
});

final fermesAValiderProvider = FutureProvider<List<FermeAValider>>((ref) async {
  final j = await ref.watch(supabaseProvider).rpc('rpc_fermes_a_valider');
  return [for (final f in (j as List).cast<Map<String, dynamic>>()) FermeAValider.depuisJson(f)];
});

/// Relit tout ce qui dépend des fermes et des demandes du compte.
void rafraichirCompte(WidgetRef ref) {
  ref.invalidate(monCompteProvider);
  ref.invalidate(mesFermesProvider);
  ref.invalidate(fermesAValiderProvider);
}

// ---------------------------------------------------------------------
// Saisies
// ---------------------------------------------------------------------

Future<bool> verifierCodeFerme(SupabaseClient c, {required String fermeId, required String code}) async =>
    await c.rpc('rpc_verifier_code_ferme', params: {'p_ferme_id': fermeId, 'p_code': code}) == true;

Future<void> demanderAdhesion(SupabaseClient c,
    {required String fermeId, required String code, required String role, String? message}) async {
  await c.rpc('rpc_demander_adhesion', params: {
    'p_operation_id': nouvelleOperation(),
    'p_ferme_id': fermeId,
    'p_code': code,
    'p_role': role,
    'p_message': message,
  });
}

Future<void> annulerDemande(SupabaseClient c, String demandeId) async {
  await c.rpc('rpc_annuler_demande', params: {'p_operation_id': nouvelleOperation(), 'p_demande_id': demandeId});
}

Future<void> traiterDemande(SupabaseClient c,
    {required String fermeId, required String demandeId, required bool accepter, String? role, String? motif}) async {
  await c.rpc('rpc_traiter_demande', params: {
    'p_operation_id': nouvelleOperation(),
    'p_ferme_id': fermeId,
    'p_demande_id': demandeId,
    'p_accepter': accepter,
    'p_role': role,
    'p_motif': motif,
  });
}

Future<String> nouveauCodeFerme(SupabaseClient c, String fermeId) async {
  final r = await c.rpc('rpc_nouveau_code_ferme', params: {'p_operation_id': nouvelleOperation(), 'p_ferme_id': fermeId});
  return (r as Map)['code'] as String;
}

Future<void> validerFerme(SupabaseClient c, {required String fermeId, required bool accepter, String? motif}) async {
  await c.rpc('rpc_valider_ferme', params: {
    'p_operation_id': nouvelleOperation(),
    'p_ferme_id': fermeId,
    'p_accepter': accepter,
    'p_motif': motif,
  });
}

/// Bâtiment proposé par l'assistant de démarrage (ses cages sont numérotées : M01, M02…).
class BatimentDemarrage {
  BatimentDemarrage({required this.nom, this.type, this.cages = 0, this.prefixe = '', this.usage, this.capacite = 1});
  String nom;
  String? type;
  int cages;
  String prefixe;
  String? usage;
  int capacite;

  Map<String, dynamic> versJson() => {
        'nom': nom.trim(),
        'type': type,
        'cages': cages,
        'prefixe': prefixe.trim(),
        'usage': usage,
        'capacite': capacite,
      };
}

class CouleurDemarrage {
  CouleurDemarrage({required this.nom, required this.hex, this.raceId});
  String nom;
  String hex;
  String? raceId;

  Map<String, dynamic> versJson() => {'nom': nom.trim(), 'couleur_affichage': hex, 'race_id': raceId};
}

/// Résultat de la création : la ferme est « en_attente » (validation LEPUS) ou déjà « active ».
typedef FermeCreee = ({String fermeId, String statut, String code});

Future<FermeCreee> creerFermeDemarrage(
  SupabaseClient c, {
  required String nomFerme,
  String? localite,
  String? nomOrganisation,
  String? organisationId,
  String? telephone,
  List<BatimentDemarrage> batiments = const [],
  List<CouleurDemarrage> couleurs = const [],
}) async {
  final meta = c.auth.currentUser?.userMetadata ?? const {};
  final r = await c.rpc('rpc_creer_ferme', params: {
    'p_operation_id': nouvelleOperation(),
    'p_nom_ferme': nomFerme,
    'p_localite': localite,
    'p_nom': meta['nom'],
    'p_prenom': meta['prenom'],
    'p_telephone': telephone,
    'p_nom_organisation': nomOrganisation,
    'p_organisation_id': organisationId,
    'p_demarrage': {
      'batiments': [for (final b in batiments) if (b.nom.trim().isNotEmpty) b.versJson()],
      'couleurs': [for (final x in couleurs) if (x.nom.trim().isNotEmpty && x.raceId != null) x.versJson()],
    },
  });
  final m = Map<String, dynamic>.from(r as Map);
  return (fermeId: m['ferme_id'] as String, statut: m['statut'] as String, code: m['code'] as String);
}

// ---------------------------------------------------------------------
// Logo de la ferme (stockage « logos », lecture publique)
// ---------------------------------------------------------------------

/// Image choisie sur l'appareil, pas encore déposée.
class LogoChoisi {
  const LogoChoisi({required this.octets, required this.mime});
  final Uint8List octets;
  final String mime; // image/png, image/jpeg ou image/webp

  String get extension => switch (mime) { 'image/png' => 'png', 'image/webp' => 'webp', _ => 'jpg' };
}

/// Logo choisi à l'inscription (« Je crée ma ferme ») : repris par l'assistant de création.
LogoChoisi? logoEnAttente;

/// Adresse publique d'un logo (null si la ferme n'en a pas).
String? urlLogo(SupabaseClient c, String? chemin) =>
    chemin == null || chemin.isEmpty ? null : c.storage.from('logos').getPublicUrl(chemin);

/// Dépose le logo puis l'enregistre sur la ferme ; renvoie son chemin.
/// Un nouveau nom à chaque dépôt : les appareils ne gardent pas l'ancienne image en cache.
Future<String> deposerLogo(SupabaseClient c, {required String fermeId, required LogoChoisi logo}) async {
  final chemin = '$fermeId/logo-${DateTime.now().millisecondsSinceEpoch}.${logo.extension}';
  await c.storage.from('logos').uploadBinary(chemin, logo.octets, fileOptions: FileOptions(contentType: logo.mime, upsert: true));
  await c.rpc('rpc_definir_logo_ferme', params: {'p_operation_id': nouvelleOperation(), 'p_ferme_id': fermeId, 'p_chemin': chemin});
  return chemin;
}

Future<void> retirerLogo(SupabaseClient c, {required String fermeId}) async {
  await c.rpc('rpc_definir_logo_ferme', params: {'p_operation_id': nouvelleOperation(), 'p_ferme_id': fermeId, 'p_chemin': null});
}

// ---------------------------------------------------------------------
// Mot de passe oublié
// ---------------------------------------------------------------------

/// Lettres et chiffres faciles à dicter (sans 0/O, 1/l/I).
const _alphabetMotDePasse = 'ABCDEFGHJKMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789';

/// Mot de passe temporaire de 10 caractères, donné de vive voix par le propriétaire.
String motDePasseTemporaire([Random? alea]) {
  final r = alea ?? Random.secure();
  return List.generate(10, (_) => _alphabetMotDePasse[r.nextInt(_alphabetMotDePasse.length)]).join();
}

/// Adresse de retour du lien « mot de passe oublié » (web) ; null ailleurs (lien vers le site).
String? adresseRetourMotDePasse(Uri page, {required bool web}) => web ? '${page.origin}/?recuperation=1' : null;

/// Envoie le lien « mot de passe oublié » (Supabase ne dit pas si le compte existe).
Future<void> envoyerLienMotDePasse(SupabaseClient c, {required String email, String? retour}) =>
    c.auth.resetPasswordForEmail(email.trim().toLowerCase(), redirectTo: retour);

/// Le propriétaire ou l'administrateur donne un mot de passe temporaire à un membre de la ferme.
Future<void> reinitialiserMotDePasse(SupabaseClient c,
    {required String fermeId, required String profilId, required String motDePasse}) async {
  await c.rpc('rpc_reinitialiser_mot_de_passe',
      params: {'p_ferme_id': fermeId, 'p_profil_id': profilId, 'p_mot_de_passe': motDePasse});
}

/// Enregistre le nouveau mot de passe de l'utilisateur connecté (fin du mot de passe temporaire).
Future<void> changerMonMotDePasse(SupabaseClient c, String motDePasse) async {
  await c.auth.updateUser(UserAttributes(
    password: motDePasse,
    data: {'mdp_temporaire': false, 'mdp_change_le': DateTime.now().toUtc().toIso8601String()},
  ));
}
