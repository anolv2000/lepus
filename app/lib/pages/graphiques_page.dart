// « Graphiques » : évolution de l'effectif, mortalité, production, ventes.
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/finances.dart';
import '../data/metriques.dart';
import '../data/rapports.dart';
import '../widgets/etats.dart';
import '../widgets/defilant.dart';
import '../widgets/lepus_ui.dart';

// Couleurs des séries : lisibles sur fond sombre comme sur fond clair.
const _bleu = couleurInfo;
const _orange = terreCuite;
const _rouge = couleurCritique;
const _violet = Color(0xFF7A62CC);

class GraphiquesPage extends ConsumerStatefulWidget {
  const GraphiquesPage({super.key});

  @override
  ConsumerState<GraphiquesPage> createState() => _GraphiquesPageState();
}

class _GraphiquesPageState extends ConsumerState<GraphiquesPage> {
  PeriodeGraphique _periode = PeriodeGraphique.mois3;

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final (debut, fin) = bornesGraphique(_periode, DateTime.now());
    final cle = (ferme: ferme.id, debut: debut, fin: fin);
    final series = ref.watch(seriesProvider(cle));
    final finances = series.maybeWhen(data: (s) => s.finances, orElse: () => false);
    final onglets = ['Effectif', 'Mortalité', 'Production', if (finances) 'Ventes'];

