// Lectures Supabase. La sécurité (RLS) décide de ce que chaque rôle voit.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../app/session.dart';
import 'modeles.dart';

const _uuid = Uuid();

/// Identifiant d'opération (UUID v7) : rejouer la même saisie ne crée rien en double.
String nouvelleOperation() => _uuid.v7();

/// Fermes ouvertes (validées par LEPUS) dont l'utilisateur connecté est membre actif.
/// Les fermes en attente de validation et les demandes d'adhésion : monCompteProvider (comptes.dart).
final mesFermesProvider = FutureProvider<List<MaFerme>>((ref) async {
  final client = ref.watch(supabaseProvider);
  if (client.auth.currentUser == null) return [];
  final j = Map<String, dynamic>.from(await client.rpc('rpc_mes_fermes') as Map);
  return [
    for (final f in (j['fermes'] as List? ?? const []).cast<Map<String, dynamic>>())
      if (f['statut'] == 'active')
        MaFerme(
          id: f['id'] as String,
          nom: f['nom'] as String,
          localite: f['localite'] as String?,
          role: f['role'] as String,
          logo: f['logo'] as String?,
        ),
  ];
});

/// Tâches à faire de la ferme (vue v_taches_a_faire).
final tachesProvider = FutureProvider.family<List<Tache>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('v_taches_a_faire')
      .select()
      .eq('ferme_id', fermeId)
      .order('echeance');
  return lignes.map(Tache.depuisJson).toList();
});

/// Alertes en cours de la ferme (ni résolues ni effacées).
final alertesProvider = FutureProvider.family<List<Alerte>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('alertes')
      .select('id, type, gravite, message, statut, cree_le, objet_type, objet_id')
      .eq('ferme_id', fermeId)
      .eq('statut', 'active')
      .order('cree_le', ascending: false);
  return lignes.map(Alerte.depuisJson).toList();
});

/// Effacer des alertes : propriétaire et administrateur seulement (comme la base).
bool peutEffacerAlertes(String role) => role == 'proprietaire' || role == 'administrateur';

/// Efface les alertes données (toutes les alertes en cours si [ids] est null) ; renvoie le nombre effacé.
/// Une alerte effacée revient si elle s'aggrave ; elle disparaît d'elle-même quand la situation est réglée.
Future<int> effacerAlertes(SupabaseClient client, String fermeId, {List<String>? ids}) async {
  final res = await client.rpc('rpc_effacer_alertes', params: {'p_ferme_id': fermeId, 'p_alerte_ids': ?ids});
  return ((res as Map)['effacees'] as num).toInt();
}

/// Recalcule alertes et tâches de la ferme (contrôle quotidien à la demande).
Future<void> actualiserAlertes(SupabaseClient client, String fermeId) async {
  await client.rpc('rpc_actualiser_alertes', params: {'p_ferme_id': fermeId});
}

/// Actualise puis relit tâches et alertes (bouton ↻ et « tirer pour actualiser »).
Future<void> actualiserTout(WidgetRef ref, String fermeId) async {
  try {
    await actualiserAlertes(ref.read(supabaseProvider), fermeId);
  } finally {
    ref.invalidate(tachesProvider(fermeId));
    ref.invalidate(alertesProvider(fermeId));
  }
}

/// Inscription : crée l'organisation, la ferme, et fait de l'utilisateur son propriétaire.
Future<String> creerFerme(
  SupabaseClient client, {
  required String nomFerme,
  String? localite,
  String? nom,
  String? prenom,
}) async {
  final res = await client.rpc('rpc_creer_ferme', params: {
    'p_operation_id': nouvelleOperation(),
    'p_nom_ferme': nomFerme,
    'p_localite': localite,
    'p_nom': nom,
    'p_prenom': prenom,
  });
  return (res as Map<String, dynamic>)['ferme_id'] as String;
}
