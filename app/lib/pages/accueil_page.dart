import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/comptes.dart';
import '../data/depots.dart';
import '../data/personnel_paie.dart';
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
import '../i18n/i18n.dart';
import '../widgets/abattage.dart';

/// « Aujourd'hui » (maquettes v2) : carte vedette des tâches prioritaires, effectifs,
/// tâches du jour en tuiles, alertes récentes, puis la liste complète des tâches.
/// Même écran sur les 4 formats ; seules la disposition et les tailles changent.
class AccueilPage extends ConsumerStatefulWidget {
  const AccueilPage({super.key});

  @override
  ConsumerState<AccueilPage> createState() => _AccueilPageState();
}

class _AccueilPageState extends ConsumerState<AccueilPage> {
  final _cleTaches = GlobalKey();
  String _recherche = '';

  void _voirToutesLesTaches() {
    final c = _cleTaches.currentContext;
    if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final taches = ref.watch(tachesProvider(ferme.id));
    final alertes = ref.watch(alertesProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => const <Alerte>[]);
    final animaux = ref.watch(animauxProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => null);
    final portees = ref.watch(porteesProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => null);
    final maintenant = DateTime.now();
    final format = context.format;
    final large = format != FormatEcran.telephone;
    final marge = switch (format) {
      FormatEcran.telephone => 20.0,
      FormatEcran.tablette => 34.0,
      _ => 32.0,
    };

    final femelles = animaux?.where((a) => a.estFemelle).length;
    final males = animaux == null ? null : animaux.length - femelles!;
    final sousMere = portees?.where((p) => p.statut == 'allaitement').length;

    final listeTaches = taches.maybeWhen(data: (l) => l, orElse: () => const <Tache>[]);
    final g = grouperTaches(listeTaches, maintenant);
    final retard = g[Urgence.enRetard]!;
    final prioritaires = [...retard, ...g[Urgence.aujourdhui]!];

    final vedette = CarteVedette(
      image: 'assets/images/aujourdhui.jpg',
      hauteur: large ? 170 : 172,
      largeurPhoto: large ? 0.55 : 0.58,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: large ? MainAxisAlignment.center : MainAxisAlignment.spaceBetween,
        children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('Aujourd\'hui', style: TextStyle(fontSize: 13, color: context.estSombre ? const Color(0xFFCFE3D7) : vertVif)),
            const SizedBox(height: 4),
            Text(
              taches.isLoading
                  ? '…'
                  : prioritaires.isEmpty
                      ? 'Rien d\'urgent'
                      : large
                          ? '${prioritaires.length} tâche${prioritaires.length > 1 ? 's' : ''} prioritaire${prioritaires.length > 1 ? 's' : ''}'
                          : '${prioritaires.length} tâche${prioritaires.length > 1 ? 's' : ''}\nprioritaire${prioritaires.length > 1 ? 's' : ''}',
              style: TextStyle(fontSize: large ? 30 : 24, height: 1.1, fontWeight: large ? FontWeight.w600 : FontWeight.w500, color: Colors.white),
            ),
            if (large && retard.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('${retard.length} en retard', style: const TextStyle(fontSize: 13, color: Color(0xFFE6F0EA))),
            ],
          ]),
          if (!large)
            Material(
              color: const Color(0xFFF4F7F5),
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: _voirToutesLesTaches,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('Voir tout', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: vertLepus2)),
                    SizedBox(width: 6),
                    Icon(Icons.chevron_right, size: 16, color: vertLepus2),
                  ]),
                ),
              ),
            ),
        ],
      ),
    );

    final stats = _CarteEffectifs(
      hauteur: large ? 170 : null,
      valeurs: [
        (femelles, 'femelles', '/reproducteurs'),
        (males, 'mâles', '/reproducteurs'),
        (sousMere, 'portées', '/portees'),
      ],
    );

    return RefreshIndicator(
      onRefresh: () => actualiserTout(ref, ferme.id),
      child: ListView(
        padding: EdgeInsets.fromLTRB(marge, 0, marge, 28),
        children: [
          // Recherche rapide : un lapin, une portée, un lot
          ChampRecherche(
            indication: 'Rechercher un lapin, une portée, un lot…',
            onChanged: (v) => setState(() => _recherche = v.trim().toLowerCase()),
          ),
          const SizedBox(height: 14),
          _BandeauDemandes(ferme: ferme),
          if (_recherche.isNotEmpty) ...[
            _ResultatsRecherche(
              recherche: _recherche,
              animaux: animaux ?? const [],
              portees: portees ?? const [],
              lots: ref.watch(lotsProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => const <LotVue>[]),
            ),
            const SizedBox(height: 18),
          ],
          if (large)
            Row(children: [
              Expanded(flex: 14, child: vedette),
              const SizedBox(width: 14),
              Expanded(flex: 10, child: stats),
            ])
          else ...[
            vedette,
            const SizedBox(height: 16),
            stats,
          ],
          const SizedBox(height: 18),
          Row(children: [
            const Expanded(child: TitreDeuxTons('À faire', 'aujourd\'hui')),
            if (listeTaches.isNotEmpty) TextButton(onPressed: _voirToutesLesTaches, child: const Text('Tout voir')),
          ]),
          const SizedBox(height: 6),
          taches.when(
            loading: () => const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
            error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(tachesProvider(ferme.id))),
            data: (_) => prioritaires.isEmpty
                ? CarteVerre(child: Text('Rien de prévu ni en retard aujourd\'hui.', style: TextStyle(color: context.tons.texteDoux)))
                : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (var i = 0; i < 3; i++) ...[
                      if (i > 0) SizedBox(width: large ? 12 : 10),
                      Expanded(
                        child: i < prioritaires.length
                            ? _TuileTache(
                                tache: prioritaires[i],
                                horizontale: large,
                                enRetard: retard.contains(prioritaires[i]),
                                sousTitre: retard.contains(prioritaires[i])
                                    ? 'En retard de ${joursDeRetard(prioritaires[i], maintenant)} j'
                                    : prioritaires[i].assigneNom ?? 'Aujourd\'hui',
                                onTap: () => ouvrirTache(context, ref, prioritaires[i], ferme.id),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ]),
          ),
          const SizedBox(height: 22),
          Row(children: [
            const Expanded(child: TitreDeuxTons('Alertes', 'récentes')),
            TextButton(onPressed: () => context.go('/alertes'), child: Text(alertes.isEmpty ? 'Voir' : 'Tout voir (${alertes.length})')),
          ]),
          const SizedBox(height: 6),
          if (alertes.isEmpty)
            CarteVerre(child: Text('Aucune alerte en cours.', style: TextStyle(color: context.tons.texteDoux)))
          else
            LayoutBuilder(builder: (context, contraintes) {
              final colonnes = large ? 2 : 1;
              final largeur = (contraintes.maxWidth - 10 * (colonnes - 1)) / colonnes;
              return Wrap(spacing: 10, runSpacing: 10, children: [
                for (final a in trierAlertes(alertes).take(4))
                  SizedBox(
                    width: largeur,
                    child: _LigneAlerte(
                      alerte: a,
                      onTap: actionAlerte(a, ferme.role) == null
                          ? () => context.go('/alertes')
                          : () => ouvrirAlerte(context, ref, a, ferme.id),
                    ),
                  ),
              ]);
            }),
          if (listeTaches.isNotEmpty) ...[
            const SizedBox(height: 22),
            TitreDeuxTons('Toutes les', 'tâches', key: _cleTaches),
            const SizedBox(height: 10),
            CarteVerre(
              padding: const EdgeInsets.only(bottom: 8),
              child: ListeTaches(
                taches: listeTaches,
                maintenant: maintenant,
                integree: true,
                onTap: (x) => ouvrirTache(context, ref, x, ferme.id),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Résultats de la recherche rapide de l'accueil.
class _ResultatsRecherche extends StatelessWidget {
  const _ResultatsRecherche({required this.recherche, required this.animaux, required this.portees, required this.lots});

  final String recherche;
  final List<Animal> animaux;
  final List<PorteeVue> portees;
  final List<LotVue> lots;

  @override
  Widget build(BuildContext context) {
    bool contient(String? t) => t != null && t.toLowerCase().contains(recherche);
    final codesMeres = {for (final a in animaux) a.id: a.code};
    final lapins = animaux.where((a) => contient(a.code) || contient(a.couleurNom) || contient(a.raceNom)).take(8).toList();
    final p = portees.where((x) => contient(x.code) || contient(codesMeres[x.mereId])).take(6).toList();
    final l = lots.where((x) => contient(x.code) || contient('lot ${x.code}')).take(6).toList();
    final lignes = <Widget>[
      for (final a in lapins)
        LigneV2(
          icone: a.estFemelle ? Icons.female : Icons.male,
          couleur: a.couleur ?? couleurV2(context, TonV2.vert),
          titre: a.code,
          sousTitre: ['Reproducteur', a.couleurNom, a.raceNom].whereType<String>().join(' · '),
          onTap: () => context.go('/reproducteurs/${a.id}'),
        ),
      for (final x in p)
        LigneV2(
          icone: Icons.child_friendly_outlined,
          couleur: couleurV2(context, TonV2.bleu),
          titre: x.code,
          sousTitre: 'Portée · mère ${codesMeres[x.mereId] ?? '?'} · ${x.effectif} lapereau${x.effectif > 1 ? 'x' : ''}',
          onTap: () => context.go('/portees'),
        ),
      for (final x in l)
        LigneV2(
          texteBulle: '${x.effectif}',
          couleur: couleurV2(context, TonV2.terre),
          titre: 'Lot ${x.code}',
          sousTitre: 'Engraissement · ${x.effectif} lapin${x.effectif > 1 ? 's' : ''}${x.actif ? '' : ' · clôturé'}',
          onTap: () => context.go('/lots'),
        ),
    ];
    if (lignes.isEmpty) {
      return CarteVerre(child: Text('Aucun lapin, portée ni lot ne correspond à « $recherche ».', style: TextStyle(color: context.tons.texteDoux)));
    }
    return GrilleAdaptative(children: lignes);
  }
}

/// Carte blanche des effectifs : trois chiffres séparés par de fins traits.
class _CarteEffectifs extends StatelessWidget {
  const _CarteEffectifs({required this.valeurs, this.hauteur});

  final List<(int?, String, String)> valeurs;
  final double? hauteur;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return SizedBox(
      height: hauteur,
      child: CarteVerre(
        rayon: 20,
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          for (var i = 0; i < valeurs.length; i++)
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => context.go(valeurs[i].$3),
                child: Container(
                  decoration: BoxDecoration(
                    border: i < valeurs.length - 1 ? Border(right: BorderSide(color: t.bordure)) : null,
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(valeurs[i].$1 == null ? '…' : '${valeurs[i].$1}',
                        style: TextStyle(fontSize: hauteur != null ? 26 : 22, fontWeight: FontWeight.w600, color: t.accent)),
                    const SizedBox(height: 2),
                    Text(valeurs[i].$2, style: TextStyle(fontSize: 12, color: t.texteDiscret)),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Tuile d'une tâche prioritaire : verte (ou dorée) lumineuse, terre cuite si en retard.
class _TuileTache extends StatelessWidget {
  const _TuileTache({
    required this.tache,
    required this.sousTitre,
    required this.enRetard,
    required this.horizontale,
    required this.onTap,
  });

  final Tache tache;
  final String sousTitre;
  final bool enRetard;
  final bool horizontale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final sombre = context.estSombre;
    final texte = enRetard ? (sombre ? const Color(0xFFF0C9A8) : const Color(0xFF8A3A12)) : t.surAccent;
    final bulle = Container(
      width: horizontale ? 38 : 34,
      height: horizontale ? 38 : 34,
      // Clair (v2) : bulle vert vif sur la carte vert nuit, blanche sur la carte orange (retard)
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: sombre ? const Color(0x22FFFFFF) : (enRetard ? const Color(0xBFFFFFFF) : const Color(0x387BE08A)),
      ),
      child: Center(child: IconeTache(tache.type, size: 18, color: texte)),
    );
    final textes = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(tache.titre,
          maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w600, color: texte)),
      const SizedBox(height: 2),
      Text(sousTitre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: texte.withValues(alpha: 0.9))),
    ]);
    return CarteVerre(
      rayon: 18,
      padding: EdgeInsets.all(horizontale ? 14 : 12),
      surbrillance: true,
      nuit: true,
      couleur: enRetard ? (sombre ? terreCuite : orangeLepus) : null,
      onTap: onTap,
      child: horizontale
          ? Row(children: [bulle, const SizedBox(width: 12), Expanded(child: textes)])
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [bulle, const SizedBox(height: 8), textes]),
    );
  }
}

/// Ligne d'alerte récente : bulle colorée, message, étiquette du type.
class _LigneAlerte extends StatelessWidget {
  const _LigneAlerte({required this.alerte, required this.onTap});

  final Alerte alerte;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final sombre = context.estSombre;
    final couleur = switch (alerte.gravite) {
      Gravite.critique => sombre ? couleurCritique : const Color(0xFFB23E2C),
      Gravite.attention => sombre ? couleurAttention : const Color(0xFF8E5228),
      Gravite.info => sombre ? couleurInfo : const Color(0xFF7E5A0C),
    };
    return CarteVerre(
      rayon: 16,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onTap: onTap,
      child: Row(children: [
        BulleIcone(icone: iconeGravite(alerte.gravite), taille: 42, couleur: couleur, fond: couleur.withValues(alpha: 0.13)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(alerte.message, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(libelleGravite(alerte.gravite), style: TextStyle(fontSize: 12, color: t.texteDiscret)),
          ]),
        ),
        const SizedBox(width: 8),
        Flexible(child: PastilleStatut(texte: alerte.libelleType, couleur: couleur)),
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
          onEffacer: peutEffacerAlertes(ferme.role) ? (choisies) => _effacer(context, ref, ferme.id, choisies) : null,
        ),
      ),
    );
  }
}

Future<void> _effacer(BuildContext context, WidgetRef ref, String fermeId, List<Alerte> alertes) async {
  try {
    final n = await effacerAlertes(ref.read(supabaseProvider), fermeId, ids: [for (final a in alertes) a.id]);
    if (context.mounted) afficherMessage(context, n > 1 ? '$n alertes effacées' : (n == 1 ? 'Alerte effacée' : 'Rien à effacer'));
  } catch (e) {
    if (context.mounted) afficherMessage(context, messageLisible(e), erreur: true);
  } finally {
    ref.invalidate(alertesProvider(fermeId));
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
  if (t.objetType == 'lot' && t.type == 'abattage') {
    try {
      final lots = await ref.read(lotsProvider(fermeId).future);
      final l = lots.where((x) => x.id == t.objetId).firstOrNull;
      if (!context.mounted) return;
      if (l == null || !l.actif || l.effectif == 0) {
        afficherMessage(context, 'Ce lot n\'a plus de lapins : actualisez les tâches (↻).', erreur: true);
        return;
      }
      await ouvrirAbattage(context, l);
    } catch (e) {
      if (context.mounted) afficherMessage(context, 'Impossible d\'ouvrir la tâche : $e', erreur: true);
    }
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

/// Propriétaire et administrateur : demandes d'adhésion en attente → Personnel.
class _BandeauDemandes extends ConsumerWidget {
  const _BandeauDemandes({required this.ferme});
  final MaFerme ferme;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!peutGererComptes(ferme.role)) return const SizedBox.shrink();
    final n = ref.watch(demandesRecuesProvider(ferme.id)).maybeWhen(data: (l) => l.length, orElse: () => 0);
    if (n == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: CarteVerre(
        surbrillance: true,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        onTap: () => context.go('/personnel'),
        child: Row(children: [
          const Icon(Icons.group_add_outlined),
          const SizedBox(width: 12),
          Expanded(
            child: Text('$n demande${n > 1 ? 's' : ''} pour rejoindre la ferme',
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          const Text('Voir'),
          const Icon(Icons.chevron_right),
        ]),
      ),
    );
  }
}