    return DefaultTabController(
      key: ValueKey(onglets.length),
      length: onglets.length,
      child: Column(children: [
        Padding(
          padding: EdgeInsets.fromLTRB(margeContenu(context), 4, margeContenu(context), 0),
          child: Defilant(child: SegmentedButton<PeriodeGraphique>(
            showSelectedIcon: false,
            segments: [
              for (final p in PeriodeGraphique.values) ButtonSegment(value: p, label: Text(libellesPeriodesGraphiques[p]!)),
            ],
            selected: {_periode},
            onSelectionChanged: (s) => setState(() => _periode = s.first),
          )),
        ),
        TabBar(isScrollable: true, tabAlignment: TabAlignment.center, tabs: [for (final o in onglets) Tab(text: o)]),
        Expanded(
          child: switch (series) {
            AsyncData(:final value) => TabBarView(children: [
                _Effectif(value),
                _Mortalite(value),
                _Production(value),
                if (finances) _Ventes(value),
              ]),
            AsyncError(:final error) => EtatErreur(erreur: error, reessayer: () => ref.invalidate(seriesProvider(cle))),
            _ => const Center(child: CircularProgressIndicator()),
          },
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------
// Onglets
// ---------------------------------------------------------------------

class _Effectif extends StatelessWidget {
  const _Effectif(this.s);
  final Series s;

  @override
  Widget build(BuildContext context) {
    final p = s.points;
    if (p.isEmpty) return const EtatVide(icone: Icons.show_chart, message: 'Aucune donnée sur la période.');
    final dernier = p.last;
    return ListView(padding: EdgeInsets.fromLTRB(margeContenu(context), 0, margeContenu(context), 28), children: [
      _Chiffres([
        ('${dernier.total}', 'lapins aujourd\'hui'),
        ('${dernier.reproducteurs}', 'reproducteurs'),
        ('${dernier.sousLaMere}', 'sous la mère'),
        ('${dernier.engraissement}', 'en engraissement'),
      ]),
      _Graphique(
        titre: 'Évolution de l\'effectif (fin de ${s.pas == 'semaine' ? 'semaine' : 'mois'})',
        series: [
          _Serie('Total', couleurV2(context, TonV2.vert), [for (final x in p) x.total.toDouble()]),
          _Serie('Reproducteurs', _violet, [for (final x in p) x.reproducteurs.toDouble()]),
          _Serie('Sous la mère', _bleu, [for (final x in p) x.sousLaMere.toDouble()]),
          _Serie('Engraissement', _orange, [for (final x in p) x.engraissement.toDouble()]),
        ],
        etiquettes: [for (final x in p) s.etiquette(x)],
      ),
    ]);
  }
}

class _Mortalite extends StatelessWidget {
  const _Mortalite(this.s);
  final Series s;

  @override
  Widget build(BuildContext context) {
    final p = s.points;
    if (p.isEmpty) return const EtatVide(icone: Icons.show_chart, message: 'Aucune donnée sur la période.');
    final taux = s.tauxMortaliteJeunes;
    return ListView(padding: EdgeInsets.fromLTRB(margeContenu(context), 0, margeContenu(context), 28), children: [
      _Chiffres([
        ('${s.morts}', 'morts sur la période'),
        (pourcentTexte(taux), 'mortalité des jeunes'),
        ('${p.fold<int>(0, (a, x) => a + x.mortsSousLaMere)}', 'sous la mère'),
        ('${p.fold<int>(0, (a, x) => a + x.mortsEngraissement)}', 'en engraissement'),
        ('${p.fold<int>(0, (a, x) => a + x.mortsReproducteurs)}', 'reproducteurs'),
      ], couleurPremier: s.morts > 0 ? couleurV2(context, TonV2.terre) : null),
      _Graphique(
        titre: 'Morts par ${s.pas == 'semaine' ? 'semaine' : 'mois'}',
        empile: true,
        barres: true,
        series: [
          _Serie('Sous la mère', _bleu, [for (final x in p) x.mortsSousLaMere.toDouble()]),
          _Serie('Engraissement', _orange, [for (final x in p) x.mortsEngraissement.toDouble()]),
          _Serie('Reproducteurs', _violet, [for (final x in p) x.mortsReproducteurs.toDouble()]),
        ],
        etiquettes: [for (final x in p) s.etiquette(x)],
      ),
      _Graphique(
        titre: 'Taux de mortalité des jeunes (%)',
        aide: 'Morts sous la mère et en engraissement ÷ (jeunes présents au début + entrés pendant la période)',
        series: [_Serie('Mortalité', _rouge, [for (final x in p) (x.tauxMortaliteJeunes ?? 0) * 100])],
        etiquettes: [for (final x in p) s.etiquette(x)],
        formatY: (v) => '${nombreCourt(v)} %',
      ),
    ]);
  }
}

class _Production extends StatelessWidget {
  const _Production(this.s);
  final Series s;

  @override
  Widget build(BuildContext context) {
    final p = s.points;
    if (p.isEmpty) return const EtatVide(icone: Icons.show_chart, message: 'Aucune donnée sur la période.');
    return ListView(padding: EdgeInsets.fromLTRB(margeContenu(context), 0, margeContenu(context), 28), children: [
      _Chiffres([
        ('${p.fold<int>(0, (a, x) => a + x.misesBas)}', 'mises bas'),
        ('${s.naissances}', 'nés vivants'),
        ('${s.sevres}', 'sevrés'),
        ('${nombreCourt(s.alimentsKg)} kg', 'aliments servis'),
      ]),
      _Graphique(
        titre: 'Naissances et sevrages',
        barres: true,
        series: [
          _Serie('Nés vivants', _bleu, [for (final x in p) x.naissances.toDouble()]),
          _Serie('Sevrés', couleurV2(context, TonV2.vert), [for (final x in p) x.sevres.toDouble()]),
        ],
        etiquettes: [for (final x in p) s.etiquette(x)],
      ),
      _Graphique(
        titre: 'Aliments servis (kg)',
        barres: true,
        series: [_Serie('Aliments', _orange, [for (final x in p) x.alimentsKg])],
        etiquettes: [for (final x in p) s.etiquette(x)],
      ),
    ]);
  }
}

class _Ventes extends StatelessWidget {
  const _Ventes(this.s);
  final Series s;

  @override
  Widget build(BuildContext context) {
    final p = s.points;
    if (p.isEmpty) return const EtatVide(icone: Icons.show_chart, message: 'Aucune donnée sur la période.');
    final resultat = s.ventes - s.charges;
    return ListView(padding: EdgeInsets.fromLTRB(margeContenu(context), 0, margeContenu(context), 28), children: [
      _Chiffres([
        (montantTexte(s.ventes), 'ventes'),
        (montantTexte(s.charges), 'charges'),
        (montantTexte(resultat), 'résultat'),
        ('${s.lapinsVendus}', 'lapins vendus'),
      ]),
      _Graphique(
        titre: 'Ventes et charges (FCFA)',
        barres: true,
        series: [
          _Serie('Ventes', couleurV2(context, TonV2.vert), [for (final x in p) x.ventes ?? 0]),
          _Serie('Charges', _orange, [for (final x in p) x.charges ?? 0]),
        ],
        etiquettes: [for (final x in p) s.etiquette(x)],
        formatY: nombreCourt,
      ),
      _Graphique(
        titre: 'Encaissements (FCFA)',
        series: [_Serie('Encaissé', _bleu, [for (final x in p) x.encaisse ?? 0])],
        etiquettes: [for (final x in p) s.etiquette(x)],
        formatY: nombreCourt,
      ),
      _Graphique(
        titre: 'Lapins vendus',
        barres: true,
        series: [_Serie('Lapins', _violet, [for (final x in p) (x.lapinsVendus ?? 0).toDouble()])],
        etiquettes: [for (final x in p) s.etiquette(x)],
      ),
    ]);
  }
}

// ---------------------------------------------------------------------
// Briques
// ---------------------------------------------------------------------

class _Chiffres extends StatelessWidget {
  const _Chiffres(this.chiffres, {this.couleurPremier});
  final List<(String, String)> chiffres;
  final Color? couleurPremier;

  @override
  Widget build(BuildContext context) {
    // Grille v2 : chiffres centrés, séparés par de fins traits (4 par ligne au plus)
    final n = chiffres.length;
    final colonnes = n <= 4 ? n : 3;
    final bordure = context.tons.bordure;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: CarteVerre(
        rayon: 18,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
        child: LayoutBuilder(builder: (context, c) {
          final l = c.maxWidth / colonnes;
          return Wrap(runSpacing: 14, children: [
            for (final (i, (valeur, libelle)) in chiffres.indexed)
              Container(
                width: l,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  border: (i % colonnes) < colonnes - 1 && i < n - 1 ? Border(right: BorderSide(color: bordure)) : null,
                ),
                child: Column(children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(valeur,
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: i == 0 ? (couleurPremier ?? context.tons.accent) : null,
                        )),
                  ),
                  const SizedBox(height: 2),
                  Text(libelle, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, height: 1.25, color: context.tons.texteDiscret)),
                ]),
              ),
          ]);
        }),
      ),
    );
  }
}

