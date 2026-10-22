import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/elevage.dart';
import '../data/reproduction.dart';
import '../data/sante_stock.dart';
import '../widgets/etats.dart';
import '../widgets/formulaires_sante_stock.dart';
import '../widgets/defilant.dart';

List<T> _donnees<T>(AsyncValue<List<T>> v) => v.maybeWhen(data: (l) => l, orElse: () => <T>[]);

String _fcfa(double v) {
  final t = v.round().toString();
  final b = StringBuffer();
  for (var i = 0; i < t.length; i++) {
    if (i > 0 && (t.length - i) % 3 == 0) b.write(' ');
    b.write(t[i]);
  }
  return '$b FCFA';
}

class _Section extends StatelessWidget {
  const _Section(this.texte, {this.couleur});
  final String texte;
  final Color? couleur;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
        child: Text(texte.toUpperCase(),
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: couleur ?? Theme.of(context).colorScheme.outline, letterSpacing: 1.1, fontWeight: FontWeight.w600)),
      );
}

/// Barre de boutons d'action en haut d'un écran.
class _Actions extends StatelessWidget {
  const _Actions(this.boutons);
  final List<Widget> boutons;

  @override
  Widget build(BuildContext context) => boutons.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Wrap(spacing: 8, runSpacing: 8, children: boutons),
        );
}

// =====================================================================
// SANTÉ
// =====================================================================

class SantePage extends ConsumerStatefulWidget {
  const SantePage({super.key});

  @override
  ConsumerState<SantePage> createState() => _SantePageState();
}

class _SantePageState extends ConsumerState<SantePage> {
  String _vue = 'suivre';

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final soins = ref.watch(interventionsProvider(ferme.id));
    final investigations = _donnees(ref.watch(investigationsProvider(ferme.id)));
    final actions = _donnees(ref.watch(actionsCorrectivesProvider(ferme.id)));
    final role = ferme.role;
    final maintenant = DateTime.now();

