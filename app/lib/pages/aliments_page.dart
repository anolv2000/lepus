// « Aliments servis » : granulés distribués chaque jour (matin, soir),
// stock restant des aliments, historique des 30 derniers jours.
import 'package:flutter/material.dart';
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

final _jourLong = DateFormat('EEEE d MMMM', 'fr_FR');

class AlimentsPage extends ConsumerWidget {
  const AlimentsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final distributions = ref.watch(distributionsProvider(ferme.id));
    final produits = ref.watch(produitsProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => const <Produit>[]);
    final lots = ref.watch(lotsProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => const <LotVue>[]);
    final aliments = trierProduits(produits.where((p) => p.actif && p.estAliment));
    final parId = {for (final p in produits) p.id: p};
    final moi = ref.watch(supabaseProvider).auth.currentUser?.id;
    final maintenant = DateTime.now();
    final aujourdhui = DateTime(maintenant.year, maintenant.month, maintenant.day);

    return distributions.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(distributionsProvider(ferme.id))),
      data: (toutes) {
        final jours = grouperParJour(toutes);
        final duJour = jours.where((j) => j.jour == aujourdhui).firstOrNull;
        final anciens = jours.where((j) => j.jour != aujourdhui).toList();
        final momentsServis = {for (final d in duJour?.distributions ?? const <Distribution>[]) d.moment};

        Widget ligne(Distribution d) {
          final p = parId[d.produitId];
          final cible = d.cible == 'lot'
              ? 'Lot ${lots.where((l) => l.id == d.lotId).firstOrNull?.code ?? '?'}'
              : libellesCibles[d.cible] ?? '';
          final annulable = peutAnnulerDistribution(d, ferme.role, moi, maintenant);
          return LigneV2(
            icone: d.moment == 'soir' ? Icons.nights_stay_outlined : Icons.wb_sunny_outlined,
            couleur: couleurV2(context, d.moment == 'soir' ? TonV2.bleu : TonV2.or),
            titre: '${p?.nom ?? '?'} · ${quantiteTexte(d.quantite, p?.uniteStock ?? 'kg')}',
            sousTitre: [libellesMoments[d.moment] ?? '', cible].where((t) => t.isNotEmpty).join(' · '),
            trailing: annulable
                ? IconButton(
                    tooltip: 'Annuler cette saisie',
                    icon: const Icon(Icons.undo),
                    onPressed: () => _annuler(context, ref, d, p, ferme.id),
                  )
                : null,
          );
        }

        final etatDuJour = momentsServis.contains('matin') && momentsServis.contains('soir')
            ? 'Matin et soir servis aujourd\'hui'
            : maintenant.hour >= 12 && !momentsServis.contains('soir') && momentsServis.isNotEmpty
                ? 'Repas du soir à enregistrer'
                : momentsServis.isEmpty
                    ? 'Rien d\'enregistré aujourd\'hui'
                    : 'Matin servi aujourd\'hui';
        final marge = margeContenu(context);
        final large = context.format != FormatEcran.telephone;

        return RefreshIndicator(
          onRefresh: () => rafraichirSanteStock(ref, ferme.id),
          child: ListView(
            padding: EdgeInsets.fromLTRB(marge, 0, marge, 28),
            children: [
              Text(etatDuJour,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: momentsServis.isEmpty ? couleurV2(context, TonV2.terre) : context.tons.texteDiscret,
                  )),
              const SizedBox(height: 10),
              if (peutMouvementerStock(ferme.role))
                Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: large ? null : double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => ouvrirRation(context),
                      icon: const Icon(Icons.grass),
                      label: const Text('Servir des aliments'),
                    ),
                  ),
                ),

              // Stock des aliments : tuiles colorées (vert, terre cuite si bas, rouge si rupture)
              const SizedBox(height: 20),
              const TitreDeuxTons('Stock', 'des aliments', taille: 17),
              const SizedBox(height: 10),
              if (aliments.isEmpty)
                CarteVerre(child: Text('Aucun aliment dans les produits de la ferme (Stock → Nouveau produit).', style: TextStyle(color: context.tons.texteDoux)))
              else
                LayoutBuilder(builder: (context, c) {
                  final colonnes = c.maxWidth >= 900 ? 4 : (c.maxWidth >= 560 ? 3 : 2);
                  final largeur = (c.maxWidth - 10 * (colonnes - 1)) / colonnes;
                  return Wrap(spacing: 10, runSpacing: 10, children: [
                    for (final p in aliments) SizedBox(width: largeur, child: _TuileAliment(produit: p)),
                  ]);
                }),

              // Aujourd'hui
              const SizedBox(height: 22),
              TitreDeuxTons('Aujourd\'hui', duJour == null ? '' : _totaux(duJour, parId), taille: 17),
              const SizedBox(height: 10),
              if (duJour == null)
                CarteVerre(child: Text('Aucun aliment servi enregistré aujourd\'hui.', style: TextStyle(color: context.tons.texteDoux)))
              else
                GrilleAdaptative(children: [for (final d in duJour.distributions) ligne(d)]),

              // Historique
              const SizedBox(height: 22),
              const TitreDeuxTons('30', 'derniers jours', taille: 17),
              const SizedBox(height: 10),
              if (anciens.isEmpty) CarteVerre(child: Text('Aucun historique.', style: TextStyle(color: context.tons.texteDoux))),
              GrilleAdaptative(children: [
                for (final j in anciens)
                  CarteVerre(
                    rayon: 16,
                    padding: EdgeInsets.zero,
                    child: Theme(
                      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        leading: BulleIcone(icone: Icons.grass, taille: 42, fond: context.tons.accent.withValues(alpha: 0.12)),
                        title: Text(_majuscule(_jourLong.format(j.jour)), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                        subtitle: Text(_totaux(j, parId), style: TextStyle(fontSize: 12, color: context.tons.texteDiscret)),
                        childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                        children: [for (final d in j.distributions) Padding(padding: const EdgeInsets.only(top: 6), child: ligne(d))],
                      ),
                    ),
                  ),
              ]),
            ],
          ),
        );
      },
    );
  }
}

/// Tuile de stock d'un aliment : jours restants en grand.
class _TuileAliment extends StatelessWidget {
  const _TuileAliment({required this.produit});
  final Produit produit;

  @override
  Widget build(BuildContext context) {
    final p = produit;
    final fond = switch (etatStock(p)) {
      EtatStock.rupture => const Color(0xFFB23E2C),
      EtatStock.bas => terreCuite,
      EtatStock.ok => context.tons.heros,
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
