// Mot de passe oublié : demande du lien par e-mail (écran de connexion) et
// mot de passe temporaire donné par le propriétaire ou l'administrateur (Personnel).
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app/session.dart';
import '../data/comptes.dart';
import '../data/personnel_paie.dart';
import '../data/regroupement.dart';
import '../i18n/i18n.dart';
import 'etats.dart';

/// « Mot de passe oublié ? » : envoie le lien de réinitialisation à l'adresse saisie.
Future<void> demanderLienMotDePasse(BuildContext context, WidgetRef ref, {String email = ''}) async {
  final champ = TextEditingController(text: email.trim());
  final envoye = await showDialog<String>(
    context: context,
    builder: (dialogue) {
      var enCours = false;
      return StatefulBuilder(
        builder: (dialogue, setState) {
          Future<void> envoyer() async {
            final adresse = champ.text.trim();
            if (!adresse.contains('@')) {
              afficherMessage(dialogue, 'Adresse e-mail invalide', erreur: true);
              return;
            }
            setState(() => enCours = true);
            try {
              await envoyerLienMotDePasse(ref.read(supabaseProvider),
                  email: adresse, retour: adresseRetourMotDePasse(Uri.base, web: kIsWeb));
              if (dialogue.mounted) Navigator.pop(dialogue, adresse);
            } on AuthException catch (e) {
              if (dialogue.mounted) afficherMessage(dialogue, messageConnexion(e.code, e.message), erreur: true);
            } catch (e) {
              if (dialogue.mounted) afficherMessage(dialogue, messageConnexion(null, e.toString()), erreur: true);
            } finally {
              if (dialogue.mounted) setState(() => enCours = false);
            }
          }

          return AlertDialog(
            title: const Text('Mot de passe oublié'),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Indiquez l\'e-mail de votre compte : vous recevrez un lien pour choisir un nouveau mot de passe.'),
              const SizedBox(height: 14),
              TextField(
                controller: champ,
                autofocus: champ.text.isEmpty,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                onSubmitted: (_) {
                  if (!enCours) envoyer();
                },
                decoration: const InputDecoration(labelText: 'E-mail', prefixIcon: Icon(Icons.mail_outline)),
              ),
            ]),
            actions: [
              TextButton(onPressed: enCours ? null : () => Navigator.pop(dialogue), child: const Text('Annuler')),
              FilledButton(
                onPressed: enCours ? null : envoyer,
                child: enCours
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Envoyer le lien'),
              ),
            ],
          );
        },
      );
    },
  );
  champ.dispose();
  if (envoye == null || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (dialogue) => AlertDialog(
      title: const Text('Vérifiez vos e-mails'),
      content: Text(
        'Si un compte LEPUS existe pour $envoye, un e-mail vient de partir avec un lien valable 1 heure. '
        'Ouvrez-le sur cet appareil, dans ce navigateur.\n\n'
        'Pas d\'e-mail après quelques minutes (pensez aux spams) ? Demandez au propriétaire de votre ferme '
        'de vous donner un mot de passe temporaire.',
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(dialogue), child: const Text('Compris'))],
    ),
  );
}

/// Personnel › compte d'un membre : un mot de passe temporaire, à lui donner de vive voix.
Future<void> donnerMotDePasseTemporaire(BuildContext context, WidgetRef ref, {required String fermeId, required Membre membre}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogue) => AlertDialog(
      title: Text('Nouveau mot de passe pour ${membre.nomComplet} ?'),
      content: const Text(
        'Son mot de passe actuel ne marchera plus et ses appareils seront déconnectés. '
        'LEPUS crée un mot de passe temporaire que vous lui donnez ; à sa prochaine connexion, '
        'il choisira le sien.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogue, false), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(dialogue, true), child: const Text('Créer le mot de passe')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final motDePasse = motDePasseTemporaire();
  try {
    await reinitialiserMotDePasse(ref.read(supabaseProvider), fermeId: fermeId, profilId: membre.profilId, motDePasse: motDePasse);
  } catch (e) {
    if (context.mounted) afficherMessage(context, messageLisible(e), erreur: true);
    return;
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogue) => AlertDialog(
      title: const Text('Mot de passe temporaire'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('À donner à ${membre.nomComplet}, avec son e-mail${membre.email == null ? '' : ' (${membre.email})'} :'),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
            child: SelectableText(motDePasse,
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: 2, fontFamily: 'monospace')),
          ),
          IconButton(
            tooltip: tr('Copier'),
            icon: const Icon(Icons.copy),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: motDePasse));
              if (dialogue.mounted) afficherMessage(dialogue, 'Mot de passe copié.');
            },
          ),
        ]),
        const SizedBox(height: 10),
        const Text('Il ne sera plus affiché après la fermeture de cette fenêtre.'),
      ]),
      actions: [FilledButton(onPressed: () => Navigator.pop(dialogue), child: const Text('C\'est noté'))],
    ),
  );
}
