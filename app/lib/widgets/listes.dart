// Listes de l'accueil, sans accès au serveur (testables avec des données fictives).
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../app/theme.dart';
import '../data/modeles.dart';
import '../data/regroupement.dart';
import 'etats.dart';
import 'lepus_ui.dart';

final _jourLong = DateFormat('EEEE d MMMM', 'fr_FR');

IconData iconeTache(String type) => switch (type) {
      'palpation' => Icons.touch_app,
      'mise_bas' => Icons.child_friendly,
      'pesee' => Icons.monitor_weight,
      'controle_portee' => Icons.fact_check,
      'sevrage' => Icons.call_split,
      'soin' => Icons.medical_services,
      'stock' => Icons.inventory_2,
      _ => Icons.task_alt,
    };

/// Tâches regroupées : en retard, aujourd'hui, 7 prochains jours.
class ListeTaches extends StatelessWidget {
  const ListeTaches({super.key, required this.taches, required this.maintenant, this.onTap, this.integree = false});

  final List<Tache> taches;
  final DateTime maintenant;
  final ValueChanged<Tache>? onTap;

  /// Placée dans une page qui défile déjà (carte de l'accueil) : simple colonne.
  final bool integree;

  @override
  Widget build(BuildContext context) {
    final g = grouperTaches(taches, maintenant);
    if (g.values.every((l) => l.isEmpty)) {
      return const EtatVide(icone: Icons.celebration, message: 'Aucune tâche pour les 7 prochains jours.');
    }
    final couleurs = Theme.of(context).colorScheme;
    final lignes = <Widget>[
      if (g[Urgence.enRetard]!.isNotEmpty) ...[
        _Titre('En retard', g[Urgence.enRetard]!.length, couleurCritique),
        for (final t in g[Urgence.enRetard]!)
          _LigneTache(t, 'En retard de ${joursDeRetard(t, maintenant)} j', couleurCritique, onTap),
      ],
      _Titre('Aujourd\'hui', g[Urgence.aujourdhui]!.length, couleurs.primary),
      if (g[Urgence.aujourdhui]!.isEmpty)
        const ListTile(dense: true, title: Text('Rien de prévu aujourd\'hui.'))
      else
        for (final t in g[Urgence.aujourdhui]!) _LigneTache(t, t.assigneNom ?? 'Aujourd\'hui', couleurs.primary, onTap),
      if (g[Urgence.aVenir]!.isNotEmpty) ...[
        _Titre('À venir', g[Urgence.aVenir]!.length, couleurs.outline),
        for (final t in g[Urgence.aVenir]!) _LigneTache(t, _jourLong.format(t.echeance), couleurs.outline, onTap),
      ],
    ];
    if (integree) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: lignes);
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: lignes);
  }
}

class _Titre extends StatelessWidget {
  const _Titre(this.texte, this.nombre, this.couleur);

  final String texte;
  final int nombre;
  final Color couleur;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text('$texte ($nombre)',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(color: couleur, fontWeight: FontWeight.bold)),
      );
}

class _LigneTache extends StatelessWidget {
  const _LigneTache(this.tache, this.sousTitre, this.couleur, this.onTap);

  final Tache tache;
  final String sousTitre;
  final Color couleur;
  final ValueChanged<Tache>? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: CircleAvatar(
          backgroundColor: couleur.withValues(alpha: 0.12),
          foregroundColor: couleur,
          child: Icon(iconeTache(tache.type)),
        ),
        title: Text(tache.titre),
        subtitle: Text(sousTitre),
        trailing: onTap == null ? null : const Icon(Icons.chevron_right),
        onTap: onTap == null ? null : () => onTap!(tache),
      );
}

/// Alertes non résolues, critiques d'abord.
class ListeAlertes extends StatelessWidget {
  const ListeAlertes({super.key, required this.alertes, this.onTap, this.action});

  final List<Alerte> alertes;
  final ValueChanged<Alerte>? onTap;

  /// Libellé de l'action proposée pour une alerte (null = pas d'action).
  final String? Function(Alerte)? action;

  @override
  Widget build(BuildContext context) {
    if (alertes.isEmpty) {
      return const EtatVide(icone: Icons.verified, message: 'Aucune alerte en cours.');
    }
    final format = DateFormat('d MMM à HH:mm', 'fr_FR');
    return ListView(
      padding: EdgeInsets.fromLTRB(margeContenu(context), 0, margeContenu(context), 24),
      children: [
        for (final a in trierAlertes(alertes))
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: couleurGravite(a.gravite), width: a.gravite == Gravite.critique ? 2 : 1),
            ),
            child: ListTile(
              leading: Icon(iconeGravite(a.gravite), color: couleurGravite(a.gravite)),
              title: Text('${libelleGravite(a.gravite)} · ${a.libelleType}',
                  style: TextStyle(color: couleurGravite(a.gravite), fontWeight: FontWeight.w600)),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('${a.message}\n${format.format(a.creeLe)}'),
              ),
              isThreeLine: true,
              trailing: action?.call(a) == null
                  ? null
                  : TextButton(onPressed: () => onTap?.call(a), child: Text(action!(a)!)),
              onTap: onTap == null || action?.call(a) == null ? null : () => onTap!(a),
            ),
          ),
      ],
    );
  }
}

Color couleurGravite(Gravite g) => switch (g) {
      Gravite.critique => couleurCritique,
      Gravite.attention => couleurAttention,
      Gravite.info => couleurInfo,
    };

IconData iconeGravite(Gravite g) => switch (g) {
      Gravite.critique => Icons.report,
      Gravite.attention => Icons.warning_amber,
      Gravite.info => Icons.info_outline,
    };

String libelleGravite(Gravite g) => switch (g) {
      Gravite.critique => 'Critique',
      Gravite.attention => 'Attention',
      Gravite.info => 'Info',
    };
