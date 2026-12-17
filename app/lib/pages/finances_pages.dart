// Écrans de gestion : Ventes (et encaissements) et Dépenses.
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/depots.dart';
import '../data/elevage.dart';
import '../data/finances.dart';
import '../data/regroupement.dart';
import '../data/reproduction.dart';
import '../data/sante_stock.dart';
import '../widgets/etats.dart';
import '../widgets/formulaires_finances.dart';
import '../widgets/formulaires_reproduction.dart';
import '../widgets/defilant.dart';
import '../widgets/lepus_ui.dart';
import '../i18n/i18n.dart';
import '../data/abattage.dart';

List<T> _donnees<T>(AsyncValue<List<T>> v) => v.maybeWhen(data: (l) => l, orElse: () => <T>[]);

Map<String, String> _libelles(WidgetRef ref, String liste) => ref.watch(listesProvider).maybeWhen(
    data: (m) => {for (final v in m[liste] ?? const <ValeurListe>[]) v.code: v.libelle}, orElse: () => const {});

/// Sélecteur de mois : ‹ Octobre 2026 ›
class _ChoixMois extends StatelessWidget {
  const _ChoixMois({required this.mois, required this.onChange});
  final DateTime mois;
  final ValueChanged<DateTime> onChange;

  @override
  Widget build(BuildContext context) {
    final courant = moisDe(DateTime.now());
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      IconButton(
          tooltip: tr('Mois précédent'),
          onPressed: () => onChange(DateTime(mois.year, mois.month - 1)),
          icon: const Icon(Icons.chevron_left)),
      SizedBox(
          width: 170,
          child: Text(moisTexte(mois), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
      IconButton(
          tooltip: tr('Mois suivant'),
          onPressed: mois.isBefore(courant) ? () => onChange(DateTime(mois.year, mois.month + 1)) : null,
          icon: const Icon(Icons.chevron_right)),
    ]);
  }
}

/// Chiffre clé (montant + libellé).
class _Chiffre extends StatelessWidget {
  const _Chiffre(this.valeur, this.libelle);
  final String valeur;
  final String libelle;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(valeur, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
          Text(libelle, style: TextStyle(color: Theme.of(context).colorScheme.outline)),
        ]),
      );
}

// =====================================================================
// VENTES
// =====================================================================

class VentesPage extends ConsumerStatefulWidget {
  const VentesPage({super.key});

  @override
  ConsumerState<VentesPage> createState() => _VentesPageState();
}

class _VentesPageState extends ConsumerState<VentesPage> {
  DateTime _mois = moisDe(DateTime.now());
  String _vue = 'mois';

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final ventes = ref.watch(ventesProvider(ferme.id));
    final encaissements = _donnees(ref.watch(encaissementsProvider(ferme.id)));
    final categories = _libelles(ref, 'categorie_recette');
    final modes = _libelles(ref, 'mode_paiement');

