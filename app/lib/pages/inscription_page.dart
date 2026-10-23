// « Créer un compte » : le personnel rejoint sa ferme (liste + code + rôle, demande à valider),
// ou le propriétaire crée sa ferme (assistant de démarrage après la connexion).
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app/apparence.dart';
import '../app/session.dart';
import '../app/theme.dart';
import '../data/comptes.dart';
import '../data/modeles.dart';
import '../data/regroupement.dart';
import '../widgets/choix_ferme.dart';
import '../widgets/etats.dart';
import '../widgets/lepus_ui.dart';
import '../widgets/logo_ferme.dart';
import '../widgets/panneau_inscription.dart';
import '../i18n/i18n.dart';
import '../widgets/bouton_langue.dart';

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
  final _nomFerme = TextEditingController();
  final _localiteFerme = TextEditingController();
  LogoChoisi? _logo;
  _Choix _choix = _Choix.rejoindre;
  FermeInscription? _ferme;
  String? _role;
  String? _erreurCode;
  bool _enCours = false;

  @override
  void dispose() {
    for (final c in [_prenom, _nom, _telephone, _email, _motDePasse, _code, _message, _nomFerme, _localiteFerme]) {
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
      // Logo : déposé par l'assistant de création, une fois la ferme créée
      if (!rejoindre) logoEnAttente = _logo;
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
          if (!rejoindre)
            'creation': {
              'nom_ferme': _nomFerme.text.trim(),
              if (_localiteFerme.text.trim().isNotEmpty) 'localite': _localiteFerme.text.trim(),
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
                : 'Compte créé : confirmez votre adresse avec le lien reçu par e-mail, puis connectez-vous pour terminer '
                    'la création de « ${_nomFerme.text.trim()} ».');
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
    final rejoindre = _choix == _Choix.rejoindre;
    final formulaire = _formulaireComplet(context, rejoindre);
    return Scaffold(
      body: LayoutBuilder(builder: (context, c) {
        // Maquette « Desktop — Créer un compte » : photo à gauche (46 %), formulaire à droite (54 %)
        if (c.maxWidth >= 1000) {
          return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              flex: 46,
              child: Padding(padding: const EdgeInsets.fromLTRB(24, 24, 0, 24), child: PanneauInscription(rejoindre: rejoindre)),
            ),
            Expanded(
              flex: 54,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(48, 34, 48, 56),
                child: Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 600), child: formulaire)),
              ),
            ),
          ]);
        }
        // Téléphone et tablette : la photo devient un bandeau au-dessus du formulaire
        final marge = c.maxWidth < 600 ? 16.0 : 32.0;
        return SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(marge, 12, marge, 40),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: formulaire,
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _formulaireComplet(BuildContext context, bool rejoindre) {
    String? requis(String? v) => (v == null || v.trim().isEmpty) ? tr('Champ obligatoire') : null;
    final t = context.tons;
    final large = MediaQuery.sizeOf(context).width >= 1000;
    final sombre = context.estSombre;
    return Form(
      key: _formulaire,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // ← Créer un compte · bouton clair / sombre
        Row(children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => context.go('/connexion'),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.arrow_back, size: 22),
                    SizedBox(width: 12),
                    Text('Créer un compte', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500)),
                  ]),
                ),
              ),
            ),
          ),
          const BoutonLangue(),
          const SizedBox(width: 10),
          BoutonRond(
            icone: sombre ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            tooltip: tr(sombre ? 'Passer en clair' : 'Passer en sombre'),
            onPressed: () => ref.read(apparenceProvider.notifier).choisir(sombre ? Apparence.clair : Apparence.sombre),
          ),
        ]),
        const SizedBox(height: 12),
        if (!large) ...[
          SizedBox(height: 210, child: PanneauInscription(rejoindre: rejoindre, compact: true)),
          const SizedBox(height: 16),
        ],
        OngletsV2<_Choix>(
          pleineLargeur: true,
          valeurs: const [(_Choix.rejoindre, 'Je rejoins une ferme'), (_Choix.creer, 'Je crée ma ferme')],
          choisi: _choix,
          onChoix: (c) => setState(() => _choix = c),
        ),
        const SizedBox(height: 16),
        _Encart(
          icone: rejoindre ? Icons.group_add_outlined : Icons.home_work_outlined,
          texte: rejoindre
              ? 'Choisissez votre ferme, saisissez le code donné par le propriétaire et votre rôle. '
                  'Le propriétaire accepte votre demande, puis vous accédez à la ferme.'
              : 'Indiquez votre ferme et son logo. Après la création du compte, un assistant vous guide : bâtiments et cages, '
                  'couleurs de boucle. La ferme s\'ouvre dès sa validation par l\'équipe LEPUS.',
        ),
        const _Titre('Vous'),
        Row(children: [
          Expanded(
            child: TextFormField(
              controller: _prenom,
              textCapitalization: TextCapitalization.words,
              autofillHints: const [AutofillHints.givenName],
              decoration: const InputDecoration(labelText: 'Prénom'),
              validator: requis,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: TextFormField(
              controller: _nom,
              textCapitalization: TextCapitalization.words,
              autofillHints: const [AutofillHints.familyName],
              decoration: const InputDecoration(labelText: 'Nom'),
              validator: requis,
            ),
          ),
        ]),
        const SizedBox(height: 16),
        TextFormField(
          controller: _telephone,
          keyboardType: TextInputType.phone,
          autofillHints: const [AutofillHints.telephoneNumber],
          decoration: const InputDecoration(labelText: 'Téléphone (facultatif)', hintText: '+229 …'),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          decoration: const InputDecoration(labelText: 'E-mail'),
          validator: (v) => (v == null || !v.contains('@')) ? tr('Adresse e-mail invalide') : null,
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _motDePasse,
          obscureText: true,
          autofillHints: const [AutofillHints.newPassword],
          decoration: const InputDecoration(labelText: 'Mot de passe', helperText: '8 caractères minimum'),
          validator: (v) => (v == null || v.length < 8) ? tr('8 caractères minimum') : null,
        ),
        const _Titre('Votre ferme'),
        _Etapes(etapes: rejoindre ? const ['1. Vous', '2. Votre ferme', '3. Validation'] : const ['1. Vous', '2. Votre ferme', '3. Assistant']),
        const SizedBox(height: 16),
        if (!rejoindre) ...[
          TextFormField(
            controller: _nomFerme,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Nom de la ferme', hintText: 'ex. Ferme Bénin Lapin'),
            onChanged: (_) => setState(() {}),
            validator: (v) => !rejoindre && (v == null || v.trim().isEmpty) ? tr('Le nom de la ferme est obligatoire') : null,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _localiteFerme,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Localité', hintText: 'ex. Tori-Bossito'),
          ),
          const SizedBox(height: 16),
          CarteVerre(
            rayon: 18,
            padding: const EdgeInsets.all(14),
            child: ChoixLogo(nomFerme: _nomFerme.text.trim(), logo: _logo, onChoix: (l) => setState(() => _logo = l)),
          ),
        ],
        if (rejoindre) ...[
          ChoixFermeInscription(
            ferme: _ferme,
            onChoix: (f) => setState(() => _ferme = f),
          ),
          const SizedBox(height: 16),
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
                ? tr('Le code compte 6 caractères')
                : null,
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _role,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Votre rôle',
              helperText: _role == null ? 'Le propriétaire pourra le corriger' : aidesRoles[_role],
            ),
            items: [for (final r in rolesDemandables) DropdownMenuItem(value: r, child: Text(libellesRoles[r] ?? r))],
            onChanged: (r) => setState(() => _role = r),
            validator: (r) => rejoindre && r == null ? tr('Choisissez votre rôle') : null,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _message,
            minLines: 3,
            maxLines: 5,
            maxLength: 300,
            decoration: const InputDecoration(labelText: 'Message au propriétaire (facultatif)', alignLabelWithHint: true),
          ),
        ],
        const SizedBox(height: 20),
        _BoutonVerre(
          libelle: rejoindre ? 'Envoyer la demande' : 'Créer mon compte',
          enCours: _enCours,
          onPressed: _enCours ? null : _creerCompte,
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: () => context.go('/connexion'),
            child: Text('J\'ai déjà un compte : me connecter',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: t.accent)),
          ),
        ),
      ]),
    );
  }
}

