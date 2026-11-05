// Courbes de poids moyen selon l'âge (une ou plusieurs portées), avec la
// courbe de référence en pointillés quand elle couvre les âges pesés.
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../app/theme.dart';
import '../data/croissance.dart';
import '../data/elevage.dart';
import '../i18n/i18n.dart';
import 'lepus_ui.dart';

/// Une courbe : nom (code de portée), couleur, pesées.
class CourbePoids {
  const CourbePoids(this.nom, this.couleur, this.points);
  final String nom;
  final Color couleur;
  final List<PointPoids> points;
}

/// Couleurs des portées (lisibles en clair comme en sombre).
const couleursPortees = [
  couleurInfo,
  terreCuite,
  Color(0xFF7A62CC),
  couleurSucces,
  couleurAttention,
  Color(0xFFC2185B),
];

class GraphiquePoids extends StatelessWidget {
  const GraphiquePoids({super.key, required this.titre, required this.courbes, this.reference = const [], this.aide});

  final String titre;
  final List<CourbePoids> courbes;

  /// Courbe de référence (âge en jours, kg), affichée sur les âges pesés.
  final List<(int, double)> reference;
  final String? aide;

  @override
  Widget build(BuildContext context) {
    final avecPoints = courbes.where((c) => c.points.isNotEmpty).toList();
    final ages = [for (final c in avecPoints) for (final p in c.points) p.ageJours];
    final style = TextStyle(fontSize: 10, color: Theme.of(context).colorScheme.outline);
    final gris = Theme.of(context).colorScheme.outline;

    Widget contenu;
    if (ages.isEmpty) {
      contenu = Center(child: Text('Aucune pesée enregistrée.', style: TextStyle(color: gris)));
    } else {
      final minX = math.max(0, ages.reduce(math.min) - 2).toDouble();
      final maxX = (ages.reduce(math.max) + 2).toDouble();
      final ref = [for (final (a, kg) in reference) if (a >= minX && a <= maxX) FlSpot(a.toDouble(), kg)];
      final poids = [
        for (final c in avecPoints) for (final p in c.points) p.poidsMoyenKg,
        for (final s in ref) s.y,
      ];
      final maxY = poids.reduce(math.max) * 1.15;
      final pasX = math.max(1, ((maxX - minX) / 6).ceil()).toDouble();
      contenu = LineChart(
        LineChartData(
          minX: minX,
          maxX: maxX,
          minY: 0,
          maxY: maxY,
          gridData: const FlGridData(drawVerticalLine: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 46,
                getTitlesWidget: (v, meta) => Text(poidsTexte(v), style: style),
              ),
            ),
            bottomTitles: AxisTitles(
              axisNameWidget: Text('Âge (jours)', style: style),
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                interval: pasX,
                getTitlesWidget: (v, meta) =>
                    Padding(padding: const EdgeInsets.only(top: 6), child: Text('J${v.round()}', style: style)),
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipItems: (touches) => [
                for (final t in touches)
                  LineTooltipItem(
                    'J${t.x.round()} · ${poidsTexte(t.y)}',
                    TextStyle(color: t.bar.color ?? gris, fontWeight: FontWeight.w600, fontSize: 12),
                  ),
              ],
            ),
          ),
          lineBarsData: [
            if (ref.length > 1)
              LineChartBarData(
                spots: ref,
                color: gris,
                barWidth: 2,
                dashArray: const [6, 4],
                dotData: const FlDotData(show: false),
              ),
            for (final c in avecPoints)
              LineChartBarData(
                spots: [for (final p in c.points) FlSpot(p.ageJours.toDouble(), p.poidsMoyenKg)],
                color: c.couleur,
                barWidth: 3,
                dotData: const FlDotData(show: true),
              ),
          ],
        ),
      );
    }

    final legende = [
      if (avecPoints.length > 1 || reference.isNotEmpty)
        for (final c in avecPoints) (c.nom, c.couleur, false),
      if (reference.isNotEmpty && ages.isNotEmpty) ('Référence', gris, true),
    ];

    return CarteVerre(
      rayon: 18,
      padding: const EdgeInsets.fromLTRB(14, 14, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(titre, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        if (aide != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(aide!, style: TextStyle(fontSize: 12, color: gris)),
          ),
        if (legende.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 16, runSpacing: 4, children: [
            for (final (nom, couleur, pointille) in legende)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 14,
                  height: pointille ? 2 : 12,
                  decoration: BoxDecoration(color: couleur, borderRadius: BorderRadius.circular(3)),
                ),
                const SizedBox(width: 6),
                Text(nom, style: const TextStyle(fontSize: 12)),
              ]),
          ]),
        ],
        const SizedBox(height: 12),
        SizedBox(height: 230, child: contenu),
      ]),
    );
  }
}