    return ventes.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(ventesProvider(ferme.id))),
      data: (toutes) {
        final r = resumeVentes(toutes, encaissements, _mois);
        final aEncaisser = toutes.where((v) => v.aEncaisser).toList();
        final duMois = toutes.where((v) => memeMois(v.date, _mois)).toList();
        final autres = encaissements.where((e) => e.venteId == null).toList();
        return RefreshIndicator(
          onRefresh: () => rafraichirFinances(ref, ferme.id),
          child: ListView(
            padding: EdgeInsets.fromLTRB(margeContenu(context), 0, margeContenu(context), 28),
            children: [
              BandeauRubrique(
                image: 'assets/images/menu.jpg',
                alignementPhoto: const Alignment(0.1, -0.2),
                surtitre: 'Ventes · ${moisTexte(_mois).toLowerCase()}',
                titre: montantTexte(r.vendu),
                ligne: '${r.lapins} lapin${r.lapins > 1 ? 's' : ''} vendu${r.lapins > 1 ? 's' : ''} · ${montantTexte(r.encaisse)} encaissés',
                chiffres: [
                  ('${duMois.length}', 'ventes du mois'),
                  (montantTexte(r.aEncaisser), 'reste à encaisser'),
                  ('${aEncaisser.length}', 'ventes impayées'),
                ],
              ),
              if (peutVendre(ferme.role))
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Wrap(spacing: 8, runSpacing: 8, children: [
                    FilledButton.icon(onPressed: () => ouvrirVente(context), icon: const Icon(Icons.point_of_sale), label: const Text('Nouvelle vente')),
                    OutlinedButton.icon(
                        onPressed: () => ouvrirEncaissement(context), icon: const Icon(Icons.savings_outlined), label: const Text('Autre recette')),
                  ]),
                ),
              const SizedBox(height: 8),
              _ChoixMois(mois: _mois, onChange: (m) => setState(() => _mois = m)),
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 14, 0, 10),
                child: Defilant(child: SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'mois', label: Text('Ventes du mois (${duMois.length})')),
                    ButtonSegment(value: 'impayees', label: Text('À encaisser (${aEncaisser.length})')),
                    ButtonSegment(value: 'recettes', label: Text('Autres recettes (${autres.length})')),
                  ],
                  selected: {_vue},
                  onSelectionChanged: (s) => setState(() => _vue = s.first),
                )),
              ),
              if (_vue == 'recettes') ...[
                if (autres.isEmpty) const EtatVide(icone: Icons.savings_outlined, message: 'Aucune autre recette.'),
                for (final e in autres)
                  Card(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    child: ListTile(
                      leading: const Icon(Icons.savings_outlined),
                      title: Text('${categories[e.categorie] ?? e.categorie} · ${montantTexte(e.montant)}'),
                      subtitle: Text([dateFr(e.date), modes[e.mode] ?? e.mode, ?e.reference].join(' · ')),
                    ),
                  ),
              ] else ...[
                if ((_vue == 'mois' ? duMois : aEncaisser).isEmpty)
                  EtatVide(
                      icone: Icons.point_of_sale,
                      message: _vue == 'mois' ? 'Aucune vente en ${moisTexte(_mois).toLowerCase()}.' : 'Aucune vente à encaisser.'),
                for (final v in _vue == 'mois' ? duMois : aEncaisser) _CarteVente(vente: v),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _CarteVente extends StatelessWidget {
  const _CarteVente({required this.vente});
  final VenteVue vente;

  @override
  Widget build(BuildContext context) {
    final v = vente;
    final couleur = v.annulee ? Theme.of(context).colorScheme.outline : v.aEncaisser ? couleurAttention : null;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: CircleAvatar(child: Icon(v.annulee ? Icons.block : Icons.receipt_long, size: 20)),
        title: Text('${v.code} · ${v.clientNom ?? 'Client de passage'}',
            style: v.annulee ? const TextStyle(decoration: TextDecoration.lineThrough) : null),
        subtitle: Text([
          dateFr(v.date),
          montantTexte(v.montant),
          if (v.lapins > 0) '${v.lapins} lapin${v.lapins > 1 ? 's' : ''}',
          if (v.annulee) 'annulée' else if (v.aEncaisser) 'reste ${montantTexte(v.resteDu)}' else 'payée',
        ].join(' · '), style: couleur == null ? null : TextStyle(color: couleur)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _detailVente(context, v),
      ),
    );
  }
}

Future<void> _detailVente(BuildContext context, VenteVue v) => showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true, // au-dessus de la barre du bas
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.95,
        builder: (context, defilement) => _DetailVente(vente: v, defilement: defilement),
      ),
    );

