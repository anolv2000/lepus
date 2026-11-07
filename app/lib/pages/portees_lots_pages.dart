import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/abattage.dart';
import '../data/elevage.dart';
import '../data/reproduction.dart';
import '../widgets/abattage.dart';
import '../widgets/etats.dart';
import '../widgets/formulaires_elevage.dart';
import '../widgets/gestion_lots.dart';
import '../widgets/defilant.dart';
import '../widgets/lepus_ui.dart';
import '../widgets/listes.dart';
import '../i18n/i18n.dart';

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
        final lapereaux = actives.fold<int>(0, (t, p) => t + p.effectif);
        final enRetard = actives.where((p) => maintenant.difference(p.dateNaissance).inDays > ageSevrage + 2).length;
        final marge = margeContenu(context);
        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(porteesProvider(ferme.id));
            ref.invalidate(peseesProvider(ferme.id));
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(marge, 0, marge, 28),
            children: [
              BandeauRubrique(
                image: 'assets/images/accueil.jpg',
                alignementPhoto: const Alignment(-0.2, -0.6),
                surtitre: 'Sous la mère',
                titre: '${actives.length} portée${actives.length > 1 ? 's' : ''}',
                ligne: enRetard > 0
                    ? '$enRetard sevrage${enRetard > 1 ? 's' : ''} en retard à traiter'
                    : '$lapereaux lapereau${lapereaux > 1 ? 'x' : ''} sous la mère',
                chiffres: [
                  ('${actives.length}', 'sous la mère'),
                  ('$lapereaux', 'lapereaux'),
                  ('${autres.length}', 'sevrées ou perdues'),
                ],
              ),
              const SizedBox(height: 14),
              Defilant(
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: true, label: Text('Sous la mère (${actives.length})')),
                    ButtonSegment(value: false, label: Text('Sevrées ou perdues (${autres.length})')),
                  ],
                  selected: {_sousLaMere},
                  onSelectionChanged: (s) => setState(() => _sousLaMere = s.first),
                ),
              ),
              const SizedBox(height: 14),
              if (liste.isEmpty) const EtatVide(icone: Icons.child_friendly, message: 'Aucune portée.'),
              GrilleAdaptative(children: [
                for (final p in liste)
                  _CartePortee(
                    portee: p,
                    mere: meres[p.mereId],
                    age: maintenant.difference(p.dateNaissance).inDays,
                    ageSevrage: ageSevrage,
                    pesee: dernierePesee(pesees, porteeId: p.id),
                    role: ferme.role,
                  ),
              ]),
            ],
          ),
        );
      },
    );
  }
}

/// Suivi des poids d'une portée (même forme que les autres choix du menu).
Future<bool> _ouvrirSuivi(BuildContext context, PorteeVue p) async {
  context.go('/portees/${p.id}');
  return false;
}

class _CartePortee extends StatelessWidget {
  const _CartePortee({
    required this.portee,
    required this.mere,
    required this.age,
    required this.ageSevrage,
    required this.role,
    this.pesee,
  });

