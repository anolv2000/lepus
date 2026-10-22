import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/reproduction.dart';
import '../widgets/etats.dart';
import '../widgets/formulaires_reproduction.dart';
import '../widgets/defilant.dart';

Color couleurStatut(String? statut, ColorScheme c) => switch (statut) {
      'gestante' => couleurAttention,
      'allaitante' => couleurInfo,
      'saillie' => c.primary,
      _ => c.outline,
    };

/// Liste des reproducteurs actifs, avec recherche et filtre par sexe.
class ReproducteursPage extends ConsumerStatefulWidget {
  const ReproducteursPage({super.key});

  @override
  ConsumerState<ReproducteursPage> createState() => _ReproducteursPageState();
}

class _ReproducteursPageState extends ConsumerState<ReproducteursPage> {
  String _recherche = '';
  String _sexe = 'F';

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final animaux = ref.watch(animauxProvider(ferme.id));
    final maintenant = DateTime.now();

    return animaux.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(animauxProvider(ferme.id))),
      data: (liste) {
        final nbF = liste.where((a) => a.estFemelle).length;
        final filtres = liste
            .where((a) => _sexe == 'tous' || a.sexe == _sexe)
            .where((a) => _recherche.isEmpty ||
                a.code.toLowerCase().contains(_recherche) ||
                (a.couleurNom ?? '').toLowerCase().contains(_recherche) ||
                (a.raceNom ?? '').toLowerCase().contains(_recherche))
            .toList();
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(animauxProvider(ferme.id)),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Numéro, couleur de boucle ou race',
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _recherche = v.trim().toLowerCase()),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Defilant(child: SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'F', label: Text('Femelles ($nbF)')),
                    ButtonSegment(value: 'M', label: Text('Mâles (${liste.length - nbF})')),
                    ButtonSegment(value: 'tous', label: Text('Tous (${liste.length})')),
                  ],
                  selected: {_sexe},
                  onSelectionChanged: (s) => setState(() => _sexe = s.first),
                )),
              ),
              const SizedBox(height: 8),
              if (filtres.isEmpty) const EtatVide(icone: Icons.search_off, message: 'Aucun reproducteur trouvé.'),
              for (final a in filtres)
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: a.couleur ?? Theme.of(context).colorScheme.outlineVariant,
                    foregroundColor: Colors.white,
                    child: Icon(a.estFemelle ? Icons.female : Icons.male),
                  ),
                  title: Text(a.code),
                  subtitle: Text([
                    a.couleurNom,
                    a.raceNom,
                    '${ageTexte(a.dateNaissance, maintenant)}${a.naissanceEstimee ? ' (estimé)' : ''}',
                  ].whereType<String>().join(' · ')),
                  trailing: a.estFemelle && a.statutReproductif != null
                      ? Chip(
                          label: Text(libellesStatut[a.statutReproductif] ?? a.statutReproductif!),
                          side: BorderSide(color: couleurStatut(a.statutReproductif, Theme.of(context).colorScheme)),
                          labelStyle: TextStyle(color: couleurStatut(a.statutReproductif, Theme.of(context).colorScheme)),
                          visualDensity: VisualDensity.compact,
                        )
                      : null,
                  onTap: () => context.go('/reproducteurs/${a.id}'),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Fiche d'un reproducteur : identité, statut, actions, historique des saillies.
class FicheAnimalPage extends ConsumerWidget {
  const FicheAnimalPage({super.key, required this.animalId});

  final String animalId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final animaux = ref.watch(animauxProvider(ferme.id));
    final saillies = ref.watch(sailliesProvider(ferme.id));
    final portees = ref.watch(porteesProvider(ferme.id));