class _DetailVente extends ConsumerWidget {
  const _DetailVente({required this.vente, required this.defilement});
  final VenteVue vente;
  final ScrollController defilement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ferme = ref.watch(sessionProvider).ferme!;
    // Relue dans la liste pour suivre un encaissement ou une annulation faits depuis cette fiche
    final v = _donnees(ref.watch(ventesProvider(ferme.id))).where((x) => x.id == vente.id).firstOrNull ?? vente;
    final lignes = ref.watch(lignesVenteProvider(v.id));
    final encaissements = _donnees(ref.watch(encaissementsProvider(ferme.id))).where((e) => e.venteId == v.id).toList();
    final lots = _donnees(ref.watch(lotsProvider(ferme.id)));
    final portees = _donnees(ref.watch(porteesProvider(ferme.id)));
    final animaux = _donnees(ref.watch(animauxProvider(ferme.id)));
    final modes = _libelles(ref, 'mode_paiement');
    return ListView(
      controller: defilement,
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        ListTile(
          title: Text('${v.code} · ${v.clientNom ?? 'Client de passage'}', style: Theme.of(context).textTheme.titleLarge),
          subtitle: Text([
            dateFr(v.date),
            ?v.clientTelephone,
            if (v.annulee) 'ANNULÉE${v.motifAnnulation == null ? '' : ' : ${v.motifAnnulation}'}',
          ].join(' · ')),
        ),
        if (!v.annulee)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              if (v.aEncaisser && peutVendre(ferme.role))
                FilledButton.icon(
                    onPressed: () => ouvrirEncaissement(context, vente: v),
                    icon: const Icon(Icons.payments_outlined),
                    label: Text('Encaisser ${montantTexte(v.resteDu)}')),
              if (v.validee && peutAnnulerVente(ferme.role))
                OutlinedButton.icon(
                    onPressed: () => _annulerVente(context, ref, v, ferme.id), icon: const Icon(Icons.block), label: const Text('Annuler la vente')),
            ]),
          ),
        const Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text('LIGNES')),
        ...switch (lignes) {
          AsyncData(:final value) => [
              for (final l in value)
                ListTile(
                  dense: true,
                  title: Text([
                    libellesTypesVente[l.type] ?? l.type,
                    if (l.quantite != null) nombreTexte(l.quantite!),
                    if (l.poidsKg != null) '${nombreTexte(l.poidsKg!)} kg',
                  ].join(' · ')),
                  subtitle: l.lotId == null && l.porteeId == null && l.animalId == null
                      ? null
                      : Text(libelleSujet(l.lotId != null ? 'lot' : l.porteeId != null ? 'portee' : 'animal',
                          l.lotId ?? l.porteeId ?? l.animalId, lots: lots, portees: portees, animaux: animaux)),
                  trailing: Text(montantTexte(l.montant)),
                ),
            ],
          AsyncError(:final error) => [ListTile(title: Text(messageLisible(error)))],
          _ => [const Center(child: CircularProgressIndicator())],
        },
        ListTile(dense: true, title: const Text('Total'), trailing: Text(montantTexte(v.montant), style: const TextStyle(fontWeight: FontWeight.bold))),
        const Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text('PAIEMENTS REÇUS')),
        if (encaissements.isEmpty) const ListTile(dense: true, title: Text('Aucun paiement reçu.')),
        for (final e in encaissements)
          ListTile(
            dense: true,
            leading: const Icon(Icons.payments_outlined),
            title: Text(montantTexte(e.montant)),
            subtitle: Text([dateFr(e.date), modes[e.mode] ?? e.mode, ?e.reference].join(' · ')),
          ),
        if (!v.annulee)
          ListTile(
            dense: true,
            title: const Text('Reste à encaisser'),
            trailing: Text(montantTexte(v.resteDu),
                style: TextStyle(fontWeight: FontWeight.bold, color: v.resteDu > 0 ? couleurAttention : null)),
          ),
      ],
    );
  }
}

Future<void> _annulerVente(BuildContext context, WidgetRef ref, VenteVue v, String fermeId) async {
  final motif = await demanderMotif(
      context,
      'Annuler la vente ${v.code} (${montantTexte(v.montant)}) ? Les lapins reviennent dans leur lot, leur portée '
      'ou l\'élevage, les carcasses au congélateur. La vente reste visible, marquée annulée.',
      titre: 'Annuler la vente ?');
  if (motif == null || !context.mounted) return;
  try {
    final res = await annulerVente(ref.read(supabaseProvider), operationId: nouvelleOperation(), venteId: v.id, motif: motif);
    await rafraichirFinances(ref, fermeId);
    rafraichirCongelateur(ref, fermeId); // les carcasses vendues reviennent au congélateur
    final rembourser = (res['montant_encaisse_a_rembourser'] as num?)?.toDouble() ?? 0;
    if (context.mounted) {
      afficherMessage(context,
          rembourser > 0 ? 'Vente annulée. ${montantTexte(rembourser)} avaient été encaissés : à rembourser au client.' : 'Vente annulée.');
    }
  } catch (e) {
    if (context.mounted) afficherMessage(context, messageLisible(e), erreur: true);
  }
}

// =====================================================================
// DÉPENSES
// =====================================================================

class DepensesPage extends ConsumerStatefulWidget {
  const DepensesPage({super.key});

  @override
  ConsumerState<DepensesPage> createState() => _DepensesPageState();
}