  final PorteeVue portee;
  final String role;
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
    final retard = aSevrer && age > ageSevrage + 2;
    final gestion = peutGererPortee(role);
    return LigneV2(
      icone: Icons.child_friendly_outlined,
      couleur: mere?.couleur ?? couleurV2(context, active ? TonV2.vert : TonV2.neutre),
      titre: p.code,
      sousTitre: ['mère ${mere?.code ?? '?'}', ...details].join(' · '),
      alerte: aSevrer ? (retard ? 'Sevrage en retard' : 'À sevrer') : null,
      couleurAlerte: retard ? couleurV2(context, TonV2.rouge) : couleurV2(context, TonV2.terre),
      onTap: () => context.go('/portees/${p.id}'),
      trailing: !active
          ? (gestion
              ? PopupMenuButton<String>(
                  tooltip: tr('Gérer la portée'),
                  onSelected: (choix) => choix == 'modifier' ? ouvrirModificationPortee(context, p) : ouvrirSuppressionPortee(context, p),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'modifier', child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Modifier la portée'))),
                    PopupMenuItem(value: 'supprimer', child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Supprimer la portée'))),
                  ],
                )
              : null)
          : Row(mainAxisSize: MainAxisSize.min, children: [
              BoutonAction(
                libelle: aSevrer ? 'Sevrer' : 'Contrôle',
                onPressed: () => aSevrer ? ouvrirSevrage(context, p) : ouvrirControlePortee(context, p),
              ),
              PopupMenuButton<String>(
                tooltip: tr('Autres saisies'),
                onSelected: (choix) => switch (choix) {
                  'controle' => ouvrirControlePortee(context, p),
                  'sevrage' => ouvrirSevrage(context, p),
                  'adoption' => ouvrirAdoption(context, p),
                  'mortalite' => ouvrirMortalite(context,
                      sujetType: 'portee', sujetId: p.id, libelle: 'la portée ${p.code}', effectif: p.effectif),
                  'suivi' => _ouvrirSuivi(context, p),
                  'modifier' => ouvrirModificationPortee(context, p),
                  'supprimer' => ouvrirSuppressionPortee(context, p),
                  _ => ouvrirSelection(context, sourceType: 'portee', sourceId: p.id, libelle: p.code),
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'suivi', child: ListTile(leading: Icon(Icons.show_chart), title: Text('Suivi des poids'))),
                  const PopupMenuItem(value: 'controle', child: ListTile(leading: Icon(Icons.fact_check), title: Text('Contrôle et pesée'))),
                  const PopupMenuItem(value: 'sevrage', child: ListTile(leading: IconeTache('sevrage'), title: Text('Sevrage vers un lot'))),
                  const PopupMenuItem(value: 'adoption', child: ListTile(leading: Icon(Icons.swap_horiz), title: Text('Adoption par une autre mère'))),
                  const PopupMenuItem(value: 'mortalite', child: ListTile(leading: Icon(Icons.heart_broken_outlined), title: Text('Mortalité'))),
                  const PopupMenuItem(value: 'selection', child: ListTile(leading: Icon(Icons.star_outline), title: Text('Futur reproducteur'))),
                  if (gestion) const PopupMenuDivider(),
                  if (gestion)
                    const PopupMenuItem(value: 'modifier', child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Modifier la portée'))),
                  if (gestion)
                    const PopupMenuItem(value: 'supprimer', child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Supprimer la portée'))),
                ],
              ),
            ]),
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
    final poidsAbattage = ref.watch(parametresProvider(ferme.id)).maybeWhen(data: (p) => p['poids_abattage'] ?? 2.5, orElse: () => 2.5);

    return lots.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(lotsProvider(ferme.id))),
      data: (tous) {
        final actifs = tous.where((l) => l.actif).toList();
        final clos = tous.where((l) => !l.actif).toList();
        final liste = _actifs ? actifs : clos;
        final total = actifs.fold<int>(0, (s, l) => s + l.effectif);
        final morts = actifs.fold<int>(0, (t, l) => t + l.morts);
        final marge = margeContenu(context);
        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(lotsProvider(ferme.id));
            ref.invalidate(peseesProvider(ferme.id));
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(marge, 0, marge, 28),
            children: [
              if (peutConstituerLot(ferme.role))
                ActionsRubrique(children: [
                  FilledButton.icon(
                    onPressed: () => ouvrirConstitutionLot(context),
                    icon: const Icon(Icons.add),
                    label: const Text('Constituer un lot'),
                  ),
                ]),
              BandeauRubrique(
                image: 'assets/images/cheptel.jpg',
                alignementPhoto: const Alignment(0, -0.2),
                surtitre: 'Lots actifs',
                titre: '$total lapin${total > 1 ? 's' : ''}',
                ligne: 'répartis en ${actifs.length} lot${actifs.length > 1 ? 's' : ''}',
                chiffres: [
                  ('${actifs.length}', 'lots actifs'),
                  ('$morts', 'morts dans les lots actifs'),
                  ('${clos.length}', 'lots clôturés'),
                ],
              ),
              const SizedBox(height: 14),
              Defilant(
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: true, label: Text('Actifs (${actifs.length} · $total lapins)')),
                    ButtonSegment(value: false, label: Text('Clôturés (${clos.length})')),
                  ],
                  selected: {_actifs},
                  onSelectionChanged: (s) => setState(() => _actifs = s.first),
                ),
              ),
              const SizedBox(height: 14),
              if (liste.isEmpty)
                EtatVide(
                  icone: Icons.groups,
                  message: _actifs
                      ? 'Aucun lot actif. Les lots se créent au sevrage d\'une portée, ou avec « Constituer un lot ».'
                      : 'Aucun lot clôturé.',
                ),
              GrilleAdaptative(children: [
                for (final l in liste)
                  _CarteLot(
                    lot: l,
                    pesee: dernierePesee(pesees, lotId: l.id),
                    seuil: seuil,
                    poidsAbattage: poidsAbattage,
                    role: ferme.role,
                  ),
              ]),
            ],
          ),
        );
      },
    );
  }
}

class _CarteLot extends StatelessWidget {
  const _CarteLot({required this.lot, required this.seuil, required this.poidsAbattage, required this.role, this.pesee});

  final LotVue lot;
  final double seuil;
  final double poidsAbattage;
  final String role;
  final Pesee? pesee;