    return switch ((animaux, saillies)) {
      (AsyncError(:final error), _) || (_, AsyncError(:final error)) => EtatErreur(
          erreur: error,
          reessayer: () {
            ref.invalidate(animauxProvider(ferme.id));
            ref.invalidate(sailliesProvider(ferme.id));
          }),
      (AsyncData(value: final la), AsyncData(value: final ls)) => _Fiche(
          animalId: animalId,
          animaux: {for (final a in la) a.id: a},
          saillies: ls.where((s) => s.femelleId == animalId || s.maleId == animalId).toList(),
          portees: {for (final p in portees.maybeWhen(data: (l) => l, orElse: () => const <PorteeVue>[])) p.id: p},
        ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}

class _Fiche extends StatelessWidget {
  const _Fiche({required this.animalId, required this.animaux, required this.saillies, required this.portees});

  final String animalId;
  final Map<String, Animal> animaux;
  final List<SaillieVue> saillies;
  final Map<String, PorteeVue> portees;

  @override
  Widget build(BuildContext context) {
    final a = animaux[animalId];
    final theme = Theme.of(context);
    if (a == null) {
      return const EtatVide(icone: Icons.pets, message: 'Reproducteur introuvable (sorti du cheptel ?).');
    }
    final maintenant = DateTime.now();
    final enCours = saillies.where((s) => s.femelleId == a.id && (s.issue == 'en_attente_palpation' || s.issue == 'gestante' || s.issue == 'echec')).firstOrNull;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(children: [
          IconButton(tooltip: 'Retour à la liste', onPressed: () => context.go('/reproducteurs'), icon: const Icon(Icons.arrow_back)),
          const SizedBox(width: 4),
          CircleAvatar(
            radius: 28,
            backgroundColor: a.couleur ?? theme.colorScheme.outlineVariant,
            foregroundColor: Colors.white,
            child: Icon(a.estFemelle ? Icons.female : Icons.male, size: 30),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.code, style: theme.textTheme.headlineSmall),
              Text([a.estFemelle ? 'Femelle' : 'Mâle', a.couleurNom, a.raceNom].whereType<String>().join(' · ')),
            ]),
          ),
        ]),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(spacing: 32, runSpacing: 12, children: [
              _Info('Âge', '${ageTexte(a.dateNaissance, maintenant)}${a.naissanceEstimee ? ' (estimé)' : ''}'),
              _Info('Né(e) le', dateFr(a.dateNaissance)),
              if (a.robe != null) _Info('Robe', a.robe!),
              if (a.estFemelle) _Info('Statut', libellesStatut[a.statutReproductif] ?? '—'),
              if (a.estFemelle && (a.lapereauxSousMere ?? 0) > 0) _Info('Sous la mère', '${a.lapereauxSousMere} lapereaux'),
              if (a.estFemelle && a.statutReproductif == 'saillie') _Info('Palpation prévue', dateFr(a.palpationSuggeree)),
              if (a.estFemelle && a.statutReproductif == 'gestante') _Info('Mise bas attendue', dateFr(a.miseBasSuggeree)),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (a.estFemelle)
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: () => ouvrirSaillie(context, femelleId: a.id),
              icon: const Icon(Icons.favorite_border),
              label: const Text('Nouvelle saillie'),
            ),
          if (enCours != null && enCours.issue == 'en_attente_palpation')
            FilledButton.tonalIcon(
              onPressed: () => ouvrirPalpation(context, saillieId: enCours.id, femelle: a.code, dateSaillie: enCours.dateSaillie),
              icon: const Icon(Icons.touch_app),
              label: const Text('Palpation'),
            ),
          if (enCours != null && enCours.issue != 'en_attente_palpation')
            FilledButton.tonalIcon(
              onPressed: () => ouvrirMiseBas(context, saillieId: enCours.id, femelle: a.code, dateSaillie: enCours.dateSaillie),
              icon: const Icon(Icons.child_friendly),
              label: const Text('Mise bas'),
            ),
        ]),
        const SizedBox(height: 20),
        Text('Historique des saillies (${saillies.length})', style: theme.textTheme.titleMedium),
        if (saillies.isEmpty) const ListTile(title: Text('Aucune saillie enregistrée.')),
        for (final s in saillies)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(switch (s.issue) {
              'mise_bas' => Icons.child_friendly,
              'gestante' => Icons.pregnant_woman,
              'palpation_negative' => Icons.cancel_outlined,
              'echec' => Icons.report_problem_outlined,
              _ => Icons.hourglass_empty,
            }),
            title: Text('${dateFr(s.dateSaillie)} · avec ${animaux[a.estFemelle ? s.maleId : s.femelleId]?.code ?? 'un animal sorti'}'),
            subtitle: Text(_detail(s)),
          ),
      ],
    );
  }

  String _detail(SaillieVue s) {
    final issue = libellesIssue[s.issue] ?? s.issue;
    if (s.issue == 'mise_bas') {
      final p = s.porteeId == null ? null : portees[s.porteeId];
      return '$issue le ${dateFr(s.miseBasReelle)} (${s.dureeGestation} j)'
          '${p == null ? '' : ' · ${p.code} : ${p.nesVivants} vivants, ${p.nesMorts} morts-nés'}';
    }
    if (s.issue == 'gestante') return '$issue · mise bas attendue le ${dateFr(s.miseBasSuggeree)}';
    if (s.issue == 'en_attente_palpation') return '$issue le ${dateFr(s.palpationSuggeree)}';
    return issue;
  }
}

class _Info extends StatelessWidget {
  const _Info(this.libelle, this.valeur);

  final String libelle;
  final String valeur;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(libelle, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.outline)),
        Text(valeur, style: Theme.of(context).textTheme.bodyLarge),
      ]);
}