class _DepensesPageState extends ConsumerState<DepensesPage> {
  DateTime _mois = moisDe(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final lignes = ref.watch(lignesDepensesProvider(ferme.id));
    final categories = _libelles(ref, 'categorie_depense');

    return lignes.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(lignesDepensesProvider(ferme.id))),
      data: (toutes) {
        final depenses = grouperDepenses(toutes);
        final aPayer = depenses.where((d) => d.aPayer).toList();
        final duMois = depenses.where((d) => memeMois(d.date, _mois)).toList();
        final parCategorie = totalParCategorie(toutes, _mois);
        final total = parCategorie.fold<double>(0, (s, e) => s + e.value);
        final maxi = parCategorie.isEmpty ? 1.0 : parCategorie.first.value;
        return RefreshIndicator(
          onRefresh: () => rafraichirFinances(ref, ferme.id),
          child: ListView(
            padding: EdgeInsets.fromLTRB(margeContenu(context), 0, margeContenu(context), 28),
            children: [
              BandeauRubrique(
                image: 'assets/images/fond.jpg',
                alignementPhoto: const Alignment(0.3, -0.3),
                surtitre: 'Dépensé · ${moisTexte(_mois).toLowerCase()}',
                titre: montantTexte(total),
                ligne: aPayer.isEmpty
                    ? 'Aucune dépense à payer'
                    : '${aPayer.length} dépense${aPayer.length > 1 ? 's' : ''} à payer',
                chiffres: [
                  ('${duMois.length}', 'dépenses du mois'),
                  ('${parCategorie.length}', 'catégories'),
                  ('${aPayer.length}', 'à payer'),
                ],
              ),
              if (peutVendre(ferme.role))
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Wrap(children: [
                    FilledButton.icon(onPressed: () => ouvrirDepense(context), icon: const Icon(Icons.add), label: const Text('Nouvelle dépense')),
                  ]),
                ),
              const SizedBox(height: 8),
              _ChoixMois(mois: _mois, onChange: (m) => setState(() => _mois = m)),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 16, 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _Chiffre(montantTexte(total), 'dépensé en ${moisTexte(_mois).toLowerCase()}'),
                    for (final e in parCategorie)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 6, 0, 0),
                        child: Row(children: [
                          // Largeurs proportionnelles : lisible sur téléphone comme sur PC
                          Expanded(flex: 3, child: Text(categories[e.key] ?? e.key, overflow: TextOverflow.ellipsis)),
                          Expanded(
                            flex: 4,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(value: e.value / maxi, minHeight: 10),
                            ),
                          ),
                          Expanded(flex: 3, child: Text(montantTexte(e.value), textAlign: TextAlign.right, overflow: TextOverflow.ellipsis)),
                        ]),
                      ),
                  ]),
                ),
              ),
              if (aPayer.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
                  child: Text('À PAYER (${montantTexte(aPayer.fold<double>(0, (s, d) => s + d.total))})',
                      style: const TextStyle(color: couleurAttention, fontWeight: FontWeight.w600)),
                ),
                for (final d in aPayer) _CarteDepense(depense: d, categories: categories, role: ferme.role),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
                child: Text('DÉPENSES DE ${moisTexte(_mois).toUpperCase()} (${duMois.length})',
                    style: TextStyle(color: Theme.of(context).colorScheme.outline, fontWeight: FontWeight.w600)),
              ),
              if (duMois.isEmpty) const EtatVide(icone: Icons.receipt_long, message: 'Aucune dépense ce mois-ci.'),
              for (final d in duMois) _CarteDepense(depense: d, categories: categories, role: ferme.role),
            ],
          ),
        );
      },
    );
  }
}

class _CarteDepense extends StatelessWidget {
  const _CarteDepense({required this.depense, required this.categories, required this.role});
  final Depense depense;
  final Map<String, String> categories;
  final String role;

  @override
  Widget build(BuildContext context) {
    final d = depense;
    final description = d.lignes.map((l) => l.description).join(', ');
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: CircleAvatar(child: Icon(d.lignes.any((l) => l.salaire) ? Icons.payments : Icons.receipt_long, size: 20)),
        title: Text('${montantTexte(d.total)} · ${d.fournisseur ?? categories[d.lignes.first.categorie] ?? ''}'),
        subtitle: Text('${dateFr(d.date)} · $description${d.aPayer ? ' · à payer' : ''}',
            maxLines: 2, overflow: TextOverflow.ellipsis, style: d.aPayer ? const TextStyle(color: couleurAttention) : null),
        trailing: d.aPayer && peutVendre(role)
            ? FilledButton.tonal(onPressed: () => ouvrirReglement(context, d), child: const Text('Régler'))
            : null,
        onTap: () => _detailDepense(context, d, categories),
      ),
    );
  }
}

Future<void> _detailDepense(BuildContext context, Depense d, Map<String, String> categories) => showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true, // au-dessus de la barre du bas
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 24), children: [
          ListTile(
            title: Text('${montantTexte(d.total)} · ${d.fournisseur ?? 'Sans fournisseur'}', style: Theme.of(context).textTheme.titleLarge),
            subtitle: Text([dateFr(d.date), if (d.reference != null) 'Facture ${d.reference}', if (d.aPayer) 'à payer'].join(' · ')),
          ),
          for (final l in d.lignes)
            ListTile(
              dense: true,
              title: Text(l.description),
              subtitle: Text([
                categories[l.categorie] ?? l.categorie,
                if (l.quantite != null) '${nombreTexte(l.quantite!)} ${l.unite ?? ''}'.trim(),
              ].join(' · ')),
              trailing: Text(montantTexte(l.montant)),
            ),
        ]),
      ),
    );
