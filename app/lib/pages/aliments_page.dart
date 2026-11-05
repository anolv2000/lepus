// « Aliments servis » : granulés distribués chaque jour (matin, soir),
// stock restant des aliments, historique des 30 derniers jours.
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/depots.dart';
import '../data/elevage.dart';
import '../data/regroupement.dart';
import '../data/sante_stock.dart';
import '../widgets/etats.dart';
import '../widgets/formulaires_reproduction.dart';
import '../widgets/formulaires_sante_stock.dart';
import '../widgets/lepus_ui.dart';
import '../i18n/i18n.dart';

DateFormat get _jourLong => formatDate('EEEE d MMMM', 'EEEE, MMMM d');

/// Période affichée de l'historique (barre d'outils desktop).
enum _Plage { jours30, jours7, aujourdhui }

class AlimentsPage extends ConsumerStatefulWidget {
  const AlimentsPage({super.key});

  @override
  ConsumerState<AlimentsPage> createState() => _AlimentsPageState();
}

class _AlimentsPageState extends ConsumerState<AlimentsPage> {
  _Plage _plage = _Plage.jours30;
  String _recherche = '';

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final distributions = ref.watch(distributionsProvider(ferme.id));
    final produits = ref.watch(produitsProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => const <Produit>[]);
    final aliments = trierProduits(produits.where((p) => p.actif && p.estAliment));
    final parId = {for (final p in produits) p.id: p};
    final maintenant = DateTime.now();
    final aujourdhui = DateTime(maintenant.year, maintenant.month, maintenant.day);
    final desktop = context.grandEcran;

