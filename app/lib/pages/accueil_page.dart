import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/depots.dart';
import '../data/elevage.dart';
import '../data/modeles.dart';
import '../data/regroupement.dart';
import '../data/reproduction.dart';
import '../data/sante_stock.dart';
import '../widgets/formulaires_elevage.dart';
import '../widgets/formulaires_reproduction.dart';
import '../widgets/formulaires_sante_stock.dart';
import '../widgets/etats.dart';
import '../widgets/lepus_ui.dart';
import '../widgets/listes.dart';

/// « Aujourd'hui » : effectifs, tâches prioritaires (en retard, du jour), alertes, puis toutes les tâches.
class AccueilPage extends ConsumerWidget {
  const AccueilPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final taches = ref.watch(tachesProvider(ferme.id));
    final alertes = ref.watch(alertesProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => const <Alerte>[]);
    final animaux = ref.watch(animauxProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => null);
    final portees = ref.watch(porteesProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => null);
    final lots = ref.watch(lotsProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => null);
    final maintenant = DateTime.now();

    String n(int? x) => x == null ? '…' : '$x';
    final femelles = animaux?.where((a) => a.estFemelle).length;
    final males = animaux == null ? null : animaux.length - femelles!;
    final sousMere = portees?.where((p) => p.statut == 'allaitement').length;
    final enLots = lots?.where((l) => l.actif).fold<int>(0, (total, l) => total + l.effectif);
    final critiques = alertes.where((a) => a.gravite == Gravite.critique).length;
    final t = context.tons;

    return RefreshIndicator(
      onRefresh: () => actualiserTout(ref, ferme.id),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          SizedBox(
            height: 46,
            child: ListView(scrollDirection: Axis.horizontal, clipBehavior: Clip.none, children: [
              _Puce('Femelles · ${n(femelles)}', icone: Icons.female, accent: true, onTap: () => context.go('/reproducteurs')),
              _Puce('Mâles · ${n(males)}', icone: Icons.male, onTap: () => context.go('/reproducteurs')),
              _Puce('Portées · ${n(sousMere)}', onTap: () => context.go('/portees')),
              _Puce('Engraissement · ${n(enLots)}', onTap: () => context.go('/lots')),
            ]),
          ),
          const SizedBox(height: 22),
          taches.when(
            loading: () => const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
            error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(tachesProvider(ferme.id))),
            data: (l) => _CarteDuJour(taches: l, maintenant: maintenant, onTap: (x) => ouvrirTache(context, ref, x, ferme.id)),
          ),
          const SizedBox(height: 14),
          CarteVerre(
            rayon: 22,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            onTap: () => context.go('/alertes'),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Alertes', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 3),
                  Text(
                    alertes.isEmpty
                        ? 'Aucune alerte en cours'
                        : '${alertes.length} en attente${critiques > 0 ? ' · $critiques critique${critiques > 1 ? 's' : ''}' : ''}',
                    style: TextStyle(fontSize: 12, color: t.texteDiscret),
                  ),
                ]),
              ),
              if (critiques > 0) ...[
                const PastilleStatut(texte: 'Critique', couleur: couleurCritique),
                const SizedBox(width: 6),
              ],
              Icon(Icons.chevron_right, color: t.texteDiscret),
            ]),
          ),
          ...taches.maybeWhen<List<Widget>>(
            data: (l) => l.isEmpty
                ? const <Widget>[]
                : [
                    const TitreSection('Toutes les tâches'),
                    CarteVerre(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: ListeTaches(
                        taches: l,
                        maintenant: maintenant,
                        integree: true,
                        onTap: (x) => ouvrirTache(context, ref, x, ferme.id),
                      ),
                    ),
                  ],
            orElse: () => const <Widget>[],
          ),
        ],
      ),
    );
  }
}

/// Pastille d'effectif (raccourci vers la rubrique).
class _Puce extends StatelessWidget {
  const _Puce(this.texte, {required this.onTap, this.icone, this.accent = false});

