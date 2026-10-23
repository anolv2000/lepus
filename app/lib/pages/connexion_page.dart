import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app/apparence.dart';
import '../app/session.dart';
import '../app/theme.dart';
import '../data/comptes.dart';
import '../data/depots.dart';
import '../data/regroupement.dart';
import '../widgets/etats.dart';
import '../widgets/lepus_ui.dart';
import '../i18n/i18n.dart';
import '../widgets/bouton_langue.dart';
import '../widgets/mot_de_passe.dart';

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
    _focusEmail.dispose();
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
      ref.invalidate(monCompteProvider);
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

  final _focusEmail = FocusNode();

  /// Bouton sombre / clair, présent sur l'écran de connexion de chaque format.
  /// Le choix est enregistré dans le compte dès la connexion.
  Widget _boutonTheme() {
    final sombre = context.estSombre;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      const BoutonLangue(),
      const SizedBox(width: 10),
      BoutonRond(
        icone: sombre ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
        tooltip: tr(sombre ? 'Passer en clair' : 'Passer en sombre'),
        onPressed: () => ref.read(apparenceProvider.notifier).choisir(sombre ? Apparence.clair : Apparence.sombre),
      ),
    ]);
  }

  /// « Se connecter » du bandeau : place le curseur dans l'e-mail.
  void _allerAuFormulaire() => _focusEmail.requestFocus();

  @override
  Widget build(BuildContext context) => switch (context.format) {
        FormatEcran.telephone => _telephone(context),
        FormatEcran.tablette => _tablette(context),
        FormatEcran.laptop => _laptop(context),
        FormatEcran.desktop => _desktop(context),
      };

  // ---------------------------------------------------------------------
  // Maquettes « Bienvenue » (v2) : téléphone, tablette, laptop, desktop.
  // En sombre, mêmes écrans avec les tons noir et or.
  // ---------------------------------------------------------------------

  Color get _vert => context.estSombre ? context.tons.heros : vertLepus2;

  Widget _titre(double taille, {String debut = 'Gérez votre ferme\n', String fin = 'en toute sérénité'}) => Text.rich(
        TextSpan(children: [
          TextSpan(text: debut),
          TextSpan(text: fin, style: TextStyle(color: context.tons.accent)),
        ]),
        style: TextStyle(fontSize: taille, height: 1.06, fontWeight: FontWeight.w600, letterSpacing: -taille * 0.02),
      );

  static const _texteAccroche =
      'Reproducteurs, portées, santé, stock, ventes et paie : tout votre élevage cunicole au même endroit, '
      'sur le terrain comme au bureau.';

  /// Les points forts (téléphone : liste ; tablette, desktop : bande).
  static const _atouts = <(IconData, String, String)>[
    (Icons.favorite_border, 'Reproduction', 'De la saillie au sevrage'),
    (Icons.notifications_none, 'Alertes', 'Palpations, sevrages et ruptures'),
    (Icons.medical_services_outlined, 'Santé et stock', 'Soins, aliments, seuils'),
    (Icons.receipt_long_outlined, 'Gestion', 'Ventes, dépenses et paie en FCFA'),
  ];

  /// Champs et boutons du formulaire.
  List<Widget> _champs() => [
        TextFormField(
          controller: _email,
          focusNode: _focusEmail,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'E-mail', prefixIcon: Icon(Icons.mail_outline)),
          validator: (v) => (v == null || !v.contains('@')) ? tr('Adresse e-mail invalide') : null,
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _motDePasse,
          obscureText: _masque,
          autofillHints: const [AutofillHints.password],
          onFieldSubmitted: (_) => _seConnecter(),
          decoration: InputDecoration(
            labelText: 'Mot de passe',
            prefixIcon: const Icon(Icons.lock_outline),
            suffixIcon: IconButton(
              tooltip: tr(_masque ? 'Afficher' : 'Masquer'),
              icon: Icon(_masque ? Icons.visibility : Icons.visibility_off),
              onPressed: () => setState(() => _masque = !_masque),
            ),
          ),
          validator: (v) => (v == null || v.isEmpty) ? tr('Mot de passe requis') : null,
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: _enCours ? null : () => demanderLienMotDePasse(context, ref, email: _email.text),
            child: const Text('Mot de passe oublié ?'),
          ),
        ),
        const SizedBox(height: 8),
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
      ];

  Widget _blocConnexion({bool carte = false}) {
    final champs = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: _champs());
    return Form(
      key: _formulaire,
      child: AutofillGroup(child: carte ? CarteVerre(padding: const EdgeInsets.all(22), child: champs) : champs),
    );
  }

  Widget _photo(String image, {double rayon = 18, Alignment alignement = const Alignment(0, -0.16)}) => Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(rayon),
          color: context.tons.pale,
          boxShadow: context.estSombre ? null : const [BoxShadow(color: Color(0x2E1E2D26), blurRadius: 36, offset: Offset(0, 18))],
        ),
        child: Image.asset(image, fit: BoxFit.cover, alignment: alignement, errorBuilder: (context, erreur, pile) => const SizedBox.shrink()),
      );

  // --- Téléphone (« v2 — Bienvenue ») ---------------------------------
  Widget _telephone(BuildContext context) {
    final t = context.tons;
    return Scaffold(
      body: Stack(children: [
        Positioned(
          left: -140,
          top: -160,
          child: ExcludeSemantics(child: Container(width: 320, height: 320, decoration: BoxDecoration(shape: BoxShape.circle, color: _vert))),
        ),
        const Positioned(right: 70, top: 0, child: _Lampe(largeur: 40, hauteur: 150)),
        Positioned(right: 16, top: MediaQuery.paddingOf(context).top + 10, child: _boutonTheme()),
        SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Align(alignment: Alignment.centerLeft, child: LogoLepus(taille: 30, surVert: true)),
              const SizedBox(height: 56),
              _titre(36),
              const SizedBox(height: 10),
              Text(_texteAccroche, style: TextStyle(fontSize: 13, height: 1.5, color: t.accent)),
              const SizedBox(height: 18),
              SizedBox(height: 182, child: _photo('assets/images/tablette.jpg')),
              const SizedBox(height: 22),
              _blocConnexion(),
              const SizedBox(height: 26),
              for (final (icone, titre, detail) in _atouts.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(children: [
                    BulleIcone(icone: icone, taille: 44),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(titre, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: t.accent)),
                        Text(detail, style: TextStyle(fontSize: 12, color: t.texteDiscret)),
                      ]),
                    ),
                  ]),
                ),
            ]),
          ),
        ),
      ]),
    );
  }

  /// Bande des points forts (tablette).
  Widget _bandeAtouts() => CarteVerre(
        rayon: 22,
        padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
        child: Row(children: [
          for (final (icone, titre, detail) in _atouts)
            Expanded(
              child: Column(children: [
                Icon(icone, size: 26, color: context.tons.accent),
                const SizedBox(height: 6),
                Text(titre, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: context.tons.accent)),
                const SizedBox(height: 2),
                Text(detail, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: context.tons.texteDiscret)),
              ]),
            ),
        ]),
      );

  // --- Tablette (« Tablette — Bienvenue ») ------------------------------
  Widget _tablette(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(48, 30, 48, 30),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const LogoLepus(taille: 30),
                const SizedBox(height: 10),
                Container(
                  width: 240,
                  height: 1,
                  decoration: BoxDecoration(gradient: LinearGradient(colors: [context.tons.bordure, context.tons.bordure.withValues(alpha: 0)])),
                ),
              ]),
              const Spacer(),
              TextButton(onPressed: _enCours ? null : () => context.go('/inscription'), child: const Text('Créer un compte')),
              const SizedBox(width: 12),
              _boutonTheme(),
            ]),
            const SizedBox(height: 20),
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              SizedBox(
                width: 420,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _titre(46),
                  const SizedBox(height: 18),
                  Text(_texteAccroche, style: TextStyle(fontSize: 17, height: 1.6, color: context.tons.texteDoux)),
                  const SizedBox(height: 22),
                  _blocConnexion(carte: true),
                ]),
              ),
              const SizedBox(width: 40),
              Expanded(child: SizedBox(height: 560, child: _Arche(image: 'assets/images/tablette.jpg', vert: _vert))),
            ]),
            const SizedBox(height: 24),
            _bandeAtouts(),
          ]),
        ),
      ),
    );
  }

  // --- Laptop (« Laptop — Bienvenue ») : bandeau, modules en cartes photo --
  Widget _laptop(BuildContext context) {
    final t = context.tons;
    return Scaffold(
      body: Column(children: [
        // Bandeau : logo sur aplat vert, modules, boutons
        Container(
          color: t.bandeau,
          padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
          child: SizedBox(
            height: 76,
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                width: MediaQuery.sizeOf(context).width * 0.26,
                color: _vert,
                padding: const EdgeInsets.symmetric(horizontal: 40),
                alignment: Alignment.centerLeft,
                child: const LogoLepus(taille: 32, surVert: true),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 40),
                  child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    // Liens des modules : seulement si la place le permet
                    if (MediaQuery.sizeOf(context).width >= 1450)
                      for (final m in ['Reproduction', 'Portées', 'Santé', 'Stock', 'Gestion'])
                        Padding(
                          padding: const EdgeInsets.only(left: 26),
                          child: Text(m, style: TextStyle(fontSize: 15, color: Theme.of(context).colorScheme.onSurface)),
                        ),
                    const SizedBox(width: 30),
                    _boutonTheme(),
                    const SizedBox(width: 12),
                    OutlinedButton(onPressed: _allerAuFormulaire, child: const Text('Se connecter')),
                    const SizedBox(width: 10),
                    FilledButton(onPressed: () => context.go('/inscription'), child: const Text('Commencer')),
                  ]),
                ),
              ),
            ]),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(32, 44, 32, 56),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1240),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Center(child: _titre(40, debut: 'Toute votre ferme, ', fin: 'au même endroit')),
                  const SizedBox(height: 8),
                  Text('Les modules de Lepus pour gérer votre élevage cunicole, sur le terrain comme au bureau.',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: t.texteDiscret)),
                  const SizedBox(height: 26),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(width: 380, child: _blocConnexion(carte: true)),
                    const SizedBox(width: 22),
                    Expanded(
                      child: Column(children: [
                        Row(children: [
                          Expanded(child: _CarteModule(image: 'assets/images/portee.jpg', titre: 'Reproduction\net portées', vert: _vert, hauteur: 250)),
                          const SizedBox(width: 22),
                          Expanded(child: _CarteModule(image: 'assets/images/cheptel.jpg', titre: 'Cheptel\nreproducteur', vert: _vert, hauteur: 250)),
                        ]),
                        const SizedBox(height: 22),
                        Row(children: [
                          Expanded(child: _CarteModule(image: 'assets/images/tablette.jpg', titre: 'Santé et soins', vert: _vert, bas: true)),
                          const SizedBox(width: 22),
                          Expanded(child: _CarteModule(image: 'assets/images/aujourdhui.jpg', titre: 'Stock et aliments', vert: _vert, bas: true)),
                          const SizedBox(width: 22),
                          Expanded(child: _CarteModule(image: 'assets/images/accueil.jpg', titre: 'Ventes et paie', vert: _vert, bas: true)),
                        ]),
                      ]),
                    ),
                  ]),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  // --- Desktop (« Desktop — Bienvenue ») : arche verte, lapin au bureau ---
  Widget _desktop(BuildContext context) {
    final t = context.tons;
    final taille = MediaQuery.sizeOf(context);
    return Scaffold(
      body: Stack(children: [
        // Panneau vert en arche, en haut à gauche
        Positioned(
          left: 0,
          top: 0,
          width: taille.width * 0.30,
          height: taille.height * 0.66,
          child: ExcludeSemantics(
            child: Container(
              decoration: BoxDecoration(
                color: _vert,
                borderRadius: BorderRadius.only(topRight: Radius.elliptical(taille.width * 0.30, taille.height * 0.41)),
              ),
            ),
          ),
        ),
        SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(taille.width * 0.05, 34, taille.width * 0.06, 56),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
                  decoration: BoxDecoration(
                    color: t.fond,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: const [BoxShadow(color: Color(0x2E0F231B), blurRadius: 24, offset: Offset(0, 10))],
                  ),
                  child: const LogoLepus(taille: 36),
                ),
                const Spacer(),
                for (final m in ['Accueil', 'Reproduction', 'Santé', 'Stock', 'Gestion'])
                  Padding(
                    padding: const EdgeInsets.only(left: 40),
                    child: Text(m,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: m == 'Accueil' ? FontWeight.w600 : FontWeight.w400,
                          color: m == 'Accueil' ? t.accent : Theme.of(context).colorScheme.onSurface,
                        )),
                  ),
                const SizedBox(width: 34),
                _boutonTheme(),
                const SizedBox(width: 14),
                OutlinedButton(onPressed: _allerAuFormulaire, child: const Text('Se connecter')),
                const SizedBox(width: 14),
                FilledButton(onPressed: () => context.go('/inscription'), child: const Text('Créer un compte')),
              ]),
              const SizedBox(height: 40),
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                // Visuel : lampe, photo du lapin au bureau, pastille flottante
                Expanded(
                  flex: 52,
                  child: SizedBox(
                    height: 620,
                    child: Stack(clipBehavior: Clip.none, children: [
                      const Positioned(left: 0, right: 0, top: -40, child: Align(alignment: Alignment(-0.4, -1), child: _Lampe(largeur: 60, hauteur: 250))),
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 210,
                        child: AspectRatio(aspectRatio: 1024 / 439, child: _photo('assets/images/bureau.jpg', rayon: 26, alignement: Alignment.center)),
                      ),
                      Positioned(
                        right: -10,
                        top: 110,
                        child: CarteVerre(
                          rayon: 18,
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            BulleIcone(icone: Icons.notifications_none, taille: 42),
                            const SizedBox(width: 12),
                            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                              const Text('Rappels automatiques', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                              Text('Palpations, sevrages, soins', style: TextStyle(fontSize: 13, color: t.texteDiscret)),
                            ]),
                          ]),
                        ),
                      ),
                    ]),
                  ),
                ),
                SizedBox(width: taille.width * 0.04),
                // Texte et formulaire
                Expanded(
                  flex: 48,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _titre(taille.width >= 1900 ? 76 : 64),
                    const SizedBox(height: 24),
                    Text(_texteAccroche, style: TextStyle(fontSize: 19, height: 1.6, color: t.texteDoux)),
                    const SizedBox(height: 26),
                    ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520), child: _blocConnexion(carte: true)),
                  ]),
                ),
              ]),
              const SizedBox(height: 40),
              // Bande des points forts, séparés par des traits terre cuite
              Row(children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) Container(width: 1, height: 54, color: terreCuite.withValues(alpha: 0.45)),
                  Padding(
                    padding: EdgeInsets.only(left: i == 0 ? 0 : 48, right: 48),
                    child: Row(children: [
                      Icon(_atouts[i].$1, size: 34, color: terreCuite),
                      const SizedBox(width: 14),
                      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(_atouts[i].$2, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: t.accent)),
                        Text(_atouts[i].$3, style: TextStyle(fontSize: 15, color: t.texteDoux)),
                      ]),
                    ]),
                  ),
                ],
              ]),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Lampe suspendue décorative des maquettes « Bienvenue ».
