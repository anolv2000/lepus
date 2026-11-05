// Suivi d'une portée : courbe des poids, gain moyen quotidien, historique des pesées.
// Lecture seule pour tous les rôles qui voient les portées (dont l'animalier).
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/croissance.dart';
import '../data/elevage.dart';
import '../data/reproduction.dart';
import '../widgets/etats.dart';
import '../widgets/formulaires_elevage.dart';
import '../widgets/graphique_poids.dart';
import '../widgets/lepus_ui.dart';
import '../i18n/i18n.dart';

class SuiviPorteePage extends ConsumerWidget {
  const SuiviPorteePage({super.key, required this.porteeId});

  final String porteeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final portees = ref.watch(porteesProvider(ferme.id));
    final pesees = ref.watch(peseesProvider(ferme.id));
    final animaux = ref.watch(animauxProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => const <Animal>[]);
    final ageSevrage = ref.watch(parametresProvider(ferme.id)).maybeWhen(data: (p) => (p['age_sevrage'] ?? 30).round(), orElse: () => 30);

    return switch ((portees, pesees)) {
      (AsyncError(:final error), _) || (_, AsyncError(:final error)) => EtatErreur(
          erreur: error,
          reessayer: () {
            ref.invalidate(porteesProvider(ferme.id));
            ref.invalidate(peseesProvider(ferme.id));
          }),
      (AsyncData(value: final lp), AsyncData(value: final lpe)) => () {
          final p = lp.where((x) => x.id == porteeId).firstOrNull;
          if (p == null) return const EtatVide(icone: Icons.child_friendly, message: 'Portée introuvable.');
          final mere = animaux.where((a) => a.id == p.mereId).firstOrNull;
          final reference = mere?.raceId == null
              ? const <(int, double)>[]
              : ref.watch(courbeCroissanceProvider(mere!.raceId!)).maybeWhen(data: (c) => c, orElse: () => const <(int, double)>[]);
          return _Suivi(
            portee: p,
            mere: mere,
            points: suiviPoids(lpe, porteeId: p.id, naissance: p.dateNaissance),
            reference: reference,
            ageSevrage: ageSevrage,
            peutSaisir: peutAjouterReproducteur(ferme.role),
            rafraichir: () async {
              ref.invalidate(porteesProvider(ferme.id));
              ref.invalidate(peseesProvider(ferme.id));
            },
          );
        }(),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}

class _Suivi extends StatelessWidget {
  const _Suivi({
    required this.portee,
    required this.mere,
    required this.points,
    required this.reference,
    required this.ageSevrage,
    required this.peutSaisir,
    required this.rafraichir,
  });

  final PorteeVue portee;
  final Animal? mere;
  final List<PointPoids> points;
  final List<(int, double)> reference;
  final int ageSevrage;
  final bool peutSaisir;
  final Future<void> Function() rafraichir;

  @override
  Widget build(BuildContext context) {
    final p = portee;
    final t = context.tons;
    final marge = margeContenu(context);
    final active = p.statut == 'allaitement' && p.effectif > 0;
    final age = joursEntre(p.dateNaissance, DateTime.now());
    final dernier = points.lastOrNull;
    final gain = gainMoyen(points);
    final mortalite = mortaliteSousLaMere(p);
    final attendu = dernier == null ? null : poidsAttendu(reference, dernier.ageJours);
    final statut = switch (p.statut) { 'sevree' => 'Sevrée', 'perdue' => 'Perdue', _ => 'Sous la mère' };

    final chiffres = <(String, String)>[
      (dernier == null ? '—' : poidsTexte(dernier.poidsMoyenKg), 'dernier poids moyen'),
      (gain == null ? '—' : '${gain.round()} g/j', 'gain moyen quotidien'),
      ('${points.length}', points.length > 1 ? 'pesées' : 'pesée'),
      (active ? '${p.effectif}/${p.nesVivants}' : '${p.sevres}/${p.nesVivants}', active ? 'vivants / nés vivants' : 'sevrés / nés vivants'),
      (mortalite == null ? '—' : '${(mortalite * 100).round()} %', 'mortalité sous la mère'),
      if (attendu != null) (poidsTexte(attendu), 'poids attendu à J${dernier!.ageJours}'),
    ];

    return RefreshIndicator(
      onRefresh: rafraichir,
      child: ListView(
        padding: EdgeInsets.fromLTRB(marge, 0, marge, 28),
        children: [
          Text(p.code, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w600, letterSpacing: -0.5)),
          const SizedBox(height: 2),
          Text(
            [
              statut,
              'mère ${mere?.code ?? '?'}',
              'née le ${dateFr(p.dateNaissance)}',
              if (active) '$age jours',
            ].join(' · '),
            style: TextStyle(fontSize: 13, color: t.texteDiscret),
          ),
          const SizedBox(height: 14),
          CarteVerre(
            rayon: 18,
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
            child: LayoutBuilder(builder: (context, c) {
              final colonnes = c.maxWidth >= 600 ? 3 : 2;
              final l = c.maxWidth / colonnes;
              return Wrap(runSpacing: 14, children: [
                for (final (valeur, libelle) in chiffres)
                  SizedBox(
                    width: l,
                    child: Column(children: [
                      Text(valeur, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(libelle, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, height: 1.25, color: t.texteDiscret)),
                    ]),
                  ),
              ]);
            }),
          ),
          if (active && peutSaisir) ...[
            const SizedBox(height: 14),
            Wrap(spacing: 10, runSpacing: 10, children: [
              FilledButton.icon(
                onPressed: () => ouvrirControlePortee(context, p),
                icon: const Icon(Icons.monitor_weight_outlined),
                label: const Text('Contrôle et pesée'),
              ),
            ]),
          ],
          const SizedBox(height: 14),
          GraphiquePoids(
            titre: 'Poids moyen des lapereaux',
            courbes: [CourbePoids(p.code, couleurV2(context, TonV2.vert), points)],
            reference: reference,
            aide: reference.isEmpty ? null : 'Pointillés : poids attendu pour la race de la mère',
          ),
          const SizedBox(height: 22),
          TitreDeuxTons('Historique des', 'pesées (${points.length})'),
          const SizedBox(height: 10),
          if (points.isEmpty)
            CarteVerre(
              child: Text(
                active ? 'Aucune pesée : utilisez « Contrôle et pesée » chaque semaine.' : 'Aucune pesée enregistrée pour cette portée.',
                style: TextStyle(color: t.texteDoux),
              ),
            ),
          GrilleAdaptative(children: [
            for (final x in points.reversed)
              LigneV2(
                icone: Icons.monitor_weight_outlined,
                couleur: x.ageJours > ageSevrage ? couleurV2(context, TonV2.terre) : couleurV2(context, TonV2.vert),
                titre: '${dateFr(x.date)} · J${x.ageJours}',
                sousTitre: [
                  '${poidsTexte(x.poidsMoyenKg)} en moyenne',
                  '${x.nb} pesé${x.nb > 1 ? 's' : ''}',
                  if (x.gainGJour != null) '${x.gainGJour! >= 0 ? '+' : ''}${x.gainGJour!.round()} g/j',
                ].join(' · '),
              ),
          ]),
        ],
      ),
    );
  }
}
