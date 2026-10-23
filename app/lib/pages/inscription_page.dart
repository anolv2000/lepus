// « Créer un compte » : le personnel rejoint sa ferme (liste + code + rôle, demande à valider),
// ou le propriétaire crée sa ferme (assistant de démarrage après la connexion).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/comptes.dart';
import '../data/modeles.dart';
import '../data/regroupement.dart';
import '../widgets/choix_ferme.dart';
import '../widgets/etats.dart';
import '../widgets/lepus_ui.dart';

enum _Choix { rejoindre, creer }

class InscriptionPage extends ConsumerStatefulWidget {
  const InscriptionPage({super.key});

  @override
  ConsumerState<InscriptionPage> createState() => _InscriptionPageState();
}

class _InscriptionPageState extends ConsumerState<InscriptionPage> {
  final _formulaire = GlobalKey<FormState>();
  final _prenom = TextEditingController();
  final _nom = TextEditingController();
  final _telephone = TextEditingController();
  final _email = TextEditingController();
  final _motDePasse = TextEditingController();
  final _code = TextEditingController();
  final _message = TextEditingController();
  _Choix _choix = _Choix.rejoindre;
  FermeInscription? _ferme;
  String? _role;
  String? _erreurCode;
  bool _enCours = false;

  @override
  void dispose() {
    for (final c in [_prenom, _nom, _telephone, _email, _motDePasse, _code, _message]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _creerCompte() async {
    setState(() => _erreurCode = null);
    if (!_formulaire.currentState!.validate()) return;
    final client = ref.read(supabaseProvider);
    setState(() => _enCours = true);
    try {
      final rejoindre = _choix == _Choix.rejoindre;
      if (rejoindre && !await verifierCodeFerme(client, fermeId: _ferme!.id, code: _code.text)) {
        setState(() => _erreurCode = 'Code incorrect : demandez-le au propriétaire de la ferme');
        return;
      }
      final reponse = await client.auth.signUp(
        email: _email.text.trim(),
        password: _motDePasse.text,
        data: {
          'prenom': _prenom.text.trim(),
          'nom': _nom.text.trim(),
          if (_telephone.text.trim().isNotEmpty) 'telephone': _telephone.text.trim(),
          'intention': rejoindre ? 'rejoindre' : 'creer',
          if (rejoindre)
            'adhesion': {
              'ferme_id': _ferme!.id,
              'code': _code.text.trim(),
              'role': _role,
              if (_message.text.trim().isNotEmpty) 'message': _message.text.trim(),
            },
        },
      );
      rafraichirCompte(ref);
      if (!mounted) return;
      if (reponse.session == null) {
        afficherMessage(
            context,
            rejoindre
                ? 'Compte créé et demande envoyée à ${_ferme!.nom}. Confirmez votre adresse avec le lien reçu par e-mail, puis connectez-vous.'
                : 'Compte créé : confirmez votre adresse avec le lien reçu par e-mail, puis connectez-vous pour créer votre ferme.');
        context.go('/connexion');
      }
      // Sinon : connecté, le routeur ouvre « Mes fermes » (demande en attente, ou assistant de création)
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
    String? requis(String? v) => (v == null || v.trim().isEmpty) ? 'Champ obligatoire' : null;
    final t = context.tons;
    final rejoindre = _choix == _Choix.rejoindre;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Créer un compte'),
        leading: IconButton(tooltip: 'Retour', icon: const Icon(Icons.arrow_back), onPressed: () => context.go('/connexion')),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Form(
              key: _formulaire,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                OngletsV2<_Choix>(
                  pleineLargeur: true,
                  valeurs: const [(_Choix.rejoindre, 'Je rejoins une ferme'), (_Choix.creer, 'Je crée ma ferme')],
                  choisi: _choix,
                  onChoix: (c) => setState(() => _choix = c),
                ),
                const SizedBox(height: 12),
                BandeauInfo(
                  couleur: t.accent,
                  icone: rejoindre ? Icons.group_add_outlined : Icons.agriculture,
                  texte: rejoindre
                      ? 'Choisissez votre ferme, saisissez le code donné par le propriétaire et votre rôle. '
                          'Le propriétaire accepte votre demande, puis vous accédez à la ferme.'
                      : 'Après la création du compte, un assistant vous guide : ferme, bâtiments et cages, '
                          'couleurs de boucle. La ferme s\'ouvre dès sa validation par l\'équipe LEPUS.',
                ),
                const _Titre('Vous'),
                Row(children: [
                  Expanded(
                    child: TextFormField(
                      controller: _prenom,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: 'Prénom'),
                      validator: requis,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _nom,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: 'Nom'),
                      validator: requis,
                    ),
                  ),
                ]),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _telephone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Téléphone (facultatif)', hintText: '+229 …'),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  decoration: const InputDecoration(labelText: 'E-mail'),
                  validator: (v) => (v == null || !v.contains('@')) ? 'Adresse e-mail invalide' : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _motDePasse,
                  obscureText: true,
                  autofillHints: const [AutofillHints.newPassword],
                  decoration: const InputDecoration(labelText: 'Mot de passe', helperText: '8 caractères minimum'),
                  validator: (v) => (v == null || v.length < 8) ? '8 caractères minimum' : null,
                ),
                if (rejoindre) ...[
                  const _Titre('Votre ferme'),
                  ChoixFermeInscription(
                    ferme: _ferme,
                    onChoix: (f) => setState(() => _ferme = f),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _code,
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: [LengthLimitingTextInputFormatter(9)],
                    decoration: InputDecoration(
                      labelText: 'Code de la ferme',
                      helperText: '6 caractères, donnés par le propriétaire (Paramètres › Ferme)',
                      errorText: _erreurCode,
                    ),
                    validator: (v) => rejoindre && (v == null || v.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').length != 6)
                        ? 'Le code compte 6 caractères'
                        : null,
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: _role,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: 'Votre rôle',
                      helperText: _role == null ? 'Le propriétaire pourra le corriger' : aidesRoles[_role],
                    ),
                    items: [for (final r in rolesDemandables) DropdownMenuItem(value: r, child: Text(libellesRoles[r] ?? r))],
                    onChanged: (r) => setState(() => _role = r),
                    validator: (r) => rejoindre && r == null ? 'Choisissez votre rôle' : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _message,
                    maxLines: 2,
                    maxLength: 300,
                    decoration: const InputDecoration(labelText: 'Message au propriétaire (facultatif)'),
                  ),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: _enCours ? null : _creerCompte,
                  child: _enCours
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(rejoindre ? 'Créer mon compte et envoyer la demande' : 'Créer mon compte'),
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () => context.go('/connexion'),
                  child: Text('J\'ai déjà un compte : me connecter', style: TextStyle(color: t.accent)),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Titre extends StatelessWidget {
  const _Titre(this.texte);
  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 22, 2, 10),
        child: Text(texte, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: context.tons.accent)),
      );
}