class _Lampe extends StatelessWidget {
  const _Lampe({required this.largeur, required this.hauteur});
  final double largeur;
  final double hauteur;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(
          size: Size(largeur, hauteur),
          painter: _PeintreLampe(Theme.of(context).colorScheme.onSurface),
        ),
      );
}

class _PeintreLampe extends CustomPainter {
  _PeintreLampe(this.couleur);
  final Color couleur;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, cx = w / 2;
    final fil = Paint()
      ..color = couleur
      ..strokeWidth = 1.3;
    final abatJour = h * 0.79;
    canvas.drawLine(Offset(cx, 0), Offset(cx, abatJour), fil);
    final dome = Path()
      ..moveTo(w * 0.2, h * 0.93)
      ..cubicTo(w * 0.2, h * 0.84, w * 0.33, abatJour, cx, abatJour)
      ..cubicTo(w * 0.67, abatJour, w * 0.8, h * 0.84, w * 0.8, h * 0.93)
      ..close();
    canvas.drawPath(dome, Paint()..color = couleur);
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, h * 0.94), width: w * 0.25, height: h * 0.027),
      Paint()..color = const Color(0xFFF2C46B),
    );
  }

  @override
  bool shouldRepaint(_PeintreLampe ancien) => ancien.couleur != couleur;
}