    return soins.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(interventionsProvider(ferme.id))),
      data: (tous) {
        final rappels = rappelsAFaire(tous);
        final delais = delaisEnCours(tous, maintenant);
        final actionsOuvertes = actions.where((a) => !a.terminee).toList();
        final aSuivre = rappels.length + delais.length + actionsOuvertes.length;
        final ouvertes = investigations.where((i) => !i.close).length;
        return RefreshIndicator(
          onRefresh: () => rafraichirSanteStock(ref, ferme.id),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              _Actions([
                if (peutSoigner(role))
                  FilledButton.icon(onPressed: () => ouvrirSoin(context), icon: const Icon(Icons.vaccines), label: const Text('Nouveau soin')),
                if (peutInvestiguer(role))
                  OutlinedButton.icon(
                      onPressed: () => ouvrirInvestigation(context),
                      icon: const Icon(Icons.search),
                      label: const Text('Ouvrir une investigation')),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Defilant(child: SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'suivre', label: Text('À suivre ($aSuivre)')),
                    ButtonSegment(value: 'soins', label: Text('Soins (${tous.length})')),
                    ButtonSegment(value: 'investigations', label: Text('Investigations ($ouvertes)')),
                  ],
                  selected: {_vue},
                  onSelectionChanged: (s) => setState(() => _vue = s.first),
                )),
              ),
              ...switch (_vue) {
                'soins' => _listeSoins(tous),
                'investigations' => _listeInvestigations(investigations, actions),
                _ => _aSuivre(rappels, delais, actionsOuvertes, investigations, role),
              },
            ],
          ),
        );
      },
    );
  }

  _Libelles _libelles() {
    final ferme = ref.watch(sessionProvider).ferme!;
    return _Libelles(
      lots: _donnees(ref.watch(lotsProvider(ferme.id))),
      portees: _donnees(ref.watch(porteesProvider(ferme.id))),
      animaux: _donnees(ref.watch(animauxProvider(ferme.id))),
      batiments: _donnees(ref.watch(batimentsProvider(ferme.id))),
      produits: _donnees(ref.watch(produitsProvider(ferme.id))),
      personnes: _donnees(ref.watch(intervenantsProvider(ferme.id))),
      types: ref.watch(listesProvider).maybeWhen(data: (m) => m['type_intervention'] ?? const <ValeurListe>[], orElse: () => const <ValeurListe>[]),
    );
  }

  List<Widget> _aSuivre(List<Intervention> rappels, List<Intervention> delais, List<ActionCorrective> actions,
      List<Investigation> investigations, String role) {
    final l = _libelles();
    final maintenant = DateTime.now();
    if (rappels.isEmpty && delais.isEmpty && actions.isEmpty) {
      return const [EtatVide(icone: Icons.health_and_safety, message: 'Aucun rappel, délai d\'attente ni action en cours.')];
    }
    final codes = {for (final i in investigations) i.id: i.code};
    return [
      if (rappels.isNotEmpty) _Section('Rappels de soin (${rappels.length})'),
      for (final s in rappels)
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: ListTile(
            leading: Icon(Icons.event_repeat, color: joursAvant(s.dateRappel!, maintenant) < 0 ? couleurCritique : couleurAttention),
            title: Text('${l.produit(s.produitId) ?? l.type(s.typeCode)} · ${l.sujet(s)}'),
            subtitle: Text(_echeanceTexte(s.dateRappel!, maintenant, 'Rappel')),
            trailing: peutSoigner(role)
                ? FilledButton.tonal(onPressed: () => ouvrirSoin(context, rappelDe: s), child: const Text('Faire'))
                : null,
          ),
        ),
      if (delais.isNotEmpty) _Section('Délais d\'attente : vente interdite (${delais.length})', couleur: couleurCritique),
      for (final s in delais)
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: ListTile(
            leading: const Icon(Icons.block, color: couleurCritique),
            title: Text(l.sujet(s)),
            subtitle: Text('Traité avec ${l.produit(s.produitId) ?? '?'} le ${dateFr(s.date)} · '
                'vente pour la consommation interdite jusqu\'au ${dateFr(s.finDelaiAttente)}'),
          ),
        ),
      if (actions.isNotEmpty) _Section('Actions correctives (${actions.length})'),
      for (final a in actions)
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: ListTile(
            leading: Icon(Icons.task_alt, color: joursAvant(a.echeance, maintenant) < 0 ? couleurCritique : null),
            title: Text(a.description),
            subtitle: Text('${codes[a.investigationId] ?? ''} · ${l.personne(a.responsableId)} · '
                '${_echeanceTexte(a.echeance, maintenant, 'Échéance')}'),
            trailing: peutInvestiguer(role)
                ? FilledButton.tonal(onPressed: () => ouvrirSuiviAction(context, a), child: const Text('Suivre'))
                : null,
            onTap: () => context.go('/sante/investigation/${a.investigationId}'),
          ),
        ),
    ];
  }

  List<Widget> _listeSoins(List<Intervention> soins) {
    final l = _libelles();
    if (soins.isEmpty) return const [EtatVide(icone: Icons.vaccines, message: 'Aucun soin enregistré.')];
    return [
      for (final s in soins)
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: ListTile(
            leading: CircleAvatar(child: Icon(s.typeCode == 'vaccin' ? Icons.vaccines : Icons.healing, size: 20)),
            title: Text('${l.type(s.typeCode)} · ${l.sujet(s)}'),
            subtitle: Text([
              dateFr(s.date),
              '${s.nbSujets} lapin${s.nbSujets > 1 ? 's' : ''}',
              if (s.produitId != null) _produitUtilise(l.produit(s.produitId), s.quantiteProduit, l.unite(s.produitId)),
              if (s.cout != null && s.cout! > 0) _fcfa(s.cout!),
              ?s.diagnostic,
              ?s.symptomes,
              'par ${l.personne(s.intervenantId)}',
            ].join(' · ')),
          ),
        ),
    ];
  }

  List<Widget> _listeInvestigations(List<Investigation> investigations, List<ActionCorrective> actions) {
    final l = _libelles();
    if (investigations.isEmpty) {
      return const [EtatVide(icone: Icons.search, message: 'Aucune investigation. Elles s\'ouvrent après une mortalité anormale.')];
    }
    return [
      for (final i in investigations)
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: i.close ? Theme.of(context).colorScheme.surfaceContainerHighest : couleurAttention,
              foregroundColor: i.close ? null : Colors.white,
              child: Icon(i.close ? Icons.check : Icons.search, size: 20),
            ),
            title: Text('${i.code} · ${l.perimetre(i)}'),
            subtitle: Text([
              '${libellesStatutsInvestigation[i.statut]} depuis le ${dateFr(i.close ? i.closeLe : i.ouverteLe)}',
              if (!i.close) '${actions.where((a) => a.investigationId == i.id && !a.terminee).length} action(s) en cours',
              if (i.close && i.conclusion != null) i.conclusion!,
            ].join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go('/sante/investigation/${i.id}'),
          ),
        ),
    ];
  }
}

