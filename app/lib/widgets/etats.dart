import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../data/regroupement.dart';
import '../i18n/i18n.dart';

/// Écran vide, avec une icône et une phrase.
class EtatVide extends StatelessWidget {
  const EtatVide({super.key, required this.icone, required this.message});

  final IconData icone;
  final String message;

  @override
  Widget build(BuildContext context) {
    final couleur = Theme.of(context).colorScheme.outline;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icone, size: 56, color: couleur),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center, style: TextStyle(color: couleur)),
        ]),
      ),
    );
  }
}

/// Erreur lisible + bouton « Réessayer ».
class EtatErreur extends StatelessWidget {
  const EtatErreur({super.key, required this.erreur, required this.reessayer});

  final Object erreur;
  final VoidCallback reessayer;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.cloud_off, size: 56, color: Theme.of(context).colorScheme.error),
          const SizedBox(height: 12),
          Text(messageLisible(erreur), textAlign: TextAlign.center),
          const SizedBox(height: 16),
          OutlinedButton.icon(onPressed: reessayer, icon: const Icon(Icons.refresh), label: const Text('Réessayer')),
        ]),
      ),
    );
  }
}

void afficherMessage(BuildContext context, String message, {bool erreur = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(message),
    backgroundColor: erreur ? Theme.of(context).colorScheme.error : null,
  ));
}