  @override
  Widget build(BuildContext context) {
    final l = lot;
    final taux = l.tauxMortalite ?? 0;
    final alerte = taux > seuil;
    final age = DateTime.now().difference(l.dateConstitution).inDays;
    final abattable = l.objectif == 'engraissement' && peutAbattre(role);
    final gestion = peutGererLot(role);
    final pret = l.actif && l.objectif == 'engraissement' && lotPretAbattage(pesee?.poidsMoyenKg, poidsAbattage);
    return LigneV2(
      texteBulle: '${l.effectif}',
      couleur: couleurV2(context, l.actif ? TonV2.vert : TonV2.neutre),
      titre: 'Lot ${l.code}${l.objectif == 'futurs_reproducteurs' ? ' · futurs reproducteurs' : ''}',
      sousTitre: '${l.effectif} lapin${l.effectif > 1 ? 's' : ''} · constitué le ${dateFr(l.dateConstitution)} ($age j)',
      alerte: [
        if (l.morts > 0) '${l.morts} mort${l.morts > 1 ? 's' : ''} (${(taux * 100).toStringAsFixed(1).replaceAll('.', ',')} %)',
        if (pesee != null) '${poidsTexte(pesee!.poidsMoyenKg)} le ${dateFr(pesee!.date)}' else 'jamais pesé',
        if (pret) 'prêt pour l\'abattage',
      ].join(' · '),
      couleurAlerte: alerte
          ? couleurV2(context, TonV2.rouge)
          : pret
              ? couleurV2(context, TonV2.vert)
              : (l.morts > 0 ? couleurV2(context, TonV2.terre) : context.tons.texteDiscret),
      trailing: !l.actif
          ? Row(mainAxisSize: MainAxisSize.min, children: [
              PastilleStatut(texte: 'Clôturé', couleur: couleurV2(context, TonV2.neutre)),
              if (gestion)
                PopupMenuButton<String>(
                  tooltip: tr('Gérer le lot'),
                  onSelected: (choix) => choix == 'modifier' ? ouvrirModificationLot(context, l) : ouvrirSuppressionLot(context, l),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'modifier', child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Modifier le lot'))),
                    PopupMenuItem(value: 'supprimer', child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Supprimer le lot'))),
                  ],
                ),
            ])
          : Row(mainAxisSize: MainAxisSize.min, children: [
              if (pret && abattable)
                BoutonAction(libelle: 'Abattre', onPressed: () => ouvrirAbattage(context, l))
              else
                BoutonAction(libelle: 'Peser', onPressed: () => ouvrirPeseeLot(context, l)),
              PopupMenuButton<String>(
                tooltip: tr('Autres saisies'),
                onSelected: (choix) => switch (choix) {
                  'abattage' => ouvrirAbattage(context, l),
                  'pesee' => ouvrirPeseeLot(context, l),
                  'mortalite' => ouvrirMortalite(context,
                      sujetType: 'lot', sujetId: l.id, libelle: 'le lot ${l.code}', effectif: l.effectif),
                  'transfert' => ouvrirTransfert(context, l),
                  'nouveau' => ouvrirConstitutionLot(context, depuis: l),
                  'modifier' => ouvrirModificationLot(context, l),
                  'cloturer' => ouvrirClotureLot(context, l),
                  'supprimer' => ouvrirSuppressionLot(context, l),
                  _ => ouvrirSelection(context, sourceType: 'lot', sourceId: l.id, libelle: 'lot ${l.code}'),
                },
                itemBuilder: (_) => [
                  if (abattable && !pret)
                    const PopupMenuItem(value: 'abattage', child: ListTile(leading: Icon(Icons.ac_unit), title: Text('Abattage'))),
                  if (pret && abattable)
                    const PopupMenuItem(value: 'pesee', child: ListTile(leading: Icon(Icons.monitor_weight_outlined), title: Text('Pesée'))),
                  const PopupMenuItem(value: 'mortalite', child: ListTile(leading: Icon(Icons.heart_broken_outlined), title: Text('Mortalité'))),
                  const PopupMenuItem(value: 'transfert', child: ListTile(leading: Icon(Icons.swap_horiz), title: Text('Transfert vers un autre lot'))),
                  const PopupMenuItem(value: 'selection', child: ListTile(leading: Icon(Icons.star_outline), title: Text('Futur reproducteur'))),
                  if (peutConstituerLot(role) && l.effectif > 0)
                    const PopupMenuItem(value: 'nouveau', child: ListTile(leading: Icon(Icons.call_split), title: Text('Nouveau lot avec ces lapins'))),
                  if (gestion) const PopupMenuDivider(),
                  if (gestion)
                    const PopupMenuItem(value: 'modifier', child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Modifier le lot'))),
                  if (gestion)
                    const PopupMenuItem(value: 'cloturer', child: ListTile(leading: Icon(Icons.lock_outline), title: Text('Clôturer le lot'))),
                  if (gestion)
                    const PopupMenuItem(value: 'supprimer', child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Supprimer le lot'))),
                ],
              ),
            ]),
    );
  }
}
