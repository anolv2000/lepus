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
          return ListTile(
            dense: true,
            leading: Icon(d.moment == 'soir' ? Icons.nights_stay_outlined : Icons.wb_sunny_outlined),
            title: Text('${p?.nom ?? '?'} · ${quantiteTexte(d.quantite, p?.uniteStock ?? 'kg')}'),
            subtitle: Text([libellesMoments[d.moment] ?? '', cible].where((t) => t.isNotEmpty).join(' · ')),
            trailing: annulable
                ? IconButton(
                    tooltip: 'Annuler cette saisie',
                    icon: const Icon(Icons.undo),
                    onPressed: () => _annuler(context, ref, d, p, ferme.id),
                  )
                : null,
          );
        }

        return RefreshIndicator(
          onRefresh: () => rafraichirSanteStock(ref, ferme.id),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              if (peutMouvementerStock(ferme.role))
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Row(children: [
                    FilledButton.icon(
                      onPressed: () => ouvrirRation(context),
                      icon: const Icon(Icons.grass),
                      label: const Text('Servir des aliments'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        momentsServis.contains('matin') && momentsServis.contains('soir')
                            ? 'Matin et soir servis aujourd\'hui.'
                            : maintenant.hour >= 12 && !momentsServis.contains('soir') && momentsServis.isNotEmpty
                                ? 'Repas du soir à enregistrer.'
                                : momentsServis.isEmpty
                                    ? 'Rien d\'enregistré aujourd\'hui.'
                                    : '',
                        style: TextStyle(color: momentsServis.isEmpty ? couleurAttention : Theme.of(context).colorScheme.outline),
                      ),
                    ),
                  ]),
                ),

              // Stock des aliments
              const _Titre('Stock des aliments'),
              if (aliments.isEmpty)
                const ListTile(title: Text('Aucun aliment dans les produits de la ferme (Stock → Nouveau produit).')),
              for (final p in aliments)
                ListTile(
                  leading: Icon(Icons.inventory_2_outlined,
                      color: switch (etatStock(p)) {
                        EtatStock.rupture => couleurCritique,
                        EtatStock.bas => couleurAttention,
                        EtatStock.ok => Theme.of(context).colorScheme.primary,
                      }),
                  title: Text('${p.nom} · ${stockTexte(p)}'),
                  subtitle: Text([
                    if (p.consommationJour > 0) '${quantiteTexte(p.consommationJour, p.uniteStock)} servis par jour (7 derniers jours)',
                    if (p.joursRestants != null && p.quantite > 0) 'reste ≈ ${p.joursRestants} jour${p.joursRestants! > 1 ? 's' : ''}',
                    if (etatStock(p) == EtatStock.rupture) 'rupture : enregistrez un achat',
                  ].join(' · ')),
                ),

              // Aujourd'hui
              _Titre('Aujourd\'hui${duJour == null ? '' : ' · ${_totaux(duJour, parId)}'}'),
              if (duJour == null)
                const ListTile(title: Text('Aucun aliment servi enregistré aujourd\'hui.'))
              else
                for (final d in duJour.distributions) ligne(d),

              // Historique
              const _Titre('30 derniers jours'),
              if (anciens.isEmpty) const ListTile(title: Text('Aucun historique.')),
              for (final j in anciens)
                ExpansionTile(
                  title: Text(_majuscule(_jourLong.format(j.jour))),
                  subtitle: Text(_totaux(j, parId)),
                  children: [for (final d in j.distributions) ligne(d)],
                ),
            ],
          ),
        );
      },
    );
  }
}

String _majuscule(String t) => t.isEmpty ? t : '${t[0].toUpperCase()}${t.substring(1)}';

/// « Granulés reproducteurs 18 kg · Granulés engraissement 7 kg »
String _totaux(JourneeAliments j, Map<String, Produit> produits) => [
      for (final e in j.totalParProduit.entries)
        '${produits[e.key]?.nom ?? '?'} ${quantiteTexte(e.value, produits[e.key]?.uniteStock ?? 'kg')}',
    ].join(' · ');

class _Titre extends StatelessWidget {
  const _Titre(this.texte);
  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
        child: Text(texte,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w600)),
      );
}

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