    return distributions.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(distributionsProvider(ferme.id))),
      data: (toutes) {
        final jours = grouperParJour(toutes);
        final duJour = jours.where((j) => j.jour == aujourdhui).firstOrNull;
        final momentsServis = {for (final d in duJour?.distributions ?? const <Distribution>[]) d.moment};
        final etatDuJour = momentsServis.contains('matin') && momentsServis.contains('soir')
            ? 'Matin et soir servis aujourd\'hui'
            : maintenant.hour >= 12 && !momentsServis.contains('soir') && momentsServis.isNotEmpty
                ? 'Repas du soir à enregistrer'
                : momentsServis.isEmpty
                    ? 'Rien d\'enregistré aujourd\'hui'
                    : 'Matin servi aujourd\'hui';

        // Historique filtré (période et recherche : barre d'outils desktop)
        final limite = switch (_plage) {
          _Plage.jours30 => aujourdhui.subtract(const Duration(days: 30)),
          _Plage.jours7 => aujourdhui.subtract(const Duration(days: 6)),
          _Plage.aujourdhui => aujourdhui,
        };
        final affiches = jours.where((j) {
          if (j.jour.isBefore(limite)) return false;
          if (_recherche.isEmpty) return true;
          final texte = '${_jourLong.format(j.jour)} ${_totaux(j, parId)}'.toLowerCase();
          return texte.contains(_recherche);
        }).toList();

        final servisParJour = aliments.fold<double>(0, (t, p) => t + (p.uniteStock == 'kg' ? p.consommationJour : 0));
        final servisAujourdhui = duJour == null ? 0.0 : _totalKg(duJour, parId);
        final marge = margeContenu(context);

        return RefreshIndicator(
          onRefresh: () => rafraichirSanteStock(ref, ferme.id),
          child: ListView(
            padding: EdgeInsets.fromLTRB(marge, 0, marge, 28),
            children: [
              if (peutMouvementerStock(ferme.role))
                ActionsRubrique(children: [
                  FilledButton.icon(
                    onPressed: () => ouvrirRation(context),
                    icon: const Icon(Icons.grass),
                    label: const Text('Servir des aliments'),
                  ),
                ]),

              // Desktop : stock des aliments en bandeau, avec les chiffres du jour
              BandeauDesktop(
                image: 'assets/images/aujourdhui.jpg',
                alignementPhoto: const Alignment(0.6, -0.2),
                surtitre: 'Stock des aliments',
                titre: aliments.isEmpty ? 'Aucun aliment' : aliments.take(2).map(_joursTexte).join(' · '),
                ligne: aliments.take(2).map((p) => p.nom).join(' · '),
                chiffres: [
                  for (final p in aliments.take(2))
                    ChiffreCle(_joursTexte(p), '${_nomCourt(p.nom)} · ${stockTexte(p)}',
                        couleur: etatStock(p) == EtatStock.ok ? null : couleurV2(context, TonV2.rouge)),
                  ChiffreCle('${nombreTexte(servisParJour)} kg', 'servis par jour'),
                  ChiffreCle('${nombreTexte(servisAujourdhui)} kg', 'servi aujourd\'hui',
                      couleur: servisAujourdhui == 0 ? couleurV2(context, TonV2.terre) : null),
                ],
              ),

              if (desktop) ...[
                BarreOutils(
                  recherche: ChampRecherche(
                    indication: 'Date ou type d\'aliment',
                    onChanged: (v) => setState(() => _recherche = v.trim().toLowerCase()),
                  ),
                  onglets: OngletsV2<_Plage>(
                    valeurs: [
                      (_Plage.jours30, '30 derniers jours'),
                      (_Plage.jours7, '7 jours'),
                      (_Plage.aujourdhui, 'Aujourd\'hui (${duJour?.distributions.length ?? 0})'),
                    ],
                    choisi: _plage,
                    onChoix: (p) => setState(() => _plage = p),
                  ),
                ),
                if (momentsServis.isEmpty)
                  BandeauInfo(
                    texte: 'Rien d\'enregistré aujourd\'hui : aucun aliment servi.',
                    couleur: couleurV2(context, TonV2.terre),
                    icone: Icons.schedule,
                  ),
              ] else ...[
                Text(etatDuJour,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: momentsServis.isEmpty ? couleurV2(context, TonV2.terre) : context.tons.texteDiscret,
                    )),
                // Stock des aliments : tuiles colorées (vert, terre cuite si bas, rouge si rupture)
                const SizedBox(height: 18),
                const TitreDeuxTons('Stock', 'des aliments', taille: 17),
                const SizedBox(height: 10),
                if (aliments.isEmpty)
                  CarteVerre(
                      child: Text('Aucun aliment dans les produits de la ferme (Stock → Nouveau produit).',
                          style: TextStyle(color: context.tons.texteDoux)))
                else
                  LayoutBuilder(builder: (context, c) {
                    final colonnes = c.maxWidth >= 900 ? 4 : (c.maxWidth >= 560 ? 3 : 2);
                    final largeur = (c.maxWidth - 10 * (colonnes - 1)) / colonnes;
                    return Wrap(spacing: 10, runSpacing: 10, children: [
                      for (final p in aliments) SizedBox(width: largeur, child: _TuileAliment(produit: p)),
                    ]);
                  }),
                const SizedBox(height: 22),
                const TitreDeuxTons('30', 'derniers jours', taille: 17),
                const SizedBox(height: 10),
              ],

              // Une ligne par jour : total en kg ; toucher la ligne montre le détail (et permet d'annuler)
              if (affiches.isEmpty)
                CarteVerre(child: Text('Aucun aliment servi sur la période.', style: TextStyle(color: context.tons.texteDoux))),
              GrilleAdaptative(children: [
                for (final j in affiches)
                  LigneV2(
                    icone: Icons.grass,
                    titre: j.jour == aujourdhui
                        ? 'Aujourd\'hui · ${_majuscule(_jourLong.format(j.jour))}'
                        : _majuscule(_jourLong.format(j.jour)),
                    sousTitre: _totaux(j, parId),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      PastilleStatut(texte: '${nombreTexte(_totalKg(j, parId))} kg', couleur: context.tons.accent),
                      Icon(Icons.chevron_right, color: context.tons.texteDiscret),
                    ]),
                    onTap: () => _detailJour(context, ref, j, parId, ferme.id, ferme.role),
                  ),
              ]),
            ],
          ),
        );
      },
    );
  }
}

/// « ≈ 7 j », « Rupture » : jours de stock restants d'un aliment.
String _joursTexte(Produit p) => p.quantite <= 0 ? 'Rupture' : (p.joursRestants == null ? stockTexte(p) : '≈ ${p.joursRestants} j');

/// « Granulés reproducteurs (Mère Plus) » → « reproducteurs (Mère Plus) ».
String _nomCourt(String nom) => nom.replaceFirst(RegExp(r'^Granulés\s+', caseSensitive: false), '');

/// Total des aliments servis en kg sur une journée.
double _totalKg(JourneeAliments j, Map<String, Produit> produits) => j.totalParProduit.entries
    .where((e) => (produits[e.key]?.uniteStock ?? 'kg') == 'kg')
    .fold<double>(0, (t, e) => t + e.value);

