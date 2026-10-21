// Lectures Supabase. La sécurité (RLS) décide de ce que chaque rôle voit.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../app/session.dart';
import 'modeles.dart';

const _uuid = Uuid();

/// Identifiant d'opération (UUID v7) : rejouer la même saisie ne crée rien en double.
String nouvelleOperation() => _uuid.v7();

/// Fermes dont l'utilisateur connecté est membre actif.
final mesFermesProvider = FutureProvider<List<MaFerme>>((ref) async {
  final client = ref.watch(supabaseProvider);
  final uid = client.auth.currentUser?.id;
  if (uid == null) return [];
  final lignes = await client
      .from('membres_ferme')
      .select('role, fermes(id, nom, localite)')
      .eq('profil_id', uid)
      .eq('actif', true)
      .isFilter('annule_le', null);
  final fermes = lignes.map(MaFerme.depuisMembre).toList()..sort((a, b) => a.nom.compareTo(b.nom));
  return fermes;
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

/// Alertes non résolues de la ferme.
final alertesProvider = FutureProvider.family<List<Alerte>, String>((ref, fermeId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('alertes')
      .select('id, type, gravite, message, statut, cree_le, objet_type, objet_id')
      .eq('ferme_id', fermeId)
      .neq('statut', 'resolue')
      .order('cree_le', ascending: false);
  return lignes.map(Alerte.depuisJson).toList();
});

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
