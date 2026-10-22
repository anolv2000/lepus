// « Rapports et exports » : tableau de bord d'une période et exports Excel (CSV).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/finances.dart';
import '../data/rapports.dart';
import '../data/regroupement.dart';
import '../data/reproduction.dart';
import '../data/sante_stock.dart';
import '../widgets/etats.dart';
import '../widgets/liens.dart';
import '../widgets/defilant.dart';
import '../widgets/lepus_ui.dart';

class RapportsPage extends ConsumerStatefulWidget {
  const RapportsPage({super.key});

  @override
  ConsumerState<RapportsPage> createState() => _RapportsPageState();
}

class _RapportsPageState extends ConsumerState<RapportsPage> {
  Periode _periode = Periode.mois;
  String? _exportEnCours;

  Future<void> _exporter(String fermeId, JeuExport jeu) async {
    setState(() => _exportEnCours = jeu.code);
    try {
      final url = await exporterCsv(ref.read(supabaseProvider), fermeId: fermeId, jeu: jeu.code);
      if (mounted) await ouvrirLien(context, url, titre: 'Export « ${jeu.libelle} »');
    } catch (e) {
      if (mounted) afficherMessage(context, 'Export impossible : ${messageLisible(e)}', erreur: true);
    } finally {
      if (mounted) setState(() => _exportEnCours = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final (debut, fin) = bornes(_periode, DateTime.now());
    final cle = (ferme: ferme.id, debut: debut, fin: fin);
    final tableau = ref.watch(tableauDeBordProvider(cle));

    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(tableauDeBordProvider(cle)),
      child: ListView(
        padding: EdgeInsets.fromLTRB(margeContenu(context), 0, margeContenu(context), 28),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 14, 0, 4),
            child: Defilant(child: SegmentedButton<Periode>(
              showSelectedIcon: false,
              segments: [for (final p in Periode.values) ButtonSegment(value: p, label: Text(libellesPeriodes[p]!))],
              selected: {_periode},
              onSelectionChanged: (s) => setState(() => _periode = s.first),
            )),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Text('Du ${dateFr(debut)} au ${dateFr(fin)}', style: TextStyle(color: Theme.of(context).colorScheme.outline)),
          ),
          ...switch (tableau) {
            AsyncData(:final value) => _sections(context, value),
            AsyncError(:final error) => [EtatErreur(erreur: error, reessayer: () => ref.invalidate(tableauDeBordProvider(cle)))],
            _ => [const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))],
          },
          const _Titre('Exports Excel (CSV)'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final j in jeuxExport.where((j) => !j.finances || litFinances(ferme.role)))
                OutlinedButton.icon(
                  onPressed: _exportEnCours == null ? () => _exporter(ferme.id, j) : null,
                  icon: _exportEnCours == j.code
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.download),
                  label: Text(j.libelle),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Text('Tout l\'historique de la ferme, séparateur « ; », lisible par Excel. Le lien reste valable 1 heure.',
                style: TextStyle(color: Theme.of(context).colorScheme.outline)),
          ),
        ],
      ),
    );
  }

  List<Widget> _sections(BuildContext context, TableauDeBord t) {
    final f = t.finances;
    return [
      // Effectifs
      const _Titre('Effectifs aujourd\'hui'),
      _Grille([
        _Chiffre('${t.effectif('effectif_total')}', 'lapins au total'),
        _Chiffre('${t.effectif('femelles_reproductrices')} / ${t.effectif('males_reproducteurs')}', 'femelles / mâles reproducteurs'),
        _Chiffre('${t.effectif('femelles_gestantes')}', 'femelles gestantes'),
        _Chiffre('${t.effectif('femelles_allaitantes')}', 'femelles allaitantes'),
        _Chiffre('${t.effectif('lapereaux_sous_mere')}', 'lapereaux sous la mère'),
        _Chiffre('${t.effectif('lapins_engraissement')}', 'lapins en engraissement'),
      ]),

      // Reproduction
      const _Titre('Reproduction'),
      _Grille([
        _Chiffre('${t.repro('saillies')}', 'saillies'),
        _Chiffre(pourcentTexte(t.tauxPalpationPositive), 'palpations positives (${t.repro('palpations')})'),
        _Chiffre('${t.repro('mises_bas')}', 'mises bas'),
        _Chiffre(t.nesVivantsParPortee == null ? '—' : nombreTexte(t.nesVivantsParPortee!), 'nés vivants par portée'),
        _Chiffre(pourcentTexte(t.tauxMortinatalite), 'morts-nés (${t.repro('nes_morts')})',
            couleur: (t.tauxMortinatalite ?? 0) > 0.2 ? couleurCritique : null),
        _Chiffre('${t.repro('sevres')}', 'lapereaux sevrés'),
      ]),

      // Mortalité
      const _Titre('Mortalité'),
      _Grille([
        _Chiffre('${t.morts('total')}', 'morts sur la période', couleur: t.morts('total') > 0 ? couleurAttention : null),
        _Chiffre('${t.morts('sous_la_mere')}', 'sous la mère'),
        _Chiffre('${t.morts('engraissement')}', 'en engraissement'),
        _Chiffre('${t.morts('reproducteurs')}', 'reproducteurs'),
      ]),
      _Barres(t.mortsParCause, format: (v) => '${v.toInt()}'),

      // Alimentation et santé
      const _Titre('Aliments servis et soins'),
      _Barres(t.alimentation, format: (v) => nombreTexte(v), vide: 'Aucun aliment servi enregistré.', avecUnite: true),
      _Grille([
        if (f != null) _Chiffre(montantTexte(t.valeurAlimentation), 'valeur des aliments servis'),
        _Chiffre('${(t.sante['soins'] as num?)?.toInt() ?? 0}', 'soins (${(t.sante['sujets'] as num?)?.toInt() ?? 0} lapins)'),
        if (f != null) _Chiffre(montantTexte((t.sante['cout'] as num?) ?? 0), 'coût des produits de soin'),
      ]),

      // Finances
      if (f != null) ...[
        const _Titre('Finances'),
        _Grille([
          _Chiffre(montantTexte(t.finance('ventes')), 'ventes (${t.finance('lapins_vendus').toInt()} lapins)'),
          _Chiffre(montantTexte(t.finance('charges')), 'charges'),
          _Chiffre(montantTexte(t.finance('resultat')), 'résultat (ventes − charges)',
              couleur: t.finance('resultat') < 0 ? couleurCritique : couleurSucces),
          _Chiffre(montantTexte(t.finance('investissements')), 'investissements'),
          _Chiffre(montantTexte(t.finance('encaisse')), 'encaissé'),
          _Chiffre(montantTexte(t.finance('reste_a_encaisser')), 'reste à encaisser (toutes ventes)'),
          _Chiffre(montantTexte(t.finance('reste_a_payer')), 'dépenses à payer'),
        ]),
        if (t.parMois.length > 1) _ParMois(t.parMois),
        const Padding(padding: EdgeInsets.fromLTRB(20, 12, 20, 0), child: Text('Dépenses par catégorie')),
        _Barres(t.depensesParCategorie, format: (v) => montantTexte(v), vide: 'Aucune dépense sur la période.'),
      ],
    ];
  }
}