/// Détail d'une journée : chaque distribution (moment, aliment, quantité), avec annulation.
Future<void> _detailJour(BuildContext context, WidgetRef ref, JourneeAliments j, Map<String, Produit> parId, String fermeId, String role) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true, // au-dessus de la barre du bas
      isScrollControlled: true,
      builder: (_) => Consumer(builder: (feuille, r, _) {
        final lots = r.watch(lotsProvider(fermeId)).maybeWhen(data: (l) => l, orElse: () => const <LotVue>[]);
        final moi = r.watch(supabaseProvider).auth.currentUser?.id;
        final maintenant = DateTime.now();
        return SafeArea(
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
              child: Text(_majuscule(_jourLong.format(j.jour)), style: Theme.of(feuille).textTheme.titleLarge),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
              child: Text(_totaux(j, parId), style: TextStyle(color: feuille.tons.texteDiscret)),
            ),
            for (final d in j.distributions)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: LigneV2(
                  icone: d.moment == 'soir' ? Icons.nights_stay_outlined : Icons.wb_sunny_outlined,
                  couleur: couleurV2(feuille, d.moment == 'soir' ? TonV2.bleu : TonV2.or),
                  titre: '${parId[d.produitId]?.nom ?? '?'} · ${quantiteTexte(d.quantite, parId[d.produitId]?.uniteStock ?? 'kg')}',
                  sousTitre: [
                    libellesMoments[d.moment] ?? '',
                    d.cible == 'lot' ? 'Lot ${lots.where((l) => l.id == d.lotId).firstOrNull?.code ?? '?'}' : libellesCibles[d.cible] ?? '',
                  ].where((t) => t.isNotEmpty).join(' · '),
                  trailing: peutAnnulerDistribution(d, role, moi, maintenant)
                      ? IconButton(
                          tooltip: tr('Annuler cette saisie'),
                          icon: const Icon(Icons.undo),
                          onPressed: () async {
                            Navigator.of(feuille).pop();
                            await _annuler(context, ref, d, parId[d.produitId], fermeId);
                          },
                        )
                      : null,
                ),
              ),
          ]),
        );
      }),
    );

/// Tuile de stock d'un aliment : jours restants en grand.
class _TuileAliment extends StatelessWidget {
  const _TuileAliment({required this.produit});
  final Produit produit;

  @override
  Widget build(BuildContext context) {
    final p = produit;
    final fond = switch (etatStock(p)) {
      EtatStock.rupture => const Color(0xFFB23E2C),
      EtatStock.bas => context.estSombre ? terreCuite : orangeLepus,
      EtatStock.ok => context.estSombre ? context.tons.heros : vertLepus2,
    };
    final jours = p.quantite <= 0 ? 'Rupture' : (p.joursRestants == null ? stockTexte(p) : '≈ ${p.joursRestants} j');
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(18),
        boxShadow: context.estSombre ? null : const [BoxShadow(color: Color(0x1F1E2D26), blurRadius: 22, offset: Offset(0, 10))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(p.nom, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, height: 1.3, color: Color(0xE6FFFFFF))),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(jours, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: Colors.white)),
        ),
        const SizedBox(height: 4),
        Text(
          [stockTexte(p), if (p.consommationJour > 0) '${quantiteTexte(p.consommationJour, p.uniteStock)}/jour'].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, color: Color(0xD9FFFFFF)),
        ),
      ]),
    );
  }
}

String _majuscule(String t) => t.isEmpty ? t : '${t[0].toUpperCase()}${t.substring(1)}';

/// « Granulés reproducteurs 18 kg · Granulés engraissement 7 kg »
String _totaux(JourneeAliments j, Map<String, Produit> produits) => [
      for (final e in j.totalParProduit.entries)
        '${produits[e.key]?.nom ?? '?'} ${quantiteTexte(e.value, produits[e.key]?.uniteStock ?? 'kg')}',
    ].join(' · ');

/// Annulation d'un aliment servi saisi par erreur : motif obligatoire, le stock est rétabli.
Future<void> _annuler(BuildContext context, WidgetRef ref, Distribution d, Produit? p, String fermeId) async {
  final motif = await demanderMotif(
      context,
      'Annuler « ${p?.nom ?? 'aliment'} · ${quantiteTexte(d.quantite, p?.uniteStock ?? 'kg')} » ? '
      'La quantité revient dans le stock. La saisie reste visible dans l\'historique de la base, marquée annulée.',
      titre: 'Annuler cette saisie ?');
  if (motif == null || !context.mounted) return;
  try {
    await annulerMouvementStock(ref.read(supabaseProvider), operationId: nouvelleOperation(), mouvementId: d.id, motif: motif);
    await rafraichirSanteStock(ref, fermeId);
    if (context.mounted) afficherMessage(context, 'Saisie annulée, stock rétabli.');
  } catch (e) {
    if (context.mounted) afficherMessage(context, messageLisible(e), erreur: true);
  }
}
