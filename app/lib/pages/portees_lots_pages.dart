import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/elevage.dart';
import '../data/reproduction.dart';
import '../widgets/etats.dart';
import '../widgets/formulaires_elevage.dart';
import '../widgets/defilant.dart';

// ---------------------------------------------------------------------
// Portées
// ---------------------------------------------------------------------

class PorteesPage extends ConsumerStatefulWidget {
  const PorteesPage({super.key});

  @override
  ConsumerState<PorteesPage> createState() => _PorteesPageState();
}

class _PorteesPageState extends ConsumerState<PorteesPage> {
  bool _sousLaMere = true;

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final portees = ref.watch(porteesProvider(ferme.id));
    final animaux = ref.watch(animauxProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => const <Animal>[]);
    final pesees = ref.watch(peseesProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => const <Pesee>[]);
    final ageSevrage = ref.watch(parametresProvider(ferme.id)).maybeWhen(data: (p) => (p['age_sevrage'] ?? 30).round(), orElse: () => 30);
    final meres = {for (final a in animaux) a.id: a};
    final maintenant = DateTime.now();

    return portees.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(porteesProvider(ferme.id))),
      data: (toutes) {
        final actives = toutes.where((p) => p.statut == 'allaitement' && p.effectif > 0).toList()
          ..sort((a, b) => a.dateNaissance.compareTo(b.dateNaissance));
        final autres = toutes.where((p) => !(p.statut == 'allaitement' && p.effectif > 0)).toList();
        final liste = _sousLaMere ? actives : autres;
        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(porteesProvider(ferme.id));
            ref.invalidate(peseesProvider(ferme.id));
          },
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Defilant(child: SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(value: true, label: Text('Sous la mère (${actives.length})')),
                    ButtonSegment(value: false, label: Text('Sevrées ou perdues (${autres.length})')),
                  ],
                  selected: {_sousLaMere},
                  onSelectionChanged: (s) => setState(() => _sousLaMere = s.first),
                )),
              ),
              if (liste.isEmpty) const EtatVide(icone: Icons.child_friendly, message: 'Aucune portée.'),
              for (final p in liste)
                _CartePortee(
                  portee: p,
                  mere: meres[p.mereId],
                  age: maintenant.difference(p.dateNaissance).inDays,
                  ageSevrage: ageSevrage,
                  pesee: dernierePesee(pesees, porteeId: p.id),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _CartePortee extends StatelessWidget {
  const _CartePortee({required this.portee, required this.mere, required this.age, required this.ageSevrage, this.pesee});

  final PorteeVue portee;
  final Animal? mere;
  final int age;
  final int ageSevrage;
  final Pesee? pesee;

  @override
  Widget build(BuildContext context) {
    final p = portee;
    final active = p.statut == 'allaitement' && p.effectif > 0;
    final aSevrer = active && age >= ageSevrage;
    final details = active
        ? [
            '$age jours',
            '${p.effectif} lapereau${p.effectif > 1 ? 'x' : ''}',
            if (pesee != null) '${poidsTexte(pesee!.poidsMoyenKg)} le ${dateFr(pesee!.date)}' else 'jamais pesée',
          ]
        : [
            p.statut == 'sevree' ? 'Sevrée' : 'Perdue',
            'née le ${dateFr(p.dateNaissance)}',
            '${p.nesVivants} nés vivants',
          ];
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: mere?.couleur ?? Theme.of(context).colorScheme.outlineVariant,
          foregroundColor: Colors.white,
          child: const Icon(Icons.child_friendly, size: 20),
        ),
        title: Row(children: [
          Flexible(child: Text('${p.code} · mère ${mere?.code ?? '?'}', overflow: TextOverflow.ellipsis)),
          if (aSevrer) ...[
            const SizedBox(width: 8),
            Text(age > ageSevrage + 2 ? 'sevrage en retard' : 'à sevrer',
                style: TextStyle(color: age > ageSevrage + 2 ? couleurCritique : couleurAttention, fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ]),
        subtitle: Text(details.join(' · ')),
        trailing: !active
            ? null
            : Row(mainAxisSize: MainAxisSize.min, children: [
                FilledButton.tonal(
                  onPressed: () => aSevrer ? ouvrirSevrage(context, p) : ouvrirControlePortee(context, p),
                  child: Text(aSevrer ? 'Sevrer' : 'Contrôle'),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Autres saisies',
                  onSelected: (choix) => switch (choix) {
                    'controle' => ouvrirControlePortee(context, p),
                    'sevrage' => ouvrirSevrage(context, p),
                    'adoption' => ouvrirAdoption(context, p),
                    'mortalite' => ouvrirMortalite(context,
                        sujetType: 'portee', sujetId: p.id, libelle: 'la portée ${p.code}', effectif: p.effectif),
                    _ => ouvrirSelection(context, sourceType: 'portee', sourceId: p.id, libelle: p.code),
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'controle', child: ListTile(leading: Icon(Icons.fact_check), title: Text('Contrôle et pesée'))),
                    PopupMenuItem(value: 'sevrage', child: ListTile(leading: Icon(Icons.call_split), title: Text('Sevrage vers un lot'))),
                    PopupMenuItem(value: 'adoption', child: ListTile(leading: Icon(Icons.swap_horiz), title: Text('Adoption par une autre mère'))),
                    PopupMenuItem(value: 'mortalite', child: ListTile(leading: Icon(Icons.heart_broken_outlined), title: Text('Mortalité'))),
                    PopupMenuItem(value: 'selection', child: ListTile(leading: Icon(Icons.star_outline), title: Text('Futur reproducteur'))),
                  ],
                ),
              ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Lots d'engraissement
// ---------------------------------------------------------------------

class LotsPage extends ConsumerStatefulWidget {
  const LotsPage({super.key});

  @override
  ConsumerState<LotsPage> createState() => _LotsPageState();
}

class _LotsPageState extends ConsumerState<LotsPage> {
  bool _actifs = true;

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final lots = ref.watch(lotsProvider(ferme.id));
    final pesees = ref.watch(peseesProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => const <Pesee>[]);
    final seuil = ref.watch(parametresProvider(ferme.id)).maybeWhen(data: (p) => p['seuil_mortalite_lot'] ?? 0.15, orElse: () => 0.15);

    return lots.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(lotsProvider(ferme.id))),
      data: (tous) {
        final actifs = tous.where((l) => l.actif).toList();
        final clos = tous.where((l) => !l.actif).toList();
        final liste = _actifs ? actifs : clos;
        final total = actifs.fold<int>(0, (s, l) => s + l.effectif);
        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(lotsProvider(ferme.id));
            ref.invalidate(peseesProvider(ferme.id));
          },
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Defilant(child: SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(value: true, label: Text('Actifs (${actifs.length} · $total lapins)')),
                    ButtonSegment(value: false, label: Text('Clôturés (${clos.length})')),
                  ],
                  selected: {_actifs},
                  onSelectionChanged: (s) => setState(() => _actifs = s.first),
                )),
              ),
              if (liste.isEmpty)
                EtatVide(
                  icone: Icons.groups,
                  message: _actifs ? 'Aucun lot actif. Les lots se créent au sevrage d\'une portée.' : 'Aucun lot clôturé.',
                ),
              for (final l in liste) _CarteLot(lot: l, pesee: dernierePesee(pesees, lotId: l.id), seuil: seuil),
            ],
          ),
        );
      },
    );
  }
}

