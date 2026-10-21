import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app/session.dart';
import '../data/depots.dart';
import '../data/regroupement.dart';
import '../widgets/etats.dart';

class InscriptionPage extends ConsumerStatefulWidget {
  const InscriptionPage({super.key});

  @override
  ConsumerState<InscriptionPage> createState() => _InscriptionPageState();
}

class _InscriptionPageState extends ConsumerState<InscriptionPage> {
  final _formulaire = GlobalKey<FormState>();
  final _prenom = TextEditingController();
  final _nom = TextEditingController();
  final _email = TextEditingController();
  final _motDePasse = TextEditingController();
  bool _enCours = false;

  @override
  void dispose() {
    for (final c in [_prenom, _nom, _email, _motDePasse]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _creerCompte() async {
    if (!_formulaire.currentState!.validate()) return;
    setState(() => _enCours = true);
    try {
      final reponse = await ref.read(supabaseProvider).auth.signUp(
        email: _email.text.trim(),
        password: _motDePasse.text,
        data: {'prenom': _prenom.text.trim(), 'nom': _nom.text.trim()},
      );
      ref.invalidate(mesFermesProvider);
      ref.invalidate(tachesProvider);
      ref.invalidate(alertesProvider);
      if (!mounted) return;
      if (reponse.session == null) {
        afficherMessage(context, 'Compte créé : confirmez votre adresse avec le lien reçu par e-mail, puis connectez-vous.');
        context.go('/connexion');
      }
      // Sinon : connecté, le routeur redirige vers le choix de la ferme
    } on AuthException catch (e) {
      if (mounted) afficherMessage(context, messageConnexion(e.code, e.message), erreur: true);
    } catch (e) {
      if (mounted) afficherMessage(context, messageConnexion(null, e.toString()), erreur: true);
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String? requis(String? v) => (v == null || v.trim().isEmpty) ? 'Champ obligatoire' : null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Créer un compte'),
        leading: IconButton(
          tooltip: 'Retour',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/connexion'),
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Form(
              key: _formulaire,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TextFormField(
                  controller: _prenom,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Prénom'),
                  validator: requis,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nom,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Nom'),
                  validator: requis,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'E-mail'),
                  validator: (v) => (v == null || !v.contains('@')) ? 'Adresse e-mail invalide' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _motDePasse,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Mot de passe', helperText: '8 caractères minimum'),
                  validator: (v) => (v == null || v.length < 8) ? '8 caractères minimum' : null,
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _enCours ? null : _creerCompte,
                  child: _enCours
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Créer mon compte'),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