String _produitUtilise(String? nom, double? quantite, String unite) =>
    quantite == null ? (nom ?? '?') : '${nom ?? '?'} ${quantiteTexte(quantite, unite)}';

String _echeanceTexte(DateTime date, DateTime maintenant, String prefixe) {
  final j = joursAvant(date, maintenant);
  if (j < 0) return '$prefixe en retard de ${-j} j (${dateFr(date)})';
  if (j == 0) return '$prefixe aujourd\'hui';
  return '$prefixe le ${dateFr(date)} (dans $j j)';
}

/// Résolution des identifiants en libellés, à partir des listes chargées.
class _Libelles {
  const _Libelles({
    required this.lots,
    required this.portees,
    required this.animaux,
    required this.batiments,
    required this.produits,
    required this.personnes,
    required this.types,
  });
  final List<LotVue> lots;
  final List<PorteeVue> portees;
  final List<Animal> animaux;
  final List<Batiment> batiments;
  final List<Produit> produits;
  final List<Intervenant> personnes;
  final List<ValeurListe> types;

  String sujet(Intervention s) =>
      libelleSujet(s.sujetType, s.sujetId, lots: lots, portees: portees, animaux: animaux, batiments: batiments);
  String perimetre(Investigation i) => switch (i.perimetre) {
        'lot' => libelleSujet('lot', i.lotId, lots: lots),
        'portee' => libelleSujet('portee', i.porteeId, portees: portees),
        'batiment' => libelleSujet('batiment', i.batimentId, batiments: batiments),
        _ => 'Toute la ferme',
      };
  String? produit(String? id) => id == null ? null : produits.where((p) => p.id == id).firstOrNull?.nom;
  String unite(String? id) => produits.where((p) => p.id == id).firstOrNull?.uniteStock ?? '';
  String personne(String id) => personnes.where((p) => p.id == id).firstOrNull?.nom ?? '?';
  String type(String code) => types.where((t) => t.code == code).firstOrNull?.libelle ?? code;
}

// ---------------------------------------------------------------------
// Fiche d'une investigation
// ---------------------------------------------------------------------

class FicheInvestigationPage extends ConsumerWidget {
  const FicheInvestigationPage({super.key, required this.investigationId});
  final String investigationId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final investigations = ref.watch(investigationsProvider(ferme.id));
    final actions = _donnees(ref.watch(actionsCorrectivesProvider(ferme.id))).where((a) => a.investigationId == investigationId).toList();
    final deces = ref.watch(decesInvestigationProvider(investigationId));
    final lots = _donnees(ref.watch(lotsProvider(ferme.id)));
    final portees = _donnees(ref.watch(porteesProvider(ferme.id)));
    final animaux = _donnees(ref.watch(animauxProvider(ferme.id)));
    final batiments = _donnees(ref.watch(batimentsProvider(ferme.id)));
    final personnes = _donnees(ref.watch(intervenantsProvider(ferme.id)));
    final causes = ref.watch(listesProvider).maybeWhen(data: (m) => m['cause_mortalite'] ?? const <ValeurListe>[], orElse: () => const <ValeurListe>[]);
    String personne(String id) => personnes.where((p) => p.id == id).firstOrNull?.nom ?? '?';
    String cause(String? code) => causes.where((c) => c.code == code).firstOrNull?.libelle ?? code ?? '';
    final peut = peutInvestiguer(ferme.role);
    final maintenant = DateTime.now();

