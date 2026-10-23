// Bouton rond « EN » / « FR » : passe l'application dans l'autre langue.
// Sur les écrans de connexion et d'inscription, à côté du bouton sombre / clair.
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/langue.dart';
import '../app/theme.dart';
import '../data/regroupement.dart';
import '../i18n/i18n.dart';
import 'etats.dart';
import 'lepus_ui.dart';

class BoutonLangue extends ConsumerWidget {
  const BoutonLangue({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final langue = ref.watch(langueProvider);
    final autre = langue == Langue.fr ? Langue.en : Langue.fr;
    final t = context.tons;
    final sombre = context.estSombre;
    // Infobulle écrite dans la langue proposée, pour qui ne lit pas la langue en cours.
    return Tooltip(
      message: autre == Langue.en ? 'Switch to English' : 'Passer en français',
      child: Container(
        decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: ombreCarte(context, flou: 16, y: 6)),
        child: Material(
          color: sombre ? t.verre : Colors.white,
          shape: CircleBorder(side: BorderSide(color: sombre ? t.bordure : Colors.transparent)),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => ref.read(langueProvider.notifier).choisir(autre),
            child: SizedBox(
              width: 44,
              height: 44,
              child: Center(
                child: Text(
                  autre.court,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                    color: sombre ? Theme.of(context).colorScheme.onSurface : vertLepus2,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Choix de la langue (feuille du bas), depuis le menu du compte.
Future<void> choisirLangue(BuildContext context, WidgetRef ref) async {
  final actuelle = ref.read(langueProvider);
  final choix = await showModalBottomSheet<Langue>(
    context: context,
    useRootNavigator: true, // au-dessus de la barre du bas
    builder: (feuille) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Text('Langue', style: Theme.of(feuille).textTheme.titleLarge),
          ),
          for (final l in Langue.values)
            ListTile(
              leading: const Icon(Icons.translate),
              title: Text(l.libelle),
              trailing: l == actuelle ? Icon(Icons.check, color: feuille.tons.accent) : null,
              onTap: () => Navigator.of(feuille).pop(l),
            ),
        ]),
      ),
    ),
  );
  if (choix == null || choix == actuelle) return;
  try {
    await ref.read(langueProvider.notifier).choisir(choix);
  } catch (e) {
    if (context.mounted) afficherMessage(context, 'Langue appliquée, mais non enregistrée dans votre compte : ${messageLisible(e)}');
  }
}
