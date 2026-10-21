import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/session.dart';
import '../data/depots.dart';
import '../data/modeles.dart';
import '../data/reproduction.dart';
import '../widgets/formulaires_elevage.dart';
import '../widgets/formulaires_reproduction.dart';
import '../widgets/etats.dart';
import '../widgets/listes.dart';

/// « Aujourd'hui » : tâches en retard, du jour et des 7 prochains jours.
class AccueilPage extends ConsumerWidget {
  const AccueilPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final taches = ref.watch(tachesProvider(ferme.id));
    return RefreshIndicator(
      onRefresh: () => actualiserTout(ref, ferme.id),
      child: taches.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(tachesProvider(ferme.id))),
        data: (l) => ListeTaches(taches: l, maintenant: DateTime.now(), onTap: (t) => ouvrirTache(context, ref, t, ferme.id)),
      ),
    );
  }
}

/// Alertes en cours de la ferme.
class AlertesPage extends ConsumerWidget {
  const AlertesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final alertes = ref.watch(alertesProvider(ferme.id));
    return RefreshIndicator(
      onRefresh: () => actualiserTout(ref, ferme.id),
      child: alertes.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(alertesProvider(ferme.id))),
        data: (l) => ListeAlertes(alertes: l),
      ),
    );
  }
}

/// Ouvre la saisie correspondant à une tâche (palpation, mise bas…).
Future<void> ouvrirTache(BuildContext context, WidgetRef ref, Tache t, String fermeId) async {
  if (t.objetType == 'saillie' && (t.type == 'palpation' || t.type == 'mise_bas')) {
    try {
      final saillies = await ref.read(sailliesProvider(fermeId).future);
      final animaux = await ref.read(animauxProvider(fermeId).future);
      final s = saillies.where((x) => x.id == t.objetId).firstOrNull;
      if (!context.mounted) return;
      if (s == null) {
        afficherMessage(context, 'Saillie introuvable : elle a peut-être été annulée.', erreur: true);
        return;
      }
      final code = animaux.where((a) => a.id == s.femelleId).firstOrNull?.code ?? '?';
      if (t.type == 'palpation') {
        await ouvrirPalpation(context, saillieId: s.id, femelle: code, dateSaillie: s.dateSaillie);
      } else {
        await ouvrirMiseBas(context, saillieId: s.id, femelle: code, dateSaillie: s.dateSaillie);
      }
    } catch (e) {
      if (context.mounted) afficherMessage(context, 'Impossible d\'ouvrir la tâche : $e', erreur: true);
    }
    return;
  }
  if (t.objetType == 'portee' && (t.type == 'sevrage' || t.type == 'pesee' || t.type == 'controle_portee')) {
    try {
      final portees = await ref.read(porteesProvider(fermeId).future);
      final p = portees.where((x) => x.id == t.objetId).firstOrNull;
      if (!context.mounted) return;
      if (p == null || p.statut != 'allaitement' || p.effectif == 0) {
        afficherMessage(context, 'Cette portée n\'est plus sous la mère : actualisez les tâches (↻).', erreur: true);
        return;
      }
      await (t.type == 'sevrage' ? ouvrirSevrage(context, p) : ouvrirControlePortee(context, p));
    } catch (e) {
      if (context.mounted) afficherMessage(context, 'Impossible d\'ouvrir la tâche : $e', erreur: true);
    }
    return;
  }
  afficherMessage(context, 'La saisie « ${t.titre} » arrive dans une prochaine étape.');
}