/// Carte d'un module (photo, voile vert, titre, « Découvrir »).
class _CarteModule extends StatelessWidget {
  const _CarteModule({required this.image, required this.titre, required this.vert, this.hauteur = 200, this.bas = false});
  final String image;
  final String titre;
  final Color vert;
  final double hauteur;

  /// Titre centré en bas (petites cartes) ou en haut à gauche (grandes cartes).
  final bool bas;

  @override
  Widget build(BuildContext context) => Container(
        height: hauteur,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: vert,
          borderRadius: BorderRadius.circular(bas ? 22 : 24),
          boxShadow: context.estSombre ? null : [BoxShadow(color: vert.withValues(alpha: 0.24), blurRadius: 36, offset: const Offset(0, 16))],
        ),
        child: Stack(fit: StackFit.expand, children: [
          if (bas)
            Image.asset(image, fit: BoxFit.cover, alignment: const Alignment(0, -0.3), errorBuilder: (c, e, p) => const SizedBox.shrink())
          else
            Align(
              alignment: Alignment.centerRight,
              child: FractionallySizedBox(
                widthFactor: 0.63,
                heightFactor: 1,
                child: Image.asset(image, fit: BoxFit.cover, alignment: const Alignment(0, -0.4), errorBuilder: (c, e, p) => const SizedBox.shrink()),
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: bas
                  ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [vert.withValues(alpha: 0.05), vert], stops: const [0.25, 0.88])
                  : LinearGradient(colors: [vert, vert, vert.withValues(alpha: 0)], stops: const [0, 0.35, 0.72]),
            ),
          ),
          Padding(
            padding: EdgeInsets.all(bas ? 18 : 30),
            child: Column(
              crossAxisAlignment: bas ? CrossAxisAlignment.center : CrossAxisAlignment.start,
              mainAxisAlignment: bas ? MainAxisAlignment.end : MainAxisAlignment.start,
              children: [
                Text(titre,
                    textAlign: bas ? TextAlign.center : TextAlign.start,
                    style: TextStyle(fontSize: bas ? 22 : 30, height: 1.1, fontWeight: FontWeight.w500, color: Colors.white)),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(color: const Color(0xE6F5EFE6), borderRadius: BorderRadius.circular(15)),
                  child: Text('Découvrir ›', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: vert)),
                ),
              ],
            ),
          ),
        ]),
      );
}

/// Arche verte et photo arrondie (maquette « Bienvenue » tablette).
class _Arche extends StatelessWidget {
  const _Arche({required this.image, required this.vert});
  final String image;
  final Color vert;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Stack(children: [
          Positioned(
            left: 0,
            right: 0,
            top: 12,
            bottom: 0,
            child: Container(
              decoration: BoxDecoration(
                color: vert,
                borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(300), topRight: Radius.circular(24), bottomLeft: Radius.circular(24), bottomRight: Radius.circular(24)),
              ),
            ),
          ),
          Positioned(
            left: 34,
            right: 20,
            top: 46,
            bottom: 26,
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: const BoxDecoration(
                borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(270), topRight: Radius.circular(24), bottomLeft: Radius.circular(24), bottomRight: Radius.circular(24)),
                boxShadow: [BoxShadow(color: Color(0x590F231B), blurRadius: 50, offset: Offset(0, 24))],
              ),
              child: Image.asset(image, fit: BoxFit.cover, alignment: const Alignment(-0.1, -0.2),
                  errorBuilder: (context, erreur, pile) => const SizedBox.shrink()),
            ),
          ),
          const Positioned(right: 70, top: -20, child: _Lampe(largeur: 44, hauteur: 210)),
        ]),
      );
}
