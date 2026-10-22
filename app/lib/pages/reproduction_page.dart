import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/reproduction.dart';
import '../widgets/etats.dart';
import '../widgets/formulaires_reproduction.dart';
import '../widgets/lepus_ui.dart';

/// Reproduction : saillies à palper, femelles gestantes, saillies à vérifier, mises bas récentes.
class ReproductionPage extends ConsumerWidget {
  const ReproductionPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final saillies = ref.watch(sailliesProvider(ferme.id));
    final animaux = ref.watch(animauxProvider(ferme.id));
    final portees = ref.watch(porteesProvider(ferme.id));

    Future<void> recharger() async {
      ref.invalidate(sailliesProvider(ferme.id));
      ref.invalidate(animauxProvider(ferme.id));
      ref.invalidate(porteesProvider(ferme.id));
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => ouvrirSaillie(context),
        icon: const Icon(Icons.add),
        label: const Text('Saillie'),
      ),
      body: RefreshIndicator(
        onRefresh: recharger,
        child: switch ((saillies, animaux)) {
          (AsyncError(:final error), _) || (_, AsyncError(:final error)) =>
            EtatErreur(erreur: error, reessayer: recharger),
          (AsyncData(value: final ls), AsyncData(value: final la)) => _Contenu(
              saillies: ls,
              animaux: {for (final a in la) a.id: a},
              portees: {for (final p in portees.maybeWhen(data: (l) => l, orElse: () => const <PorteeVue>[])) p.id: p},
            ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

class _Contenu extends StatelessWidget {
  const _Contenu({required this.saillies, required this.animaux, required this.portees});

  final List<SaillieVue> saillies;
  final Map<String, Animal> animaux;
  final Map<String, PorteeVue> portees;

  @override
  Widget build(BuildContext context) {
    final maintenant = DateTime.now();
    final g = regrouperSaillies(saillies, maintenant);
    String code(String id) => animaux[id]?.code ?? '?';

    Widget section(String titre, Color couleur, List<SaillieVue> liste, String vide, Widget Function(SaillieVue) ligne) =>
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 20, 2, 6),
            child: Text('$titre (${liste.length})',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(color: couleur, fontWeight: FontWeight.bold)),
          ),
          if (liste.isEmpty) ListTile(dense: true, title: Text(vide)) else ...liste.map(ligne),
        ]);

    return ListView(
      padding: EdgeInsets.fromLTRB(margeContenu(context), 0, margeContenu(context), 96),
      children: [
        section('À palper', Theme.of(context).colorScheme.primary, g[SectionReproduction.aPalper]!,
            'Aucune saillie en attente de palpation.', (s) {
          final retard = s.palpationSuggeree != null && s.palpationSuggeree!.isBefore(DateTime(maintenant.year, maintenant.month, maintenant.day));
          return ListTile(
            leading: _Pastille(animaux[s.femelleId]),
            title: Text('${code(s.femelleId)} × ${code(s.maleId)}'),
            subtitle: Text('Saillie du ${dateFr(s.dateSaillie)} · palpation ${retard ? 'prévue le' : 'le'} ${dateFr(s.palpationSuggeree)}',
                style: retard ? const TextStyle(color: couleurCritique) : null),
            trailing: FilledButton.tonal(
              onPressed: () => ouvrirPalpation(context, saillieId: s.id, femelle: code(s.femelleId), dateSaillie: s.dateSaillie),
              child: const Text('Palper'),
            ),
            onTap: () => context.go('/reproducteurs/${s.femelleId}'),
          );
        }),
        section('Gestantes', couleurAttention, g[SectionReproduction.gestantes]!, 'Aucune femelle gestante.', (s) {
          return ListTile(
            leading: _Pastille(animaux[s.femelleId]),
            title: Text(code(s.femelleId)),
            subtitle: Text('Mise bas attendue le ${dateFr(s.miseBasSuggeree)} (saillie du ${dateFr(s.dateSaillie)})'),
            trailing: FilledButton.tonal(
              onPressed: () => ouvrirMiseBas(context, saillieId: s.id, femelle: code(s.femelleId), dateSaillie: s.dateSaillie),
              child: const Text('Mise bas'),
            ),
            onTap: () => context.go('/reproducteurs/${s.femelleId}'),
          );
        }),
        section('À vérifier', couleurCritique, g[SectionReproduction.aVerifier]!,
            'Aucune saillie sans suite.', (s) {
          return ListTile(
            leading: _Pastille(animaux[s.femelleId]),
            title: Text(code(s.femelleId)),
            subtitle: Text('Saillie du ${dateFr(s.dateSaillie)} : ni mise bas ni palpation négative '
                '${s.resultat == 'positive' ? '(palpation positive)' : ''}'),
            trailing: PopupMenuButton<String>(
              tooltip: 'Régulariser',
              onSelected: (choix) => choix == 'mise_bas'
                  ? ouvrirMiseBas(context, saillieId: s.id, femelle: code(s.femelleId), dateSaillie: s.dateSaillie)
                  : ouvrirPalpation(context, saillieId: s.id, femelle: code(s.femelleId), dateSaillie: s.dateSaillie),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'mise_bas', child: Text('Saisir la mise bas oubliée')),
                PopupMenuItem(value: 'palpation', child: Text('Saisir une palpation (négative)')),
              ],
            ),
            onTap: () => context.go('/reproducteurs/${s.femelleId}'),
          );
        }),
        section('Mises bas des 30 derniers jours', couleurInfo, g[SectionReproduction.misesBas]!, 'Aucune mise bas récente.', (s) {
          final p = s.porteeId == null ? null : portees[s.porteeId];
          return ListTile(
            leading: _Pastille(animaux[s.femelleId]),
            title: Text(p?.code ?? code(s.femelleId)),
            subtitle: Text('Née le ${dateFr(s.miseBasReelle)} · ${p == null ? '' : '${p.nesVivants} nés vivants, ${p.effectif} sous la mère · '}'
                '${s.dureeGestation} j de gestation'),
            onTap: () => context.go('/reproducteurs/${s.femelleId}'),
          );
        }),
      ],
    );
  }
}

/// Pastille de la couleur de boucle.
class _Pastille extends StatelessWidget {
  const _Pastille(this.animal);

  final Animal? animal;

  @override
  Widget build(BuildContext context) => CircleAvatar(
        radius: 14,
        backgroundColor: animal?.couleur ?? Theme.of(context).colorScheme.outlineVariant,
        child: Icon(animal?.estFemelle == false ? Icons.male : Icons.female, size: 16, color: Colors.white),
      );
}