class _Titre extends StatelessWidget {
  const _Titre(this.texte);
  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 26, 2, 14),
        child: Text(texte, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: context.tons.accent)),
      );
}

/// Encart d'explication (fond vert pâle, icône à gauche).
class _Encart extends StatelessWidget {
  const _Encart({required this.icone, required this.texte});
  final IconData icone;
  final String texte;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final couleur = context.estSombre ? t.accent : const Color(0xFF1F4A38);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: context.estSombre ? t.accentFond : const Color(0x1A2B5E48),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icone, size: 22, color: couleur)),
        const SizedBox(width: 14),
        Expanded(child: Text(texte, style: TextStyle(fontSize: 15, height: 1.5, color: couleur))),
      ]),
    );
  }
}

/// Trois traits d'étapes : les deux premières faites, la troisième à venir.
class _Etapes extends StatelessWidget {
  const _Etapes({required this.etapes});
  final List<String> etapes;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return Row(children: [
      for (var i = 0; i < etapes.length; i++) ...[
        if (i > 0) const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              height: 5,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3),
                color: i < 2 ? t.accent : t.bordure,
              ),
            ),
            const SizedBox(height: 8),
            Text(etapes[i],
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: i == 1 ? FontWeight.w600 : FontWeight.w400,
                  color: i < 2 ? t.accent : t.texteDiscret,
                )),
          ]),
        ),
      ],
    ]);
  }
}

/// Bouton principal « verre » de la maquette : vert translucide, bord blanc, halo.
class _BoutonVerre extends StatelessWidget {
  const _BoutonVerre({required this.libelle, required this.onPressed, this.enCours = false});
  final String libelle;
  final VoidCallback? onPressed;
  final bool enCours;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final sombre = context.estSombre;
    final texte = sombre ? t.accent : const Color(0xFF1F4A38);
    return Semantics(
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(16),
          child: Ink(
            height: 56,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: sombre ? t.accentFond : const Color(0x332B5E48),
              border: Border.all(color: sombre ? t.accent : const Color(0xF2FFFFFF)),
              boxShadow: sombre
                  ? null
                  : const [
                      BoxShadow(color: Color(0x592B5E48), blurRadius: 12),
                      BoxShadow(color: Color(0x332B5E48), blurRadius: 28),
                    ],
            ),
            child: Center(
              child: enCours
                  ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: texte))
                  : Text(libelle, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: texte)),
            ),
          ),
        ),
      ),
    );
  }
}