  final String texte;
  final VoidCallback onTap;
  final IconData? icone;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final forme = StadiumBorder(side: BorderSide(color: accent ? t.accentBordure : t.bordure));
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: accent ? t.accentFond : t.verre,
        shape: forme,
        child: InkWell(
          customBorder: forme,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icone != null) ...[Icon(icone, size: 18, color: t.accent), const SizedBox(width: 6)],
              Text(texte, style: const TextStyle(fontSize: 14)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Carte « À faire aujourd'hui » : tâches en retard puis du jour, en tuiles.
class _CarteDuJour extends StatelessWidget {
  const _CarteDuJour({required this.taches, required this.maintenant, required this.onTap});

  final List<Tache> taches;
  final DateTime maintenant;
  final ValueChanged<Tache> onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final g = grouperTaches(taches, maintenant);
    final retard = g[Urgence.enRetard]!;
    final prioritaires = [...retard, ...g[Urgence.aujourdhui]!];
    return CarteVerre(
      rayon: 26,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.auto_awesome, size: 16, color: t.accent),
          const SizedBox(width: 6),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('À faire aujourd\'hui', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
              const SizedBox(height: 2),
              Text(
                prioritaires.isEmpty
                    ? 'Rien d\'urgent'
                    : '${prioritaires.length} tâche${prioritaires.length > 1 ? 's' : ''} · en retard d\'abord',
                style: TextStyle(fontSize: 12, color: t.texteDiscret),
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        if (prioritaires.isEmpty)
          Text('Rien de prévu ni en retard aujourd\'hui.', style: TextStyle(color: t.texteDoux))
        else
          LayoutBuilder(builder: (context, contraintes) {
            final nb = contraintes.maxWidth >= 560 ? 4 : 3;
            final visibles = prioritaires.take(nb).toList();
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (var i = 0; i < nb; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: i < visibles.length
                      ? _TuileTache(
                          tache: visibles[i],
                          enRetard: retard.contains(visibles[i]),
                          sousTitre: retard.contains(visibles[i])
                              ? 'En retard de ${joursDeRetard(visibles[i], maintenant)} j'
                              : visibles[i].assigneNom ?? 'Aujourd\'hui',
                          enAvant: i == 0,
                          onTap: () => onTap(visibles[i]),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ]);
          }),
        if (prioritaires.length > 3) ...[
          const SizedBox(height: 10),
          Text('Les ${prioritaires.length} tâches sont détaillées dans la liste ci-dessous.',
              style: TextStyle(fontSize: 12, color: t.texteDiscret)),
        ],
      ]),
    );
  }
}

class _TuileTache extends StatelessWidget {
  const _TuileTache({
    required this.tache,
    required this.sousTitre,
    required this.enRetard,
    required this.enAvant,
    required this.onTap,
  });

  final Tache tache;
  final String sousTitre;
  final bool enRetard;
  final bool enAvant;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final sombre = Theme.of(context).brightness == Brightness.dark;
    return CarteVerre(
      rayon: 18,
      padding: const EdgeInsets.all(10),
      surbrillance: enAvant,
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          height: 74,
          width: double.infinity,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: sombre
                ? const LinearGradient(colors: [Color(0xFF3A3326), Color(0xFF24201A)], begin: Alignment.topLeft, end: Alignment.bottomRight)
                : LinearGradient(colors: [t.accentFond, t.accentFond.withValues(alpha: 0.12)]),
          ),
          child: Icon(iconeTache(tache.type), size: 30, color: t.accent),
        ),
        const SizedBox(height: 10),
        Text(tache.titre, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, height: 1.25)),
        const SizedBox(height: 2),
        Text(sousTitre,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: enRetard ? couleurCritique : t.texteDoux)),
      ]),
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
        data: (l) => ListeAlertes(
          alertes: l,
          action: (a) => actionAlerte(a, ferme.role),
          onTap: (a) => ouvrirAlerte(context, ref, a, ferme.id),
        ),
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
  if (t.objetType == 'intervention' && t.type == 'soin') {
    await _ouvrirRappel(context, ref, t.objetId!, fermeId);
    return;
  }
  afficherMessage(context, 'La saisie « ${t.titre} » arrive dans une prochaine étape.');
}

/// Ouvre le rappel d'un soin (tâche ou alerte « rappel de soin »).
Future<void> _ouvrirRappel(BuildContext context, WidgetRef ref, String interventionId, String fermeId) async {
  try {
    final soins = await ref.read(interventionsProvider(fermeId).future);
    final s = soins.where((x) => x.id == interventionId).firstOrNull;
    if (!context.mounted) return;
    if (s == null) {
      afficherMessage(context, 'Soin introuvable : il a peut-être été annulé.', erreur: true);
      return;
    }
    if (!s.rappelAFaire) {
      afficherMessage(context, 'Ce rappel est déjà fait : actualisez (↻).');
      return;
    }
    await ouvrirSoin(context, rappelDe: s);
  } catch (e) {
    if (context.mounted) afficherMessage(context, 'Impossible d\'ouvrir le rappel : $e', erreur: true);
  }
}

/// Action proposée sur une alerte, selon son type et le rôle (null = aucune).
String? actionAlerte(Alerte a, String role) => switch (a.type) {
      'mortalite_anormale' when peutInvestiguer(role) && (a.objetType == 'lot' || a.objetType == 'portee') => 'Investiguer',
      'stock_bas' when peutAcheter(role) && a.objetType == 'produit' => 'Acheter',
      'rappel_soin' when peutSoigner(role) && a.objetType == 'intervention' => 'Faire',
      _ => null,
    };

Future<void> ouvrirAlerte(BuildContext context, WidgetRef ref, Alerte a, String fermeId) async {
  switch (a.type) {
    case 'mortalite_anormale':
      await ouvrirInvestigation(context, perimetre: a.objetType, sujetId: a.objetId, alerteId: a.id);
    case 'stock_bas':
      try {
        final produits = await ref.read(produitsProvider(fermeId).future);
        if (!context.mounted) return;
        await ouvrirAchat(context, produit: produits.where((p) => p.id == a.objetId).firstOrNull);
      } catch (e) {
        if (context.mounted) afficherMessage(context, 'Impossible d\'ouvrir l\'achat : $e', erreur: true);
      }
    case 'rappel_soin':
      await _ouvrirRappel(context, ref, a.objetId!, fermeId);
  }
}