    return investigations.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(investigationsProvider(ferme.id))),
      data: (toutes) {
        final i = toutes.where((x) => x.id == investigationId).firstOrNull;
        if (i == null) return const EtatVide(icone: Icons.search_off, message: 'Investigation introuvable.');
        final perimetre = switch (i.perimetre) {
          'lot' => libelleSujet('lot', i.lotId, lots: lots),
          'portee' => libelleSujet('portee', i.porteeId, portees: portees),
          'batiment' => libelleSujet('batiment', i.batimentId, batiments: batiments),
          _ => 'Toute la ferme',
        };
        final total = _donnees(deces).fold<int>(0, (s, d) => s + d.quantite);
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            ListTile(
              leading: IconButton(tooltip: 'Retour', icon: const Icon(Icons.arrow_back), onPressed: () => context.go('/sante')),
              title: Text('${i.code} · $perimetre', style: Theme.of(context).textTheme.titleLarge),
              subtitle: Text('${libellesStatutsInvestigation[i.statut]} · ouverte le ${dateFr(i.ouverteLe)} · '
                  'responsable ${personne(i.responsableId)}'),
            ),
            if (peut && !i.close)
              _Actions([
                FilledButton.tonalIcon(
                    onPressed: () => ouvrirSuiviInvestigation(context, i), icon: const Icon(Icons.edit_note), label: const Text('Mettre à jour')),
                FilledButton.tonalIcon(
                    onPressed: () => ouvrirNouvelleAction(context, i), icon: const Icon(Icons.add_task), label: const Text('Action corrective')),
                FilledButton.icon(
                    onPressed: () => ouvrirClotureInvestigation(context, i), icon: const Icon(Icons.verified), label: const Text('Clore')),
              ]),
            if (i.close) ...[
              const _Section('Conclusion'),
              ListTile(title: Text(cause(i.causeRetenue)), subtitle: Text('${i.conclusion ?? ''}\nClose le ${dateFr(i.closeLe)}')),
            ],
            const _Section('Hypothèses'),
            ListTile(title: Text(i.hypotheses ?? '—')),
            const _Section('Examens'),
            ListTile(title: Text(i.examens ?? '—')),
            _Section('Décès rattachés ($total)'),
            ...switch (deces) {
              AsyncData(:final value) when value.isEmpty => [const ListTile(title: Text('Aucun décès rattaché.'))],
              AsyncData(:final value) => [
                  for (final d in value)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.heart_broken_outlined),
                      title: Text('${d.quantite} · ${cause(d.cause)}'),
                      subtitle: Text('${dateFr(d.date)} · ${libelleSujet(d.lotId != null ? 'lot' : d.porteeId != null ? 'portee' : 'animal', d.lotId ?? d.porteeId ?? d.animalId, lots: lots, portees: portees, animaux: animaux)}'),
                    ),
                ],
              AsyncError(:final error) => [ListTile(title: Text('$error'))],
              _ => [const Center(child: CircularProgressIndicator())],
            },
            _Section('Actions correctives (${actions.length})'),
            if (actions.isEmpty) const ListTile(title: Text('Aucune action.')),
            for (final a in actions)
              ListTile(
                leading: Icon(
                  a.statut == 'faite'
                      ? Icons.check_circle
                      : a.statut == 'abandonnee'
                          ? Icons.cancel_outlined
                          : Icons.radio_button_unchecked,
                  color: !a.terminee && joursAvant(a.echeance, maintenant) < 0 ? couleurCritique : null,
                ),
                title: Text(a.description),
                subtitle: Text([
                  libellesStatutsAction[a.statut]!,
                  personne(a.responsableId),
                  a.statut == 'faite' ? 'faite le ${dateFr(a.faiteLe)}' : 'échéance ${dateFr(a.echeance)}',
                  ?a.resultat,
                ].join(' · ')),
                trailing: peut && !a.terminee
                    ? FilledButton.tonal(onPressed: () => ouvrirSuiviAction(context, a), child: const Text('Suivre'))
                    : null,
              ),
          ],
        );
      },
    );
  }
}