class _Serie {
  const _Serie(this.nom, this.couleur, this.valeurs);
  final String nom;
  final Color couleur;
  final List<double> valeurs;
}

/// Carte avec un graphique en courbes ou en barres (groupées ou empilées) et sa légende.
class _Graphique extends StatelessWidget {
  const _Graphique({
    required this.titre,
    required this.series,
    required this.etiquettes,
    this.barres = false,
    this.empile = false,
    this.formatY,
    this.aide,
  });

  final String titre;
  final List<_Serie> series;
  final List<String> etiquettes;
  final bool barres;
  final bool empile;
  final String Function(double)? formatY;
  final String? aide;

  String _y(double v) => (formatY ?? nombreCourt)(v);

  FlTitlesData _titres(BuildContext context) {
    final n = etiquettes.length;
    final pas = math.max(1, (n / 6).ceil());
    final style = TextStyle(fontSize: 10, color: Theme.of(context).colorScheme.outline);
    return FlTitlesData(
      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      leftTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 46,
          getTitlesWidget: (valeur, meta) => Text(_y(valeur), style: style),
        ),
      ),
      bottomTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 26,
          interval: 1,
          getTitlesWidget: (valeur, meta) {
            final i = valeur.toInt();
            if (valeur != i.toDouble() || i < 0 || i >= n || i % pas != 0) return const SizedBox.shrink();
            return Padding(padding: const EdgeInsets.only(top: 6), child: Text(etiquettes[i], style: style));
          },
        ),
      ),
    );
  }

  Widget _courbes(BuildContext context) => LineChart(
        LineChartData(
          minY: 0,
          titlesData: _titres(context),
          gridData: const FlGridData(drawVerticalLine: false),
          borderData: FlBorderData(show: false),
          lineBarsData: [
            for (final s in series)
              LineChartBarData(
                spots: [for (final (i, v) in s.valeurs.indexed) FlSpot(i.toDouble(), v)],
                color: s.couleur,
                barWidth: 3,
                dotData: FlDotData(show: etiquettes.length <= 16),
              ),
          ],
        ),
      );

  Widget _barres(BuildContext context) {
    final n = etiquettes.length;
    final largeur = empile ? (n <= 8 ? 18.0 : 10.0) : (n <= 8 ? 10.0 : 5.0);
    return BarChart(
      BarChartData(
        titlesData: _titres(context),
        gridData: const FlGridData(drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        alignment: BarChartAlignment.spaceAround,
        barGroups: [
          for (var i = 0; i < n; i++)
            empile
                ? BarChartGroupData(x: i, barRods: [_rodEmpile(i, largeur)])
                : BarChartGroupData(x: i, barsSpace: 2, barRods: [
                    for (final s in series)
                      BarChartRodData(toY: s.valeurs[i], color: s.couleur, width: largeur, borderRadius: BorderRadius.circular(2)),
                  ]),
        ],
      ),
    );
  }

  BarChartRodData _rodEmpile(int i, double largeur) {
    var bas = 0.0;
    final items = <BarChartRodStackItem>[];
    for (final s in series) {
      final haut = bas + s.valeurs[i];
      if (haut > bas) items.add(BarChartRodStackItem(bas, haut, s.couleur));
      bas = haut;
    }
    return BarChartRodData(
      toY: bas,
      width: largeur,
      color: series.last.couleur,
      rodStackItems: items,
      borderRadius: BorderRadius.circular(2),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vide = series.every((s) => s.valeurs.every((v) => v == 0));
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: CarteVerre(
        rayon: 18,
        padding: const EdgeInsets.fromLTRB(14, 14, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titre, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          if (aide != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(aide!, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.outline)),
            ),
          if (series.length > 1) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 16, runSpacing: 4, children: [
              for (final s in series)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 12, height: 12, decoration: BoxDecoration(color: s.couleur, borderRadius: BorderRadius.circular(3))),
                  const SizedBox(width: 6),
                  Text(s.nom, style: const TextStyle(fontSize: 12)),
                ]),
            ]),
          ],
          const SizedBox(height: 12),
          SizedBox(
            height: 220,
            child: vide
                ? Center(child: Text('Rien sur la période.', style: TextStyle(color: Theme.of(context).colorScheme.outline)))
                : (barres ? _barres(context) : _courbes(context)),
          ),
        ]),
      ),
    );
  }
}
