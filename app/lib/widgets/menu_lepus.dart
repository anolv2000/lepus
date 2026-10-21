import 'package:flutter/material.dart';

import '../app/menu.dart';

/// Menu principal : panneau fixe sur grand écran, tiroir (☰) sur téléphone.
class MenuLepus extends StatelessWidget {
  const MenuLepus({
    super.key,
    required this.rubriques,
    required this.routeActive,
    required this.onChoix,
    required this.ferme,
    required this.role,
    this.nbAlertes = 0,
    this.fixe = false,
  });

  final List<Rubrique> rubriques;
  final String routeActive;
  final ValueChanged<Rubrique> onChoix;
  final String ferme;
  final String role;
  final int nbAlertes;
  final bool fixe;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final index = rubriques.indexWhere((r) => r.route == routeActive);
    final enfants = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(28, 20, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('LEPUS', style: theme.textTheme.titleLarge?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(ferme, style: theme.textTheme.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
          Text(role, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline)),
        ]),
      ),
    ];
    String? section;
    for (final r in rubriques) {
      if (r.section != section) {
        section = r.section;
        enfants.add(Padding(
          padding: const EdgeInsets.fromLTRB(28, 16, 16, 8),
          child: Text(section.toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.outline, letterSpacing: 1.2)),
        ));
      }
      final alerte = r.route == '/alertes' && nbAlertes > 0;
      enfants.add(NavigationDrawerDestination(
        icon: Badge(isLabelVisible: alerte, label: Text('$nbAlertes'), child: Icon(r.icone, color: r.disponible ? null : theme.colorScheme.outline)),
        label: Text(r.libelle, style: r.disponible ? null : TextStyle(color: theme.colorScheme.outline)),
      ));
    }
    return NavigationDrawer(
      selectedIndex: index < 0 ? null : index,
      onDestinationSelected: (i) => onChoix(rubriques[i]),
      elevation: fixe ? 0 : null,
      backgroundColor: fixe ? theme.colorScheme.surfaceContainerLow : null,
      children: enfants,
    );
  }
}