// =====================================================================
// STOCK
// =====================================================================

class StockPage extends ConsumerStatefulWidget {
  const StockPage({super.key});

  @override
  ConsumerState<StockPage> createState() => _StockPageState();
}

class _StockPageState extends ConsumerState<StockPage> {
  String _filtre = 'tous';

  static bool _garde(String filtre, Produit p) => switch (filtre) {
        'aliments' => p.estAliment,
        'sante' => p.estSanitaire,
        'autres' => !p.estAliment && !p.estSanitaire,
        _ => true,
      };

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final produits = ref.watch(produitsProvider(ferme.id));
    final lotsFab = _donnees(ref.watch(lotsFabricationProvider(ferme.id)));
    final role = ferme.role;
    final maintenant = DateTime.now();

    return produits.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(produitsProvider(ferme.id))),
      data: (tous) {
        final actifs = tous.where((p) => p.actif && p.stockable).toList();
        final liste = trierProduits(actifs.where((p) => _garde(_filtre, p)));
        final alertes = actifs.where((p) => etatStock(p) != EtatStock.ok).length;
        return RefreshIndicator(
          onRefresh: () => rafraichirSanteStock(ref, ferme.id),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              _Actions([
                if (peutMouvementerStock(role))
                  FilledButton.icon(onPressed: () => ouvrirRation(context), icon: const Icon(Icons.grass), label: const Text('Aliments servis')),
                if (peutAcheter(role))
                  FilledButton.tonalIcon(onPressed: () => ouvrirAchat(context), icon: const Icon(Icons.add_shopping_cart), label: const Text('Achat')),
                if (peutFaireInventaire(role)) ...[
                  OutlinedButton.icon(onPressed: () => ouvrirInventaire(context), icon: const Icon(Icons.checklist), label: const Text('Inventaire')),
                  OutlinedButton.icon(onPressed: () => ouvrirNouveauProduit(context), icon: const Icon(Icons.add), label: const Text('Nouveau produit')),
                ],
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Defilant(child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'tous', label: Text('Tous')),
                    ButtonSegment(value: 'aliments', label: Text('Aliments')),
                    ButtonSegment(value: 'sante', label: Text('Santé')),
                    ButtonSegment(value: 'autres', label: Text('Autres')),
                  ],
                  selected: {_filtre},
                  onSelectionChanged: (s) => setState(() => _filtre = s.first),
                )),
              ),
              if (alertes > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Text('$alertes produit${alertes > 1 ? 's' : ''} en rupture ou sous le seuil',
                      style: const TextStyle(color: couleurCritique, fontWeight: FontWeight.w600)),
                ),
              if (liste.isEmpty)
                const EtatVide(icone: Icons.inventory_2, message: 'Aucun produit dans cette catégorie.'),
              for (final p in liste)
                _CarteProduit(
                  produit: p,
                  lots: lotsFab.where((l) => l.produitId == p.id && l.quantite > 0).toList(),
                  maintenant: maintenant,
                  role: role,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _CarteProduit extends StatelessWidget {
  const _CarteProduit({required this.produit, required this.lots, required this.maintenant, required this.role});
  final Produit produit;
  final List<LotFabrication> lots;
  final DateTime maintenant;
  final String role;

  IconData get _icone => switch (produit.categorie) {
        'aliment' => Icons.grass,
        'vaccin' => Icons.vaccines,
        'medicament' => Icons.medication,
        'vitamine' => Icons.local_drink,
        'desinfectant' => Icons.sanitizer,
        _ => Icons.inventory_2,
      };

  @override
  Widget build(BuildContext context) {
    final p = produit;
    final etat = etatStock(p);
    final couleur = switch (etat) {
      EtatStock.rupture => couleurCritique,
      EtatStock.bas => couleurAttention,
      EtatStock.ok => Theme.of(context).colorScheme.primary,
    };
    final prochain = lotAUtiliser(lots, maintenant);
    final perimes = lots.where((l) => l.peremption != null && joursAvant(l.peremption!, maintenant) < 0).toList();
    final details = [
      libellesCategories[p.categorie] ?? p.categorie,
      if (etat == EtatStock.rupture) 'rupture de stock' else if (etat == EtatStock.bas) 'sous le seuil (${quantiteTexte(p.seuilMin, p.uniteStock)})',
      if (p.joursRestants != null && p.quantite > 0) '≈ ${p.joursRestants} j au rythme actuel',
      if (p.consommationJour > 0) '${quantiteTexte(p.consommationJour, p.uniteStock)}/jour',
      if (prochain?.peremption != null) 'lot ${prochain!.numero} périme le ${dateFr(prochain.peremption)}',
      if (perimes.isNotEmpty) '${perimes.length} lot(s) périmé(s) à sortir',
      if (p.delaiAttenteJours != null && p.delaiAttenteJours! > 0) 'délai d\'attente ${p.delaiAttenteJours} j',
    ];
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ListTile(
        leading: CircleAvatar(backgroundColor: couleur.withValues(alpha: 0.15), foregroundColor: couleur, child: Icon(_icone, size: 20)),
        title: Text('${p.nom} · ${stockTexte(p)}', style: etat == EtatStock.ok ? null : TextStyle(color: couleur)),
        subtitle: Text(details.join(' · ')),
        onTap: () => _historique(context, p),
        trailing: PopupMenuButton<String>(
          tooltip: 'Actions',
          onSelected: (choix) => switch (choix) {
            'achat' => ouvrirAchat(context, produit: p),
            'perte' => ouvrirPerte(context, p),
            _ => _historique(context, p),
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'historique', child: ListTile(leading: Icon(Icons.history), title: Text('Historique'))),
            if (peutAcheter(role))
              const PopupMenuItem(value: 'achat', child: ListTile(leading: Icon(Icons.add_shopping_cart), title: Text('Achat'))),
            if (peutMouvementerStock(role) && p.quantite > 0)
              const PopupMenuItem(value: 'perte', child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Perte'))),
          ],
        ),
      ),
    );
  }
}

