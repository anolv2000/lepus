// Nouveau mot de passe : après un mot de passe temporaire donné par la ferme,
// ou en arrivant par le lien « mot de passe oublié ».
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app/session.dart';
import '../data/comptes.dart';
import '../data/regroupement.dart';
import '../i18n/i18n.dart';
import '../widgets/bouton_langue.dart';
import '../widgets/etats.dart';
import '../widgets/lepus_ui.dart';

class MotDePassePage extends ConsumerStatefulWidget {
  const MotDePassePage({super.key});

  @override
  ConsumerState<MotDePassePage> createState() => _MotDePassePageState();
}

class _MotDePassePageState extends ConsumerState<MotDePassePage> {
  final _formulaire = GlobalKey<FormState>();
  final _nouveau = TextEditingController();
  final _confirmation = TextEditingController();
  bool _masque = true;
  bool _enCours = false;

  @override
  void dispose() {
    _nouveau.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _enregistrer() async {
    if (!_formulaire.currentState!.validate()) return;
    setState(() => _enCours = true);
    try {
      await changerMonMotDePasse(ref.read(supabaseProvider), _nouveau.text);
      if (mounted) afficherMessage(context, 'Mot de passe enregistré.');
      // Le routeur quitte cet écran dès que le compte n'a plus à changer de mot de passe
      ref.read(sessionProvider).motDePasseChange();
    } on AuthException catch (e) {
      if (mounted) afficherMessage(context, messageConnexion(e.code, e.message), erreur: true);
    } catch (e) {
      if (mounted) afficherMessage(context, messageLisible(e), erreur: true);
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final temporaire = session.utilisateur?.userMetadata?['mdp_temporaire'] == true;
    final oeil = IconButton(
      tooltip: tr(_masque ? 'Afficher' : 'Masquer'),
      icon: Icon(_masque ? Icons.visibility : Icons.visibility_off),
      onPressed: () => setState(() => _masque = !_masque),
    );
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Row(children: [LogoLepus(), Spacer(), BoutonLangue()]),
                const SizedBox(height: 28),
                CarteVerre(
                  padding: const EdgeInsets.all(22),
                  child: Form(
                    key: _formulaire,
                    child: AutofillGroup(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text('Nouveau mot de passe', style: Theme.of(context).textTheme.titleLarge),
                        const SizedBox(height: 8),
                        Text(
                          temporaire
                              ? 'Vous vous êtes connecté avec un mot de passe temporaire. Choisissez votre propre mot de passe pour continuer.'
                              : 'Choisissez un nouveau mot de passe pour votre compte.',
                          style: TextStyle(color: Theme.of(context).colorScheme.outline),
                        ),
                        if (session.utilisateur?.email != null) ...[
                          const SizedBox(height: 6),
                          Text(session.utilisateur!.email!, style: const TextStyle(fontWeight: FontWeight.w600)),
                        ],
                        const SizedBox(height: 18),
                        TextFormField(
                          controller: _nouveau,
                          obscureText: _masque,
                          autofillHints: const [AutofillHints.newPassword],
                          textInputAction: TextInputAction.next,
                          decoration: InputDecoration(
                            labelText: 'Nouveau mot de passe',
                            helperText: '8 caractères minimum',
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: oeil,
                          ),
                          validator: (v) => (v == null || v.length < 8) ? tr('8 caractères minimum') : null,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _confirmation,
                          obscureText: _masque,
                          autofillHints: const [AutofillHints.newPassword],
                          onFieldSubmitted: (_) => _enCours ? null : _enregistrer(),
                          decoration: const InputDecoration(
                            labelText: 'Confirmer le mot de passe',
                            prefixIcon: Icon(Icons.lock_outline),
                          ),
                          validator: (v) => v != _nouveau.text ? tr('Les deux mots de passe sont différents') : null,
                        ),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: _enCours ? null : _enregistrer,
                          child: _enCours
                              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Text('Enregistrer le mot de passe'),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _enCours ? null : () => session.deconnecter(),
                          child: const Text('Se déconnecter'),
                        ),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
