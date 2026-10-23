// Séries des graphiques (rpc_series) : effectif, mortalité, production, ventes.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../app/session.dart';
import 'reproduction.dart';
import '../i18n/i18n.dart';

/// Période des graphiques, jusqu'à aujourd'hui.
enum PeriodeGraphique { mois3, mois6, mois12 }

const libellesPeriodesGraphiques = {
  PeriodeGraphique.mois3: '3 mois',
  PeriodeGraphique.mois6: '6 mois',
  PeriodeGraphique.mois12: '12 mois',
};

/// Du 1er jour du mois, N-1 mois avant, jusqu'à [jour].
(DateTime, DateTime) bornesGraphique(PeriodeGraphique p, DateTime jour) {
  final n = switch (p) { PeriodeGraphique.mois3 => 3, PeriodeGraphique.mois6 => 6, PeriodeGraphique.mois12 => 12 };
  return (DateTime(jour.year, jour.month - (n - 1)), DateTime(jour.year, jour.month, jour.day));
}

/// Une semaine ou un mois.
class PointSerie {
  const PointSerie({
    required this.debut,
    required this.fin,
    this.reproducteurs = 0,
    this.sousLaMere = 0,
    this.engraissement = 0,
    this.jeunesDebut = 0,
    this.entreesJeunes = 0,
    this.naissances = 0,
    this.misesBas = 0,
    this.sevres = 0,
    this.mortsSousLaMere = 0,
    this.mortsEngraissement = 0,
    this.mortsReproducteurs = 0,
    this.alimentsKg = 0,
    this.ventes,
    this.lapinsVendus,
    this.encaisse,
    this.charges,
  });

  final DateTime debut;
  final DateTime fin;
  final int reproducteurs;
  final int sousLaMere;
  final int engraissement;
  final int jeunesDebut;
  final int entreesJeunes;
  final int naissances;
  final int misesBas;
  final int sevres;
  final int mortsSousLaMere;
  final int mortsEngraissement;
  final int mortsReproducteurs;
  final double alimentsKg;
  final double? ventes; // null : le rôle ne lit pas les finances
  final int? lapinsVendus;
  final double? encaisse;
  final double? charges;

  int get total => reproducteurs + sousLaMere + engraissement;
  int get morts => mortsSousLaMere + mortsEngraissement + mortsReproducteurs;

  /// Morts des jeunes (sous la mère + engraissement) / (jeunes présents au début + entrés pendant la période).
  double? get tauxMortaliteJeunes {
    final base = jeunesDebut + entreesJeunes;
    return base <= 0 ? null : (mortsSousLaMere + mortsEngraissement) / base;
  }

  static int _i(Object? v) => (v as num?)?.toInt() ?? 0;
  static double _d(Object? v) => (v as num?)?.toDouble() ?? 0;

  factory PointSerie.depuisJson(Map<String, dynamic> j) => PointSerie(
        debut: DateTime.parse(j['debut'] as String),
        fin: DateTime.parse(j['fin'] as String),
        reproducteurs: _i(j['reproducteurs']),
        sousLaMere: _i(j['sous_la_mere']),
        engraissement: _i(j['engraissement']),
        jeunesDebut: _i(j['jeunes_debut']),
        entreesJeunes: _i(j['entrees_jeunes']),
        naissances: _i(j['naissances']),
        misesBas: _i(j['mises_bas']),
        sevres: _i(j['sevres']),
        mortsSousLaMere: _i(j['morts_sous_la_mere']),
        mortsEngraissement: _i(j['morts_engraissement']),
        mortsReproducteurs: _i(j['morts_reproducteurs']),
        alimentsKg: _d(j['aliments_kg']),
        ventes: (j['ventes'] as num?)?.toDouble(),
        lapinsVendus: (j['lapins_vendus'] as num?)?.toInt(),
        encaisse: (j['encaisse'] as num?)?.toDouble(),
        charges: (j['charges'] as num?)?.toDouble(),
      );
}

class Series {
  const Series({required this.pas, required this.finances, required this.points});
  final String pas; // semaine, mois
  final bool finances;
  final List<PointSerie> points;

  factory Series.depuisJson(Map<String, dynamic> j) => Series(
        pas: j['pas'] as String,
        finances: j['finances'] as bool? ?? false,
        points: [for (final p in (j['points'] as List?) ?? const []) PointSerie.depuisJson(Map<String, dynamic>.from(p as Map))],
      );

  /// Étiquette de l'axe : « 19/10 » (semaine) ou « oct. 26 » (mois).
  String etiquette(PointSerie p) => pas == 'semaine' ? DateFormat('dd/MM').format(p.debut) : formatDate('MMM yy').format(p.debut);

  int get morts => points.fold(0, (s, p) => s + p.morts);
  int get naissances => points.fold(0, (s, p) => s + p.naissances);
  int get sevres => points.fold(0, (s, p) => s + p.sevres);
  double get alimentsKg => points.fold(0, (s, p) => s + p.alimentsKg);
  double get ventes => points.fold(0, (s, p) => s + (p.ventes ?? 0));
  double get charges => points.fold(0, (s, p) => s + (p.charges ?? 0));
  int get lapinsVendus => points.fold(0, (s, p) => s + (p.lapinsVendus ?? 0));

  /// Taux de mortalité des jeunes sur toute la période : morts / (jeunes au début + entrés).
  double? get tauxMortaliteJeunes {
    if (points.isEmpty) return null;
    final base = points.first.jeunesDebut + points.fold<int>(0, (s, p) => s + p.entreesJeunes);
    final m = points.fold<int>(0, (s, p) => s + p.mortsSousLaMere + p.mortsEngraissement);
    return base <= 0 ? null : m / base;
  }

}

/// Nombre court pour un axe : 950, « 12 k », « 1,2 M ».
String nombreCourt(double v) {
  final a = v.abs();
  if (a >= 1e6) return '${(v / 1e6).toStringAsFixed(1).replaceAll('.', ',').replaceAll(',0', '')} M';
  if (a >= 1e3) return '${(v / 1e3).toStringAsFixed(a >= 1e4 ? 0 : 1).replaceAll('.', ',').replaceAll(',0', '')} k';
  return v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1).replaceAll('.', ',');
}

typedef CleSeries = ({String ferme, DateTime debut, DateTime fin});

final seriesProvider = FutureProvider.family<Series, CleSeries>((ref, cle) async {
  final r = await ref.watch(supabaseProvider).rpc('rpc_series',
      params: {'p_ferme_id': cle.ferme, 'p_debut': dateIso(cle.debut), 'p_fin': dateIso(cle.fin)});
  return Series.depuisJson(Map<String, dynamic>.from(r as Map));
});