Future<void> _historique(BuildContext context, Produit p) => showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true, // au-dessus de la barre du bas
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.95,
        builder: (context, defilement) => _Historique(produit: p, defilement: defilement),
      ),
    );

class _Historique extends ConsumerWidget {
  const _Historique({required this.produit, required this.defilement});
  final Produit produit;
  final ScrollController defilement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mouvements = ref.watch(mouvementsProduitProvider(produit.id));
    return mouvements.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(mouvementsProduitProvider(produit.id))),
      data: (l) => ListView(
        controller: defilement,
        children: [
          ListTile(
            title: Text(produit.nom, style: Theme.of(context).textTheme.titleLarge),
            subtitle: Text('En stock : ${stockTexte(produit)}'
                '${produit.coutMoyen == null ? '' : ' · coût moyen ${_fcfa(produit.coutMoyen!)}/${produit.uniteStock}'}'),
          ),
          if (l.isEmpty) const ListTile(title: Text('Aucun mouvement.')),
          for (final m in l)
            ListTile(
              dense: true,
              leading: Icon(m.estEntree ? Icons.south_west : Icons.north_east, color: m.estEntree ? couleurSucces : null),
              title: Text('${m.estEntree ? '+' : '−'}${quantiteTexte(m.quantite, produit.uniteStock)} · ${libellesMouvements[m.type] ?? m.type}'),
              subtitle: Text([
                dateFr(m.date),
                if (m.moment != null) libellesMoments[m.moment] ?? m.moment!,
                if (m.cible != null) libellesCibles[m.cible] ?? m.cible!,
                ?m.motif,
                if (m.valeur != null && m.valeur! > 0) _fcfa(m.valeur!),
              ].join(' · ')),
            ),
        ],
      ),
    );
  }
}