class _Titre extends StatelessWidget {
  const _Titre(this.texte);
  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 6),
        child: Text(texte.toUpperCase(),
            style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w600, letterSpacing: 1.1)),
      );
}

class _Grille extends StatelessWidget {
  const _Grille(this.enfants);
  final List<Widget> enfants;

  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: Padding(padding: const EdgeInsets.all(4), child: Wrap(children: enfants)),
      );
}

class _Chiffre extends StatelessWidget {
  const _Chiffre(this.valeur, this.libelle, {this.couleur});
  final String valeur;
  final String libelle;
  final Color? couleur;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 175,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(valeur, style: Theme.of(context).textTheme.titleLarge?.copyWith(color: couleur, fontWeight: FontWeight.w600)),
            Text(libelle, style: TextStyle(color: Theme.of(context).colorScheme.outline)),
          ]),
        ),
      );
}

/// Répartition en barres horizontales.
class _Barres extends StatelessWidget {
  const _Barres(this.parts, {required this.format, this.vide, this.avecUnite = false});
  final List<Part> parts;
  final String Function(double) format;
  final String? vide;
  final bool avecUnite;

  @override
  Widget build(BuildContext context) {
    if (parts.isEmpty) {
      return vide == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: Text(vide!, style: TextStyle(color: Theme.of(context).colorScheme.outline)));
    }
    final maxi = parts.map((p) => p.valeur).reduce((a, b) => a > b ? a : b);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
      child: Column(children: [
        for (final p in parts)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              SizedBox(width: 170, child: Text(p.libelle, overflow: TextOverflow.ellipsis)),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(value: maxi <= 0 ? 0 : p.valeur / maxi, minHeight: 10),
                ),
              ),
              SizedBox(
                width: 130,
                child: Text('${format(p.valeur)}${avecUnite && p.unite != null ? ' ${p.unite}' : ''}', textAlign: TextAlign.right),
              ),
            ]),
          ),
      ]),
    );
  }
}

/// Ventes et charges mois par mois.
class _ParMois extends StatelessWidget {
  const _ParMois(this.mois);
  final List<Mois> mois;

  @override
  Widget build(BuildContext context) {
    final maxi = mois.fold<double>(1, (m, x) => [m, x.ventes, x.depenses].reduce((a, b) => a > b ? a : b));
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Mois par mois (ventes / charges)'),
        const SizedBox(height: 6),
        for (final m in mois)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              SizedBox(width: 120, child: Text(moisTexte(m.mois))),
              Expanded(
                child: Column(children: [
                  LinearProgressIndicator(value: m.ventes / maxi, minHeight: 8, color: couleurSucces),
                  const SizedBox(height: 2),
                  LinearProgressIndicator(value: m.depenses / maxi, minHeight: 8, color: couleurAttention),
                ]),
              ),
              SizedBox(
                width: 150,
                child: Text('${montantTexte(m.ventes)}\n${montantTexte(m.depenses)}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12)),
              ),
            ]),
          ),
      ]),
    );
  }
}
