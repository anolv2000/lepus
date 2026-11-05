import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/elevage.dart';
import '../data/reproduction.dart';
import '../widgets/etats.dart';
import '../widgets/formulaires_elevage.dart';
import '../widgets/formulaires_reproduction.dart';
import '../widgets/defilant.dart';
import '../widgets/lepus_ui.dart';
import '../i18n/i18n.dart';

/// Couleur d'un statut reproductif (tons v2 en clair, or et bleu en sombre).
Color couleurStatut(BuildContext context, String? statut) => switch (statut) {
      'gestante' => couleurV2(context, TonV2.or),
      'allaitante' => couleurV2(context, TonV2.bleu),
      'saillie' => couleurV2(context, TonV2.terre),
      _ => couleurV2(context, TonV2.neutre),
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
        final marge = margeContenu(context);
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(animauxProvider(ferme.id)),
          child: ListView(
            padding: EdgeInsets.fromLTRB(marge, 0, marge, 28),
            children: [
              if (peutAjouterReproducteur(ferme.role))
                ActionsRubrique(children: [
                  FilledButton.icon(
                    onPressed: () => ouvrirAjoutReproducteur(context),
                    icon: const Icon(Icons.add),
                    label: const Text('Ajouter un reproducteur'),
                  ),
                ]),
              BandeauRubrique(
                image: 'assets/images/cheptel.jpg',
                alignementPhoto: const Alignment(0, -0.55),
                surtitre: 'Cheptel reproducteur',
                titre: '$nbF femelles · ${liste.length - nbF} mâles',
                ligne: '${liste.length} animaux actifs',
                chiffres: [
                  ('$nbF', 'femelles'),
                  ('${liste.length - nbF}', 'mâles'),
                  ('${liste.where((a) => a.statutReproductif == 'allaitante').length}', 'allaitantes'),
                ],
              ),
              const SizedBox(height: 14),
              LayoutBuilder(builder: (context, c) {
                final recherche = ChampRecherche(
                  indication: 'Numéro, couleur de boucle ou race',
                  onChanged: (v) => setState(() => _recherche = v.trim().toLowerCase()),
                );
                final onglets = Defilant(
                  child: SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: 'F', label: Text('Femelles ($nbF)')),
                      ButtonSegment(value: 'M', label: Text('Mâles (${liste.length - nbF})')),
                      ButtonSegment(value: 'tous', label: Text('Tous (${liste.length})')),
                    ],
                    selected: {_sexe},
                    onSelectionChanged: (s) => setState(() => _sexe = s.first),
                  ),
                );
                // Grand écran : recherche et onglets sur une ligne
                if (c.maxWidth >= 760) {
                  return Row(children: [Expanded(child: recherche), const SizedBox(width: 12), SizedBox(width: 380, child: onglets)]);
                }
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [recherche, const SizedBox(height: 12), onglets]);
              }),
              const SizedBox(height: 14),
              if (filtres.isEmpty) const EtatVide(icone: Icons.search_off, message: 'Aucun reproducteur trouvé.'),
              GrilleAdaptative(children: [
                for (final a in filtres)
                  LigneV2(
                    icone: a.estFemelle ? Icons.female : Icons.male,
                    couleur: a.couleur ?? couleurV2(context, TonV2.vert),
                    titre: a.code,
                    sousTitre: [
                      a.couleurNom,
                      a.raceNom,
                      '${ageTexte(a.dateNaissance, maintenant)}${a.naissanceEstimee ? ' (estimé)' : ''}',
                    ].whereType<String>().join(' · '),
                    trailing: a.estFemelle && a.statutReproductif != null
                        ? PastilleStatut(
                            texte: libellesStatut[a.statutReproductif] ?? a.statutReproductif!,
                            couleur: couleurStatut(context, a.statutReproductif),
                          )
                        : null,
                    onTap: () => context.go('/reproducteurs/${a.id}'),
                  ),
              ]),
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
          role: ferme.role,
          animaux: {for (final a in la) a.id: a},
          saillies: ls.where((s) => s.femelleId == animalId || s.maleId == animalId).toList(),
          portees: {for (final p in portees.maybeWhen(data: (l) => l, orElse: () => const <PorteeVue>[])) p.id: p},
        ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}

