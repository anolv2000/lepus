import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../app/menu.dart';
import '../i18n/i18n.dart';

/// Rubrique pas encore construite : ce qu'elle contiendra et quand.
class BientotPage extends StatelessWidget {
  const BientotPage({super.key, required this.rubrique});

  final Rubrique rubrique;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(rubrique.icone, size: 56, color: theme.colorScheme.primary),
            const SizedBox(height: 12),
            Text(rubrique.libelle, style: theme.textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text('En construction : arrive à l\'étape ${rubrique.etape} de l\'application.',
                textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.outline)),
            const SizedBox(height: 20),
            for (final c in rubrique.contenu)
              ListTile(dense: true, leading: const Icon(Icons.check_circle_outline), title: Text(c)),
          ]),
        ),
      ),
    );
  }
}
