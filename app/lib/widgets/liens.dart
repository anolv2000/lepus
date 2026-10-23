// Ouverture d'un lien de téléchargement (export CSV, bulletin PDF).
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../i18n/i18n.dart';

/// Ouvre le lien dans le navigateur ; s'il ne peut pas l'être, propose de le copier.
Future<void> ouvrirLien(BuildContext context, String url, {required String titre}) async {
  var ouvert = false;
  try {
    ouvert = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    ouvert = false;
  }
  if (ouvert || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(titre),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Lien de téléchargement (valable 1 heure) : copiez-le dans le navigateur.'),
        const SizedBox(height: 12),
        SelectableText(url, style: const TextStyle(fontSize: 12)),
      ]),
      actions: [
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: url));
            if (context.mounted) Navigator.pop(context);
          },
          child: const Text('Copier le lien'),
        ),
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer')),
      ],
    ),
  );
}
