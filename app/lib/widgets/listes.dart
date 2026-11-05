// Listes de l'accueil, sans accès au serveur (testables avec des données fictives).
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:intl/intl.dart';

import '../app/theme.dart';
import '../data/modeles.dart';
import '../data/regroupement.dart';
import 'etats.dart';
import 'lepus_ui.dart';
import '../i18n/i18n.dart';

DateFormat get _jourLong => formatDate('EEEE d MMMM', 'EEEE, MMMM d');

IconData iconeTache(String type) => switch (type) {
      'palpation' => Icons.touch_app,
      'mise_bas' => Icons.child_friendly,
      'pesee' => Icons.monitor_weight,
      'controle_portee' => Icons.fact_check,
      'sevrage' => Icons.cruelty_free,
      'soin' => Icons.medical_services,
      'stock' => Icons.inventory_2,
      'abattage' => Icons.ac_unit,
      _ => Icons.task_alt,
    };

/// Icône d'une tâche. Le sevrage a son dessin propre : un lapin et une flèche
/// (les lapereaux quittent la mère pour leur lot) ; les autres, l'icône Material.
class IconeTache extends StatelessWidget {
  const IconeTache(this.type, {super.key, this.size, this.color});

  final String type;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    if (type != 'sevrage') return Icon(iconeTache(type), size: size, color: color);
    final theme = IconTheme.of(context);
    final taille = size ?? theme.size ?? 24;
    final couleur = color ?? theme.color;
    return Semantics(
      label: tr('Sevrage'),
      child: SizedBox(
        width: taille,
        height: taille,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned(left: -taille * 0.08, top: 0, child: Icon(Icons.cruelty_free, size: taille * 0.86, color: couleur)),
          Positioned(right: -taille * 0.14, bottom: -taille * 0.06, child: Icon(Icons.east, size: taille * 0.56, color: couleur)),
        ]),
      ),
    );
  }
}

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
          child: IconeTache(tache.type),
        ),
        title: Text(tache.titre),
        subtitle: Text(sousTitre),
        trailing: onTap == null ? null : const Icon(Icons.chevron_right),
        onTap: onTap == null ? null : () => onTap!(tache),
      );
}

/// Alertes non résolues, critiques d'abord.
/// Écran des alertes (maquette « Desktop — Alertes », déclinée sur les 4 formats) :
/// chiffres par gravité, recherche, onglets Toutes / Critiques / Attention, lignes avec action.
class ListeAlertes extends StatefulWidget {
  const ListeAlertes({super.key, required this.alertes, this.onTap, this.action, this.onEffacer});

  final List<Alerte> alertes;
  final ValueChanged<Alerte>? onTap;

  /// Effacer des alertes (propriétaire, administrateur) ; null = pas proposé.
  final Future<void> Function(List<Alerte>)? onEffacer;

  /// Libellé de l'action proposée pour une alerte (null = pas d'action).
  final String? Function(Alerte)? action;

  @override
  State<ListeAlertes> createState() => _ListeAlertesState();
}

class _ListeAlertesState extends State<ListeAlertes> {
  Gravite? _gravite; // null = toutes
  String _recherche = '';

