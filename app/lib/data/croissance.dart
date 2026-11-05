// Suivi des poids des portées : pesées dans l'ordre, gain moyen quotidien,
// courbe de croissance de référence (catalogue LEPUS ou celle de l'organisation).
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/session.dart';
import 'elevage.dart';
import 'reproduction.dart';

/// Une pesée d'une portée, avec l'âge des lapereaux et le gain depuis la pesée précédente.
class PointPoids {
  const PointPoids({required this.date, required this.ageJours, required this.poidsMoyenKg, required this.nb, this.gainGJour});

  final DateTime date;
  final int ageJours;
  final double poidsMoyenKg;
  final int nb;

  /// Gain moyen quotidien depuis la pesée précédente, en grammes par jour (null pour la première).
  final double? gainGJour;
}

/// Nombre de jours entre deux dates (calendrier, sans effet des changements d'heure).
int joursEntre(DateTime debut, DateTime fin) =>
    DateTime.utc(fin.year, fin.month, fin.day).difference(DateTime.utc(debut.year, debut.month, debut.day)).inDays;

/// Pesées d'une portée, de la plus ancienne à la plus récente.
List<PointPoids> suiviPoids(List<Pesee> pesees, {required String porteeId, required DateTime naissance}) {
  final liste = pesees.where((p) => p.porteeId == porteeId).toList()..sort((a, b) => a.date.compareTo(b.date));
  final points = <PointPoids>[];
  for (final p in liste) {
    final age = p.ageJours ?? joursEntre(naissance, p.date);
    final prec = points.isEmpty ? null : points.last;
    final gain = prec != null && age > prec.ageJours ? (p.poidsMoyenKg - prec.poidsMoyenKg) * 1000 / (age - prec.ageJours) : null;
    points.add(PointPoids(date: p.date, ageJours: age, poidsMoyenKg: p.poidsMoyenKg, nb: p.nbIndividus, gainGJour: gain));
  }
  return points;
}

/// Dernière pesée faite au plus tard à [ageMax] jours (poids au sevrage, par exemple).
PointPoids? peseeAvant(List<PointPoids> points, int ageMax) =>
    points.where((p) => p.ageJours <= ageMax).lastOrNull;

/// Gain moyen quotidien sur toute la période pesée (g/j), null s'il faut au moins deux pesées.
double? gainMoyen(List<PointPoids> points) {
  if (points.length < 2) return null;
  final jours = points.last.ageJours - points.first.ageJours;
  if (jours <= 0) return null;
  return (points.last.poidsMoyenKg - points.first.poidsMoyenKg) * 1000 / jours;
}

/// Part des lapereaux nés vivants morts sous la mère (null sans naissance vivante).
double? mortaliteSousLaMere(PorteeVue p) => p.nesVivants > 0 ? p.morts / p.nesVivants : null;

/// Poids attendu à [age] jours sur une courbe (âge, kg) triée ; null hors de la courbe.
double? poidsAttendu(List<(int, double)> courbe, int age) {
  if (courbe.isEmpty || age < courbe.first.$1 || age > courbe.last.$1) return null;
  for (var i = 0; i < courbe.length; i++) {
    final (a, kg) = courbe[i];
    if (a == age) return kg;
    if (a > age) {
      final (a0, kg0) = courbe[i - 1];
      return kg0 + (kg - kg0) * (age - a0) / (a - a0);
    }
  }
  return null;
}

/// Courbe de croissance d'une race : celle de l'organisation si elle existe, sinon le catalogue LEPUS.
final courbeCroissanceProvider = FutureProvider.family<List<(int, double)>, String>((ref, raceId) async {
  final lignes = await ref
      .watch(supabaseProvider)
      .from('courbes_croissance')
      .select('organisation_id, age_jours, poids_attendu_kg')
      .eq('race_id', raceId)
      .isFilter('annule_le', null)
      .order('age_jours');
  final propres = lignes.where((l) => l['organisation_id'] != null).toList();
  return [
    for (final l in propres.isNotEmpty ? propres : lignes)
      ((l['age_jours'] as num).toInt(), (l['poids_attendu_kg'] as num).toDouble()),
  ];
});
