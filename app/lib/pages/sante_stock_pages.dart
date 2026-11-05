import 'package:flutter/material.dart' hide Text, InputDecoration;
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
import '../widgets/lepus_ui.dart';
import '../i18n/i18n.dart';
import '../data/abattage.dart';
import '../widgets/abattage.dart';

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
  Widget build(BuildContext context) {
    // Titre v2 en deux tons : premier mot, puis la suite en vert (ou dans la couleur d'alerte)
    final texte = traduire(this.texte); // traduit avant d'être coupé en deux tons
    final i = texte.indexOf(' ');
    final debut = i < 0 ? texte : texte.substring(0, i);
    final fin = i < 0 ? '' : texte.substring(i + 1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 20, 2, 10),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: '$debut '),
          TextSpan(text: fin, style: TextStyle(color: couleur ?? context.tons.accent)),
        ]),
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -0.3),
      ),
    );
  }
}

/// Barre de boutons d'action en haut d'un écran.
class _Actions extends StatelessWidget {
  const _Actions(this.boutons);
  final List<Widget> boutons;

  @override
  Widget build(BuildContext context) => boutons.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Wrap(spacing: 10, runSpacing: 10, children: boutons),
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
        final marge = margeContenu(context);
        return RefreshIndicator(
          onRefresh: () => rafraichirSanteStock(ref, ferme.id),
          child: ListView(
            padding: EdgeInsets.fromLTRB(marge, 0, marge, 28),
            children: [
              BandeauRubrique(
                image: 'assets/images/tablette.jpg',
                surtitre: 'À suivre',
                titre: '${rappels.length} rappel${rappels.length > 1 ? 's' : ''}',
                ligne: delais.isEmpty
                    ? 'Aucun délai d\'attente en cours'
                    : '${delais.length} délai${delais.length > 1 ? 's' : ''} d\'attente : vente interdite',
                chiffres: [
                  ('${rappels.length}', 'rappels de soin'),
                  ('${actionsOuvertes.length}', 'actions correctives'),
                  ('$ouvertes', 'investigations ouvertes'),
                ],
              ),
              _Actions([
                if (peutSoigner(role))
                  FilledButton.icon(onPressed: () => ouvrirSoin(context), icon: const Icon(Icons.vaccines), label: const Text('Nouveau soin')),
                if (peutInvestiguer(role))
                  OutlinedButton.icon(
                      onPressed: () => ouvrirInvestigation(context),
                      icon: const Icon(Icons.search),
                      label: const Text('Investigation')),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 14, 0, 4),
                child: Defilant(child: SegmentedButton<String>(
                  showSelectedIcon: false,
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
      if (rappels.isNotEmpty) ...[
        _Section('Rappels de soin (${rappels.length})'),
        GrilleAdaptative(children: [
          for (final s in rappels)
            LigneV2(
              icone: Icons.event_repeat,
              couleur: couleurV2(context, joursAvant(s.dateRappel!, maintenant) < 0 ? TonV2.rouge : TonV2.terre),
              titre: '${l.produit(s.produitId) ?? l.type(s.typeCode)} · ${l.sujet(s)}',
              alerte: _echeanceTexte(s.dateRappel!, maintenant, 'Rappel'),
              couleurAlerte: couleurV2(context, joursAvant(s.dateRappel!, maintenant) < 0 ? TonV2.rouge : TonV2.terre),
              trailing: peutSoigner(role) ? BoutonAction(libelle: 'Faire', onPressed: () => ouvrirSoin(context, rappelDe: s)) : null,
            ),
        ]),
      ],
      if (delais.isNotEmpty) ...[
        _Section('Délais d\'attente : vente interdite (${delais.length})', couleur: couleurV2(context, TonV2.rouge)),
        GrilleAdaptative(children: [
          for (final s in delais)
            LigneV2(
              icone: Icons.block,
              couleur: couleurV2(context, TonV2.rouge),
              titre: l.sujet(s),
              sousTitre: 'Traité avec ${l.produit(s.produitId) ?? '?'} le ${dateFr(s.date)}',
              alerte: 'Vente interdite jusqu\'au ${dateFr(s.finDelaiAttente)}',
              couleurAlerte: couleurV2(context, TonV2.rouge),
            ),
        ]),
      ],
      if (actions.isNotEmpty) ...[
        _Section('Actions correctives (${actions.length})'),
        GrilleAdaptative(children: [
          for (final a in actions)
            LigneV2(
              icone: Icons.task_alt,
              couleur: couleurV2(context, joursAvant(a.echeance, maintenant) < 0 ? TonV2.rouge : TonV2.vert),
              titre: a.description,
              sousTitre: '${codes[a.investigationId] ?? ''} · ${l.personne(a.responsableId)}',
              alerte: _echeanceTexte(a.echeance, maintenant, 'Échéance'),
              couleurAlerte: joursAvant(a.echeance, maintenant) < 0 ? couleurV2(context, TonV2.rouge) : context.tons.texteDiscret,
              trailing: peutInvestiguer(role) ? BoutonAction(libelle: 'Suivre', onPressed: () => ouvrirSuiviAction(context, a)) : null,
              onTap: () => context.go('/sante/investigation/${a.investigationId}'),
            ),
        ]),
      ],
    ];
  }

  List<Widget> _listeSoins(List<Intervention> soins) {
    final l = _libelles();
    if (soins.isEmpty) return const [EtatVide(icone: Icons.vaccines, message: 'Aucun soin enregistré.')];
    return [
      const SizedBox(height: 10),
      GrilleAdaptative(children: [
        for (final s in soins)
          LigneV2(
            icone: s.typeCode == 'vaccin' ? Icons.vaccines : Icons.healing,
            couleur: couleurV2(context, s.typeCode == 'vaccin' ? TonV2.bleu : TonV2.vert),
            titre: '${l.type(s.typeCode)} · ${l.sujet(s)}',
            sousTitre: [
              dateFr(s.date),
              '${s.nbSujets} lapin${s.nbSujets > 1 ? 's' : ''}',
              if (s.produitId != null) _produitUtilise(l.produit(s.produitId), s.quantiteProduit, l.unite(s.produitId)),
              if (s.cout != null && s.cout! > 0) _fcfa(s.cout!),
              ?s.diagnostic,
              ?s.symptomes,
              'par ${l.personne(s.intervenantId)}',
            ].join(' · '),
          ),
      ]),
    ];
  }

  List<Widget> _listeInvestigations(List<Investigation> investigations, List<ActionCorrective> actions) {
    final l = _libelles();
    if (investigations.isEmpty) {
      return const [EtatVide(icone: Icons.search, message: 'Aucune investigation. Elles s\'ouvrent après une mortalité anormale.')];
    }
    return [
      const SizedBox(height: 10),
      GrilleAdaptative(children: [
        for (final i in investigations)
          LigneV2(
            icone: i.close ? Icons.check : Icons.search,
            couleur: couleurV2(context, i.close ? TonV2.neutre : TonV2.terre),
            titre: '${i.code} · ${l.perimetre(i)}',
            sousTitre: '${libellesStatutsInvestigation[i.statut]} depuis le ${dateFr(i.close ? i.closeLe : i.ouverteLe)}',
            alerte: !i.close
                ? '${actions.where((a) => a.investigationId == i.id && !a.terminee).length} action(s) en cours'
                : i.conclusion,
            couleurAlerte: i.close ? context.tons.texteDiscret : null,
            trailing: Icon(Icons.chevron_right, color: context.tons.texteDiscret),
            onTap: () => context.go('/sante/investigation/${i.id}'),
          ),
      ]),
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
        final marge = margeContenu(context);
        return ListView(
          padding: EdgeInsets.fromLTRB(marge, 0, marge, 28),
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${i.code} · $perimetre', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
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
        final ruptures = actifs.where((p) => etatStock(p) == EtatStock.rupture).length;
        final marge = margeContenu(context);
        return RefreshIndicator(
          onRefresh: () async {
            rafraichirCongelateur(ref, ferme.id);
            await rafraichirSanteStock(ref, ferme.id);
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(marge, 0, marge, 28),
            children: [
              BandeauRubrique(
                image: 'assets/images/aujourdhui.jpg',
                alignementPhoto: const Alignment(0.6, -0.2),
                surtitre: alertes > 0 ? 'À racheter' : 'Stock',
                titre: alertes > 0 ? '$alertes produit${alertes > 1 ? 's' : ''}' : '${actifs.length} produits',
                ligne: alertes > 0
                    ? '$ruptures rupture${ruptures > 1 ? 's' : ''} · ${alertes - ruptures} sous le seuil'
                    : 'Aucun produit sous le seuil',
                chiffres: [
                  ('${actifs.length}', 'produits suivis'),
                  ('$ruptures', 'ruptures'),
                  ('${alertes - ruptures}', 'sous le seuil'),
                ],
              ),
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
                padding: const EdgeInsets.fromLTRB(0, 14, 0, 14),
                child: Defilant(child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'tous', label: Text('Tous')),
                    ButtonSegment(value: 'aliments', label: Text('Aliments')),
                    ButtonSegment(value: 'sante', label: Text('Santé')),
                    ButtonSegment(value: 'autres', label: Text('Autres')),
                    ButtonSegment(value: 'congelateur', icon: Icon(Icons.ac_unit), label: Text('Congélateur')),
                  ],
                  selected: {_filtre},
                  onSelectionChanged: (s) => setState(() => _filtre = s.first),
                )),
              ),
              if (_filtre == 'congelateur')
                const SectionCongelateur()
              else ...[
                if (liste.isEmpty)
                  const EtatVide(icone: Icons.inventory_2, message: 'Aucun produit dans cette catégorie.'),
                GrilleAdaptative(children: [
                  for (final p in liste)
                    _CarteProduit(
                      produit: p,
                      lots: lotsFab.where((l) => l.produitId == p.id && l.quantite > 0).toList(),
                      maintenant: maintenant,
                      role: role,
                    ),
                ]),
              ],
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
    final ton = switch (etat) {
      EtatStock.rupture => TonV2.rouge,
      EtatStock.bas => TonV2.or,
      EtatStock.ok => TonV2.vert,
    };
    final prochain = lotAUtiliser(lots, maintenant);
    final perimes = lots.where((l) => l.peremption != null && joursAvant(l.peremption!, maintenant) < 0).toList();
    final details = [
      libellesCategories[p.categorie] ?? p.categorie,
      if (etat == EtatStock.rupture) 'rupture de stock' else if (etat == EtatStock.bas) 'sous le seuil (${quantiteTexte(p.seuilMin, p.uniteStock)})',
      if (p.joursRestants != null && p.quantite > 0) '≈ ${p.joursRestants} j',
      if (p.consommationJour > 0) '${quantiteTexte(p.consommationJour, p.uniteStock)}/jour',
      if (prochain?.peremption != null) 'lot ${prochain!.numero} périme le ${dateFr(prochain.peremption)}',
      if (perimes.isNotEmpty) '${perimes.length} lot(s) périmé(s) à sortir',
      if (p.delaiAttenteJours != null && p.delaiAttenteJours! > 0) 'délai d\'attente ${p.delaiAttenteJours} j',
    ];
    return LigneV2(
      icone: _icone,
      couleur: couleurV2(context, ton),
      titre: p.nom,
      sousTitre: details.join(' · '),
      alerte: stockTexte(p),
      couleurAlerte: etat == EtatStock.ok ? context.tons.texteDiscret : couleurV2(context, ton),
      onTap: () => _historique(context, p),
      trailing: PopupMenuButton<String>(
        tooltip: tr('Actions'),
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
