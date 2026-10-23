// « Reproduction » (maquette « Desktop — Reproduction », déclinée sur les 4 formats) :
// saillies à palper, femelles gestantes, saillies à vérifier, mises bas récentes.
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/reproduction.dart';
import '../widgets/etats.dart';
import '../widgets/formulaires_reproduction.dart';
import '../widgets/lepus_ui.dart';
import '../i18n/i18n.dart';

/// Onglets de l'écran : une section, ou toutes.
enum _Vue { aPalper, gestantes, aVerifier, misesBas, toutes }

class ReproductionPage extends ConsumerStatefulWidget {
  const ReproductionPage({super.key});

  @override
  ConsumerState<ReproductionPage> createState() => _ReproductionPageState();
}

class _ReproductionPageState extends ConsumerState<ReproductionPage> {
  _Vue _vue = _Vue.aPalper;
  String _recherche = '';

  @override
  Widget build(BuildContext context) {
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

    return RefreshIndicator(
      onRefresh: recharger,
      child: switch ((saillies, animaux)) {
        (AsyncError(:final error), _) || (_, AsyncError(:final error)) => EtatErreur(erreur: error, reessayer: recharger),
        (AsyncData(value: final ls), AsyncData(value: final la)) => _contenu(
            ls,
            {for (final a in la) a.id: a},
            {for (final p in portees.maybeWhen(data: (l) => l, orElse: () => const <PorteeVue>[])) p.id: p},
          ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Widget _contenu(List<SaillieVue> saillies, Map<String, Animal> animaux, Map<String, PorteeVue> portees) {
    final maintenant = DateTime.now();
    final jour = DateTime(maintenant.year, maintenant.month, maintenant.day);
    final g = regrouperSaillies(saillies, maintenant);
    String code(String id) => animaux[id]?.code ?? '?';
    bool enRetard(DateTime? d) => d != null && d.isBefore(jour);

    final aPalper = g[SectionReproduction.aPalper]!;
    final gestantes = g[SectionReproduction.gestantes]!;
    final aVerifier = g[SectionReproduction.aVerifier]!;
    final misesBas = g[SectionReproduction.misesBas]!;
    final retards = aPalper.where((s) => enRetard(s.palpationSuggeree)).length;
    final total = aPalper.length + gestantes.length + aVerifier.length + misesBas.length;

    // Lignes de chaque section
    Widget pastille(String femelleId) {
      final a = animaux[femelleId];
      return Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(shape: BoxShape.circle, color: (a?.couleur ?? context.tons.accent).withValues(alpha: 0.15)),
        child: Icon(Icons.female, size: 20, color: a?.couleur ?? context.tons.accent),
      );
    }

    Widget ligne({
      required SaillieVue s,
      required String titre,
      required String sousTitre,
      String? alerte,
      Color? couleurAlerte,
      Widget? action,
    }) =>
        CarteVerre(
          rayon: 16,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          onTap: () => context.go('/reproducteurs/${s.femelleId}'),
          child: Row(children: [
            pastille(s.femelleId),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(titre, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(sousTitre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: context.tons.texteDiscret)),
                if (alerte != null) ...[
                  const SizedBox(height: 2),
                  Text(alerte,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: couleurAlerte ?? context.tons.accent)),
                ],
              ]),
            ),
            if (action != null) ...[const SizedBox(width: 8), action],
          ]),
        );

    final rouge = couleurV2(context, TonV2.rouge);
    Widget lignePalpation(SaillieVue s) {
      final retard = enRetard(s.palpationSuggeree);
      return ligne(
        s: s,
        titre: '${code(s.femelleId)} × ${code(s.maleId)}',
        sousTitre: 'Saillie du ${dateFr(s.dateSaillie)}',
        alerte: retard ? 'Palpation en retard · prévue le ${dateFr(s.palpationSuggeree)}' : 'Palpation prévue le ${dateFr(s.palpationSuggeree)}',
        couleurAlerte: retard ? rouge : null,
        action: BoutonAction(
          libelle: 'Palper',
          onPressed: () => ouvrirPalpation(context, saillieId: s.id, femelle: code(s.femelleId), dateSaillie: s.dateSaillie),
        ),
      );
    }

    Widget ligneGestante(SaillieVue s) {
      final retard = enRetard(s.miseBasSuggeree);
      return ligne(
        s: s,
        titre: '${code(s.femelleId)} × ${code(s.maleId)}',
        sousTitre: 'Gestante · saillie du ${dateFr(s.dateSaillie)}',
        alerte: retard ? 'Mise bas attendue depuis le ${dateFr(s.miseBasSuggeree)}' : 'Mise bas attendue le ${dateFr(s.miseBasSuggeree)}',
        couleurAlerte: retard ? rouge : couleurV2(context, TonV2.or),
        action: BoutonAction(
          libelle: 'Mise bas',
          onPressed: () => ouvrirMiseBas(context, saillieId: s.id, femelle: code(s.femelleId), dateSaillie: s.dateSaillie),
        ),
      );
    }