class _CarteLot extends StatelessWidget {
  const _CarteLot({required this.lot, required this.seuil, this.pesee});

  final LotVue lot;
  final double seuil;
  final Pesee? pesee;

  @override
  Widget build(BuildContext context) {
    final l = lot;
    final taux = l.tauxMortalite ?? 0;
    final alerte = taux > seuil;
    final age = DateTime.now().difference(l.dateConstitution).inDays;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: Theme.of(context).colorScheme.primaryContainer,
          child: Text('${l.effectif}', style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
        title: Text('Lot ${l.code}${l.objectif == 'futurs_reproducteurs' ? ' · futurs reproducteurs' : ''}'),
        subtitle: Text([
          '${l.effectif} lapin${l.effectif > 1 ? 's' : ''}',
          'constitué le ${dateFr(l.dateConstitution)} ($age j)',
          if (l.morts > 0) '${l.morts} mort${l.morts > 1 ? 's' : ''} (${(taux * 100).toStringAsFixed(1).replaceAll('.', ',')} %)',
          if (pesee != null) '${poidsTexte(pesee!.poidsMoyenKg)} le ${dateFr(pesee!.date)}' else 'jamais pesé',
        ].join(' · '), style: alerte ? const TextStyle(color: couleurCritique) : null),
        trailing: !l.actif
            ? Text('Clôturé', style: TextStyle(color: Theme.of(context).colorScheme.outline))
            : Row(mainAxisSize: MainAxisSize.min, children: [
                FilledButton.tonal(onPressed: () => ouvrirPeseeLot(context, l), child: const Text('Peser')),
                PopupMenuButton<String>(
                  tooltip: 'Autres saisies',
                  onSelected: (choix) => switch (choix) {
                    'mortalite' => ouvrirMortalite(context,
                        sujetType: 'lot', sujetId: l.id, libelle: 'le lot ${l.code}', effectif: l.effectif),
                    'transfert' => ouvrirTransfert(context, l),
                    _ => ouvrirSelection(context, sourceType: 'lot', sourceId: l.id, libelle: 'lot ${l.code}'),
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'mortalite', child: ListTile(leading: Icon(Icons.heart_broken_outlined), title: Text('Mortalité'))),
                    PopupMenuItem(value: 'transfert', child: ListTile(leading: Icon(Icons.swap_horiz), title: Text('Transfert vers un autre lot'))),
                    PopupMenuItem(value: 'selection', child: ListTile(leading: Icon(Icons.star_outline), title: Text('Futur reproducteur'))),
                  ],
                ),
              ]),
      ),
    );
  }
}
