import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/depots.dart';
import '../data/regroupement.dart';
import '../widgets/etats.dart';
import '../widgets/lepus_ui.dart';

class ConnexionPage extends ConsumerStatefulWidget {
  const ConnexionPage({super.key});

  @override
  ConsumerState<ConnexionPage> createState() => _ConnexionPageState();
}

class _ConnexionPageState extends ConsumerState<ConnexionPage> {
  final _formulaire = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _motDePasse = TextEditingController();
  bool _enCours = false;
  bool _masque = true;

  @override
  void dispose() {
    _email.dispose();
    _motDePasse.dispose();
    super.dispose();
  }

  Future<void> _seConnecter() async {
    if (!_formulaire.currentState!.validate()) return;
    setState(() => _enCours = true);
    try {
      await ref.read(supabaseProvider).auth.signInWithPassword(
            email: _email.text.trim(),
            password: _motDePasse.text,
          );
      // Données d'un éventuel utilisateur précédent : relues pour ce compte
      ref.invalidate(mesFermesProvider);
      ref.invalidate(tachesProvider);
      ref.invalidate(alertesProvider);
      // Le routeur redirige vers le choix de la ferme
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
    final t = context.tons;
    final f = t.fond;
    final sombre = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: Stack(children: [
        Positioned.fill(
          child: ExcludeSemantics(
            child: Image.asset(
              'assets/images/accueil.jpg',
              fit: BoxFit.cover,
              alignment: const Alignment(-0.2, -0.6),
              errorBuilder: (context, erreur, pile) => const SizedBox.shrink(),
            ),
          ),
        ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  f.withValues(alpha: sombre ? 0.45 : 0.6),
                  f.withValues(alpha: sombre ? 0 : 0.15),
                  f.withValues(alpha: sombre ? 0 : 0.2),
                  f.withValues(alpha: 0.85),
                  f,
                ],
                stops: const [0, 0.18, 0.36, 0.58, 0.8],
              ),
            ),
          ),
        ),
        SafeArea(
          child: LayoutBuilder(
            builder: (context, contraintes) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: contraintes.maxHeight - 56),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Form(
                      key: _formulaire,
                      child: AutofillGroup(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                    const Align(alignment: Alignment.centerLeft, child: LogoLepus(taille: 56)),
                    const SizedBox(height: 14),
                    Text('Toute votre ferme cunicole, dans votre poche.',
                        style: TextStyle(fontSize: 20, height: 1.35, fontWeight: FontWeight.w300, color: t.texteDoux)),
                    const SizedBox(height: 28),
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: 'E-mail', prefixIcon: Icon(Icons.mail_outline)),
                      validator: (v) => (v == null || !v.contains('@')) ? 'Adresse e-mail invalide' : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _motDePasse,
                      obscureText: _masque,
                      autofillHints: const [AutofillHints.password],
                      onFieldSubmitted: (_) => _seConnecter(),
                      decoration: InputDecoration(
                        labelText: 'Mot de passe',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          tooltip: _masque ? 'Afficher' : 'Masquer',
                          icon: Icon(_masque ? Icons.visibility : Icons.visibility_off),
                          onPressed: () => setState(() => _masque = !_masque),
                        ),
                      ),
                      validator: (v) => (v == null || v.isEmpty) ? 'Mot de passe requis' : null,
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _enCours ? null : _seConnecter,
                      child: _enCours
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('Se connecter'),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _enCours ? null : () => context.go('/inscription'),
                      child: const Text('Créer un compte'),
                    ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