    Widget ligneAVerifier(SaillieVue s) => ligne(
          s: s,
          titre: '${code(s.femelleId)} × ${code(s.maleId)}',
          sousTitre: 'Saillie du ${dateFr(s.dateSaillie)}${s.resultat == 'positive' ? ' · palpation positive' : ''}',
          alerte: 'Ni mise bas ni palpation négative : à régulariser',
          couleurAlerte: rouge,
          action: PopupMenuButton<String>(
            tooltip: tr('Régulariser'),
            onSelected: (choix) => choix == 'mise_bas'
                ? ouvrirMiseBas(context, saillieId: s.id, femelle: code(s.femelleId), dateSaillie: s.dateSaillie)
                : ouvrirPalpation(context, saillieId: s.id, femelle: code(s.femelleId), dateSaillie: s.dateSaillie),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'mise_bas', child: Text('Saisir la mise bas oubliée')),
              PopupMenuItem(value: 'palpation', child: Text('Saisir une palpation (négative)')),
            ],
          ),
        );

    Widget ligneMiseBas(SaillieVue s) {
      final p = s.porteeId == null ? null : portees[s.porteeId];
      return ligne(
        s: s,
        titre: p == null ? '${code(s.femelleId)} × ${code(s.maleId)}' : '${p.code} · ${code(s.femelleId)}',
        sousTitre: 'Née le ${dateFr(s.miseBasReelle)} · ${s.dureeGestation ?? '?'} j de gestation',
        alerte: p == null ? null : '${p.nesVivants} nés vivants · ${p.effectif} sous la mère',
        couleurAlerte: couleurV2(context, TonV2.bleu),
      );
    }

    // Recherche : femelle, mâle ou date de saillie
    bool garde(SaillieVue s) {
      if (_recherche.isEmpty) return true;
      final texte = '${code(s.femelleId)} ${code(s.maleId)} ${dateFr(s.dateSaillie)} ${dateIso(s.dateSaillie)}'.toLowerCase();
      return texte.contains(_recherche);
    }

    final lignes = <Widget>[
      if (_vue == _Vue.aPalper || _vue == _Vue.toutes) ...aPalper.where(garde).map(lignePalpation),
      if (_vue == _Vue.gestantes || _vue == _Vue.toutes) ...gestantes.where(garde).map(ligneGestante),
      if (_vue == _Vue.aVerifier || _vue == _Vue.toutes) ...aVerifier.where(garde).map(ligneAVerifier),
      if (_vue == _Vue.misesBas || _vue == _Vue.toutes) ...misesBas.where(garde).map(ligneMiseBas),
    ];
    final vide = switch (_vue) {
      _Vue.aPalper => 'Aucune saillie en attente de palpation.',
      _Vue.gestantes => 'Aucune femelle gestante.',
      _Vue.aVerifier => 'Aucune saillie sans suite.',
      _Vue.misesBas => 'Aucune mise bas ces 30 derniers jours.',
      _Vue.toutes => 'Aucune saillie en cours.',
    };
    final marge = margeContenu(context);

    return ListView(
      padding: EdgeInsets.fromLTRB(marge, 0, marge, 28),
      children: [
        ActionsRubrique(children: [
          FilledButton.icon(onPressed: () => ouvrirSaillie(context), icon: const Icon(Icons.favorite_border), label: const Text('Saillie')),
        ]),
        BandeauDesktop(
          image: 'assets/images/portee.jpg',
          alignementPhoto: const Alignment(0, -0.35),
          surtitre: 'Suivi de la reproduction',
          titre: '${aPalper.length} à palper · ${gestantes.length} gestante${gestantes.length > 1 ? 's' : ''}',
          ligne: retards == 0 ? 'Aucune palpation en retard' : '$retards palpation${retards > 1 ? 's' : ''} en retard',
          chiffres: [
            ChiffreCle('${aPalper.length}', 'à palper'),
            ChiffreCle('$retards', 'en retard', couleur: retards > 0 ? rouge : null),
            ChiffreCle('${gestantes.length}', 'gestantes'),
            ChiffreCle('${misesBas.length}', 'mises bas (30 j)'),
          ],
        ),
        BarreOutils(
          recherche: ChampRecherche(
            indication: 'Femelle, mâle ou date de saillie',
            onChanged: (v) => setState(() => _recherche = v.trim().toLowerCase()),
          ),
          onglets: OngletsV2<_Vue>(
            pleineLargeur: false,
            valeurs: [
              (_Vue.aPalper, 'À palper (${aPalper.length})'),
              (_Vue.gestantes, 'Gestantes (${gestantes.length})'),
              if (aVerifier.isNotEmpty) (_Vue.aVerifier, 'À vérifier (${aVerifier.length})'),
              (_Vue.misesBas, 'Mises bas (${misesBas.length})'),
              (_Vue.toutes, 'Toutes ($total)'),
            ],
            choisi: _vue,
            onChoix: (v) => setState(() => _vue = v),
          ),
        ),
        if (lignes.isEmpty) CarteVerre(child: Text(vide, style: TextStyle(color: context.tons.texteDoux))),
        GrilleAdaptative(children: lignes),
      ],
    );
  }
}
