// « Graphiques » : évolution de l'effectif, mortalité, production, portées, ventes.
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/croissance.dart';
import '../data/elevage.dart';
import '../data/finances.dart';
import '../data/metriques.dart';
import '../data/rapports.dart';
import '../data/reproduction.dart';
import '../widgets/etats.dart';
import '../widgets/graphique_poids.dart';
import '../widgets/lepus_ui.dart';
import '../i18n/i18n.dart';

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

enum _Onglet { effectif, mortalite, production, portees, ventes }

const _libellesOnglets = {
  _Onglet.effectif: 'Effectif',
  _Onglet.mortalite: 'Mortalité',
  _Onglet.production: 'Production',
  _Onglet.portees: 'Portées',
  _Onglet.ventes: 'Ventes',
};

/// Maquette « Graphiques » : bandeau photo + chiffres (bureau), onglets du graphique
/// et choix de la période sur une ligne (deux barres pleine largeur sur téléphone).
class _GraphiquesPageState extends ConsumerState<GraphiquesPage> {
  PeriodeGraphique _periode = PeriodeGraphique.mois3;
  _Onglet _onglet = _Onglet.effectif;

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final (debut, fin) = bornesGraphique(_periode, DateTime.now());
    final cle = (ferme: ferme.id, debut: debut, fin: fin);
    final series = ref.watch(seriesProvider(cle));
    final finances = series.maybeWhen(data: (s) => s.finances, orElse: () => false);
    final onglets = [_Onglet.effectif, _Onglet.mortalite, _Onglet.production, _Onglet.portees, if (finances) _Onglet.ventes];
    final onglet = onglets.contains(_onglet) ? _onglet : _Onglet.effectif;
    final marge = margeContenu(context);
    final bureau = context.grandEcran;

    final choixOnglet = OngletsV2<_Onglet>(
      valeurs: [for (final o in onglets) (o, _libellesOnglets[o]!)],
      choisi: onglet,
      onChoix: (o) => setState(() => _onglet = o),
    );
    final choixPeriode = OngletsV2<PeriodeGraphique>(
      valeurs: [for (final p in PeriodeGraphique.values) (p, libellesPeriodesGraphiques[p]!)],
      choisi: _periode,
      onChoix: (p) => setState(() => _periode = p),
    );

    return ListView(
      padding: EdgeInsets.fromLTRB(marge, 4, marge, 28),
      children: [
        if (bureau)
          ActionsRubrique(children: [
            OutlinedButton.icon(
              onPressed: () => context.go('/rapports'),
              icon: const Icon(Icons.ios_share, size: 18),
              label: const Text('Exporter'),
            ),
          ]),
        if (series case AsyncData(:final value) when value.points.isNotEmpty) _Bandeau(value),
        LayoutBuilder(builder: (context, c) {
          if (c.maxWidth >= 760) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [
                Flexible(flex: 3, child: Align(alignment: Alignment.centerLeft, child: choixOnglet)),
                const SizedBox(width: 12),
                Flexible(flex: 2, child: Align(alignment: Alignment.centerRight, child: choixPeriode)),
              ]),
            );
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            choixPeriode,
            const SizedBox(height: 10),
            choixOnglet,
          ]);
        }),
        if (onglet == _Onglet.portees)
          _Portees(fermeId: ferme.id, debut: debut, fin: fin)
        else
        switch (series) {
          AsyncData(:final value) => switch (onglet) {
              _Onglet.effectif => _Effectif(value),
              _Onglet.mortalite => _Mortalite(value),
              _Onglet.production => _Production(value),
              _Onglet.ventes => _Ventes(value),
              _Onglet.portees => const SizedBox.shrink(),
            },
          AsyncError(:final error) => EtatErreur(erreur: error, reessayer: () => ref.invalidate(seriesProvider(cle))),
          _ => const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
        },
      ],
    );
  }
}

/// Bandeau bureau : effectif actuel et évolution depuis le début de la période.
class _Bandeau extends StatelessWidget {
  const _Bandeau(this.s);
  final Series s;