  Future<void> _effacerTout(BuildContext context, List<Alerte> alertes) async {
    final n = alertes.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogue) => AlertDialog(
        title: Text(n > 1 ? 'Effacer $n alertes ?' : 'Effacer l\'alerte ?'),
        content: const Text(
            'Elles disparaissent de la liste pour toute la ferme. Une alerte revient si la situation s\'aggrave, '
            'et disparaît d\'elle-même quand elle est réglée.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogue, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(dialogue, true), child: const Text('Effacer')),
        ],
      ),
    );
    if (ok == true) await widget.onEffacer!(alertes);
  }

  @override
  Widget build(BuildContext context) {
    final alertes = widget.alertes;
    final marge = margeContenu(context);
    if (alertes.isEmpty) {
      return ListView(padding: EdgeInsets.fromLTRB(marge, 0, marge, 24), children: const [
        EtatVide(icone: Icons.verified, message: 'Aucune alerte en cours.'),
      ]);
    }
    final format = formatDate('d MMM à HH:mm', "MMM d 'at' HH:mm");
    int nb(Gravite g) => alertes.where((a) => a.gravite == g).length;
    final critiques = nb(Gravite.critique);
    final derniere = alertes.map((a) => a.creeLe).reduce((a, b) => a.isAfter(b) ? a : b);
    final affichees = trierAlertes(alertes).where((a) {
      if (_gravite != null && a.gravite != _gravite) return false;
      if (_recherche.isEmpty) return true;
      return '${a.libelleType} ${a.message}'.toLowerCase().contains(_recherche);
    }).toList();

    return ListView(
      padding: EdgeInsets.fromLTRB(marge, 0, marge, 24),
      children: [
        BandeauDesktop(
          image: 'assets/images/tablette.jpg',
          surtitre: 'Alertes de la ferme',
          titre: '${alertes.length} alerte${alertes.length > 1 ? 's' : ''} · $critiques critique${critiques > 1 ? 's' : ''}',
          ligne: 'Dernière mise à jour le ${format.format(derniere)}',
          chiffres: [
            ChiffreCle('$critiques', 'critiques', couleur: couleurV2(context, TonV2.rouge)),
            ChiffreCle('${nb(Gravite.attention)}', 'à surveiller', couleur: couleurV2(context, TonV2.terre)),
            ChiffreCle('${alertes.where((a) => a.type == 'stock_bas').length}', 'stocks bas'),
            ChiffreCle('${alertes.where((a) => a.type == 'pesee_manquee').length}', 'pesées manquées'),
          ],
        ),
        BarreOutils(
          recherche: ChampRecherche(
            indication: 'Lapin, portée ou produit',
            onChanged: (v) => setState(() => _recherche = v.trim().toLowerCase()),
          ),
          onglets: OngletsV2<Gravite?>(
            valeurs: [
              (null, 'Toutes (${alertes.length})'),
              (Gravite.critique, 'Critiques ($critiques)'),
              (Gravite.attention, 'Attention (${nb(Gravite.attention)})'),
              if (nb(Gravite.info) > 0) (Gravite.info, 'Info (${nb(Gravite.info)})'),
            ],
            choisi: _gravite,
            onChoix: (g) => setState(() => _gravite = g),
          ),
        ),
        if (widget.onEffacer != null && affichees.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: () => _effacerTout(context, affichees),
                icon: const Icon(Icons.clear_all),
                label: Text(affichees.length < alertes.length
                    ? 'Effacer les ${affichees.length} alertes affichées'
                    : (alertes.length > 1 ? 'Tout effacer (${alertes.length})' : 'Effacer l\'alerte')),
              ),
            ),
          ),
        if (affichees.isEmpty) CarteVerre(child: Text('Aucune alerte ne correspond.', style: TextStyle(color: context.tons.texteDoux))),
        GrilleAdaptative(children: [
          for (final a in affichees)
            _LigneAlerte(
              alerte: a,
              date: format.format(a.creeLe),
              action: widget.action?.call(a),
              onTap: widget.onTap,
              onEffacer: widget.onEffacer == null ? null : () => widget.onEffacer!([a]),
            ),
        ]),
      ],
    );
  }
}

class _LigneAlerte extends StatelessWidget {
  const _LigneAlerte({required this.alerte, required this.date, this.action, this.onTap, this.onEffacer});

  final Alerte alerte;
  final String date;
  final String? action;
  final ValueChanged<Alerte>? onTap;
  final VoidCallback? onEffacer;

  @override
  Widget build(BuildContext context) {
    final a = alerte;
    final couleur = switch (a.gravite) {
      Gravite.critique => couleurV2(context, TonV2.rouge),
      Gravite.attention => couleurV2(context, TonV2.terre),
      Gravite.info => couleurV2(context, TonV2.bleu),
    };
    final t = context.tons;
    return CarteVerre(
      rayon: 16,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      onTap: action == null || onTap == null ? null : () => onTap!(a),
      child: Row(children: [
        BulleIcone(icone: iconeGravite(a.gravite), taille: 42, couleur: couleur, fond: couleur.withValues(alpha: 0.12)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${libelleGravite(a.gravite)} · ${a.libelleType}',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: couleur)),
            const SizedBox(height: 2),
            Text(a.message, style: TextStyle(fontSize: 14, height: 1.3, color: Theme.of(context).colorScheme.onSurface)),
            const SizedBox(height: 2),
            Text(date, style: TextStyle(fontSize: 12, color: t.texteDiscret)),
          ]),
        ),
        if (action != null) ...[
          const SizedBox(width: 8),
          BoutonAction(libelle: action!, onPressed: onTap == null ? null : () => onTap!(a)),
        ],
        if (onEffacer != null)
          IconButton(
            tooltip: tr('Effacer cette alerte'),
            icon: Icon(Icons.close, size: 20, color: t.texteDiscret),
            onPressed: onEffacer,
          ),
      ]),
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