class _Fiche extends StatelessWidget {
  const _Fiche({required this.animalId, required this.role, required this.animaux, required this.saillies, required this.portees});

  final String animalId;
  final String role;
  final Map<String, Animal> animaux;
  final List<SaillieVue> saillies;
  final Map<String, PorteeVue> portees;

  @override
  Widget build(BuildContext context) {
    final a = animaux[animalId];
    if (a == null) {
      return const EtatVide(icone: Icons.pets, message: 'Reproducteur introuvable (sorti du cheptel ?).');
    }
    final maintenant = DateTime.now();
    final enCours = saillies.where((s) => s.femelleId == a.id && (s.issue == 'en_attente_palpation' || s.issue == 'gestante' || s.issue == 'echec')).firstOrNull;
    final t = context.tons;
    final large = context.format != FormatEcran.telephone;
    final marge = margeContenu(context);
    final age = '${ageTexte(a.dateNaissance, maintenant)}${a.naissanceEstimee ? ' (estimé)' : ''}';
    final nbPortees = saillies.where((s) => s.issue == 'mise_bas').length;
    final derniere = saillies.firstOrNull;
    final dernierPartenaire = derniere == null ? null : animaux[a.estFemelle ? derniere.maleId : derniere.femelleId]?.code;

    // Photo avec l'étiquette du statut
    final photo = Container(
      height: large ? 300 : 236,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), boxShadow: ombreCarte(context, flou: 36, y: 18)),
      child: Stack(fit: StackFit.expand, children: [
        Image.asset(
          a.estFemelle && a.statutReproductif == 'allaitante' ? 'assets/images/portee.jpg' : 'assets/images/cheptel.jpg',
          fit: BoxFit.cover,
          alignment: const Alignment(-0.1, -0.4),
          errorBuilder: (context, erreur, pile) => const SizedBox.shrink(),
        ),
        if (a.estFemelle && a.statutReproductif != null)
          Positioned(
            left: 12,
            top: 12,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(color: t.fond, borderRadius: BorderRadius.circular(16)),
              child: PastilleStatut(
                texte: libellesStatut[a.statutReproductif] ?? a.statutReproductif!,
                couleur: couleurStatut(context, a.statutReproductif),
              ),
            ),
          ),
      ]),
    );

    // Cycle de reproduction (femelles) : étapes franchies en vert
    final etape = switch (a.statutReproductif) { 'saillie' => 1, 'gestante' => 2, 'allaitante' => 3, _ => 0 };
    const etapes = ['Saillie', 'Palpation', 'Mise bas', 'Sevrage'];
    final cycle = CarteVerre(
      rayon: 18,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(child: Text('Cycle de reproduction', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
          Text(libellesStatut[a.statutReproductif] ?? '—', style: TextStyle(fontSize: 12, color: t.texteDiscret)),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          for (var i = 0; i < etapes.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(height: 5, decoration: BoxDecoration(borderRadius: BorderRadius.circular(3), color: i < etape ? t.accent : t.pale)),
                const SizedBox(height: 6),
                Text(etapes[i],
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: i == etape - 1 ? FontWeight.w700 : FontWeight.w400,
                      color: i == etape - 1 ? t.accent : t.texteDiscret,
                    )),
              ]),
            ),
          ],
        ]),
      ]),
    );

    // Chiffres clés
    final infos = <(String, String)>[
      (age, 'âge'),
      if (a.estFemelle) ('${a.lapereauxSousMere ?? 0}', 'lapereaux sous la mère'),
      ('$nbPortees', a.estFemelle ? 'portées' : 'portées obtenues'),
      (dernierPartenaire ?? '—', a.estFemelle ? 'dernier mâle' : 'dernière femelle'),
      if (a.estFemelle && a.statutReproductif == 'saillie') (dateFr(a.palpationSuggeree), 'palpation prévue'),
      if (a.estFemelle && a.statutReproductif == 'gestante') (dateFr(a.miseBasSuggeree), 'mise bas attendue'),
      if (a.robe != null) (a.robe!, 'robe'),
    ];
    final colonnes = large ? 2 : 3;
    final chiffres = CarteVerre(
      rayon: 18,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
      child: LayoutBuilder(builder: (context, c) {
        final l = c.maxWidth / colonnes;
        return Wrap(runSpacing: 14, children: [
          for (final (valeur, libelle) in infos)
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
    );

    final actions = Wrap(spacing: 10, runSpacing: 10, children: [
      if (a.estFemelle)
        FilledButton.icon(
          onPressed: () => ouvrirSaillie(context, femelleId: a.id),
          icon: const Icon(Icons.favorite_border),
          label: const Text('Nouvelle saillie'),
        ),
      if (enCours != null && enCours.issue == 'en_attente_palpation')
        OutlinedButton.icon(
          onPressed: () => ouvrirPalpation(context, saillieId: enCours.id, femelle: a.code, dateSaillie: enCours.dateSaillie),
          icon: const Icon(Icons.touch_app),
          label: const Text('Palpation'),
        ),
      if (enCours != null && enCours.issue != 'en_attente_palpation')
        OutlinedButton.icon(
          onPressed: () => ouvrirMiseBas(context, saillieId: enCours.id, femelle: a.code, dateSaillie: enCours.dateSaillie),
          icon: const Icon(Icons.child_friendly),
          label: const Text('Mise bas'),
        ),
      if (motifsSortiePour(role).isNotEmpty)
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: couleurV2(context, TonV2.rouge)),
          onPressed: () async {
            if (await ouvrirSortieReproducteur(context, a) && context.mounted) context.go('/reproducteurs');
          },
          icon: const Icon(Icons.logout),
          label: const Text('Retirer du cheptel'),
        ),
    ]);

    final (debut, fin) = (a.code.substring(0, (a.code.length / 2).floor()), a.code.substring((a.code.length / 2).floor()));
    final identite = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text.rich(
        TextSpan(children: [TextSpan(text: debut), TextSpan(text: fin, style: TextStyle(color: t.accent))]),
        style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w600, letterSpacing: -0.5, height: 1.1),
      ),
      const SizedBox(height: 2),
      Text([a.estFemelle ? 'Femelle' : 'Mâle', a.couleurNom == null ? null : 'Boucle ${a.couleurNom!.toLowerCase()}', a.raceNom, age]
          .whereType<String>()
          .join(' · '), style: TextStyle(fontSize: 13, color: t.texteDiscret)),
    ]);

    return ListView(
      padding: EdgeInsets.fromLTRB(marge, 0, marge, 28),
      children: [
        if (large)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: photo),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                identite,
                const SizedBox(height: 14),
                if (a.estFemelle) ...[cycle, const SizedBox(height: 12)],
                chiffres,
                const SizedBox(height: 14),
                actions,
              ]),
            ),
          ])
        else ...[
          photo,
          const SizedBox(height: 14),
          identite,
          const SizedBox(height: 14),
          if (a.estFemelle) ...[cycle, const SizedBox(height: 12)],
          chiffres,
          const SizedBox(height: 14),
          actions,
        ],
        const SizedBox(height: 22),
        TitreDeuxTons('Historique des', 'saillies (${saillies.length})'),
        const SizedBox(height: 10),
        if (saillies.isEmpty)
          CarteVerre(child: Text('Aucune saillie enregistrée.', style: TextStyle(color: t.texteDoux))),
        GrilleAdaptative(children: [
          for (final s in saillies)
            LigneV2(
              icone: switch (s.issue) {
                'mise_bas' => Icons.child_friendly,
                'gestante' => Icons.pregnant_woman,
                'palpation_negative' => Icons.cancel_outlined,
                'echec' => Icons.report_problem_outlined,
                _ => Icons.hourglass_empty,
              },
              couleur: switch (s.issue) {
                'mise_bas' => couleurV2(context, TonV2.bleu),
                'gestante' => couleurV2(context, TonV2.or),
                'palpation_negative' || 'echec' => couleurV2(context, TonV2.rouge),
                _ => couleurV2(context, TonV2.vert),
              },
              titre: '${dateFr(s.dateSaillie)} · avec ${animaux[a.estFemelle ? s.maleId : s.femelleId]?.code ?? 'un animal sorti'}',
              sousTitre: _detail(s),
            ),
        ]),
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