  @override
  Widget build(BuildContext context) {
    final premier = s.points.first;
    final dernier = s.points.last;
    final ecart = dernier.total - premier.total;
    return BandeauDesktop(
      image: 'assets/images/tablette.jpg',
      surtitre: 'Effectif du cheptel',
      titre: '${dernier.total} lapins',
      ligne: '${ecart >= 0 ? '+' : ''}$ecart depuis le ${formatDate('d MMMM', 'MMMM d').format(premier.debut)}',
      chiffres: [
        ChiffreCle('${dernier.reproducteurs}', 'reproducteurs', couleur: couleurV2(context, TonV2.vert)),
        ChiffreCle('${dernier.sousLaMere}', 'sous la mère', couleur: _violet),
        ChiffreCle('${dernier.engraissement}', 'en engraissement', couleur: _bleu),
        ChiffreCle('${s.morts}', 'morts sur la période', couleur: _orange),
      ],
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
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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

/// Évolution des portées nées sur la période : croissance, taille, poids au sevrage.
/// Calculé à partir des portées et des pesées (lisibles par tous les rôles).
class _Portees extends ConsumerWidget {
  const _Portees({required this.fermeId, required this.debut, required this.fin});
  final String fermeId;
  final DateTime debut;
  final DateTime fin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final portees = ref.watch(porteesProvider(fermeId));
    final pesees = ref.watch(peseesProvider(fermeId));
    final animaux = ref.watch(animauxProvider(fermeId)).maybeWhen(data: (l) => l, orElse: () => const <Animal>[]);
    final ageSevrage = ref.watch(parametresProvider(fermeId)).maybeWhen(data: (p) => (p['age_sevrage'] ?? 30).round(), orElse: () => 30);

    return switch ((portees, pesees)) {
      (AsyncError(:final error), _) || (_, AsyncError(:final error)) => EtatErreur(
          erreur: error,
          reessayer: () {
            ref.invalidate(porteesProvider(fermeId));
            ref.invalidate(peseesProvider(fermeId));
          }),
      (AsyncData(value: final lp), AsyncData(value: final lpe)) => () {
          final debutJour = DateTime(debut.year, debut.month, debut.day);
          final liste = lp.where((p) => !p.dateNaissance.isBefore(debutJour) && !p.dateNaissance.isAfter(fin)).toList()
            ..sort((a, b) => a.dateNaissance.compareTo(b.dateNaissance));
          if (liste.isEmpty) return const EtatVide(icone: Icons.child_friendly, message: 'Aucune portée née sur la période.');
          final suivis = {for (final p in liste) p.id: suiviPoids(lpe, porteeId: p.id, naissance: p.dateNaissance)};
          final meres = {for (final a in animaux) a.id: a};

          // Chiffres de la période
          final nesVivants = liste.fold<int>(0, (t, p) => t + p.nesVivants);
          final morts = liste.fold<int>(0, (t, p) => t + p.morts);
          final poidsSevrage = [
            for (final p in liste)
              if (peseeAvant(suivis[p.id]!, ageSevrage + 3) case final x? when x.ageJours >= ageSevrage - 10) x.poidsMoyenKg,
          ];
          final gains = [for (final p in liste) ?gainMoyen(suivis[p.id]!)];
          double? moyenne(List<double> v) => v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
          final poidsSevrageMoyen = moyenne(poidsSevrage);
          final gainMoyenPeriode = moyenne(gains);

          // Courbes : les 6 portées pesées les plus récentes
          final pesees6 = liste.where((p) => suivis[p.id]!.isNotEmpty).toList().reversed.take(6).toList().reversed.toList();
          final races = <String, int>{};
          for (final p in pesees6) {
            final r = meres[p.mereId]?.raceId;
            if (r != null) races[r] = (races[r] ?? 0) + 1;
          }
          final race = races.isEmpty ? null : (races.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
          final reference = race == null
              ? const <(int, double)>[]
              : ref.watch(courbeCroissanceProvider(race)).maybeWhen(data: (c) => c, orElse: () => const <(int, double)>[]);

          // Barres : les 12 dernières portées
          final dernieres = liste.length > 12 ? liste.sublist(liste.length - 12) : liste;
          final etiquettes = [for (final p in dernieres) formatDate('dd/MM', 'MM/dd').format(p.dateNaissance)];

          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _Chiffres([
              ('${liste.length}', liste.length > 1 ? 'portées nées' : 'portée née'),
              (nombreCourt(nesVivants / liste.length), 'nés vivants par portée'),
              (pourcentTexte(nesVivants > 0 ? morts / nesVivants : null), 'mortalité sous la mère'),
              (poidsSevrageMoyen == null ? '—' : poidsTexte(poidsSevrageMoyen), 'poids moyen au sevrage'),
              (gainMoyenPeriode == null ? '—' : '${gainMoyenPeriode.round()} g/j', 'gain moyen quotidien'),
            ]),
            const SizedBox(height: 12),
            GraphiquePoids(
              titre: 'Croissance des portées',
              aide: 'Poids moyen des lapereaux selon l\'âge (6 portées pesées les plus récentes)'
                  '${reference.isEmpty ? '' : ' ; pointillés : poids attendu'}',
              courbes: [
                for (final (i, p) in pesees6.indexed)
                  CourbePoids('${meres[p.mereId]?.code ?? p.code} · ${formatDate('dd/MM', 'MM/dd').format(p.dateNaissance)}',
                      couleursPortees[i % couleursPortees.length], suivis[p.id]!),
              ],
              reference: reference,
            ),
            _Graphique(
              titre: 'Taille des portées',
              aide: 'Par date de naissance (12 dernières portées de la période)',
              barres: true,
              series: [
                _Serie('Nés vivants', _bleu, [for (final p in dernieres) p.nesVivants.toDouble()]),
                _Serie('Vivants ou sevrés', couleurV2(context, TonV2.vert), [for (final p in dernieres) (p.effectif + p.sevres).toDouble()]),
                _Serie('Morts sous la mère', _rouge, [for (final p in dernieres) p.morts.toDouble()]),
              ],
              etiquettes: etiquettes,
            ),
            _Graphique(
              titre: 'Poids moyen au sevrage',
              aide: 'Dernière pesée avant J${ageSevrage + 3} (0 si la portée n\'a pas été pesée à cet âge)',
              barres: true,
              series: [
                _Serie('Poids au sevrage', _orange, [
                  for (final p in dernieres)
                    if (peseeAvant(suivis[p.id]!, ageSevrage + 3) case final x? when x.ageJours >= ageSevrage - 10)
                      x.poidsMoyenKg
                    else
                      0,
                ]),
              ],
              etiquettes: etiquettes,
              formatY: poidsTexte,
            ),
          ]);
        }(),
      _ => const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
    };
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
