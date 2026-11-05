import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../app/apparence.dart';
import '../app/menu.dart';
import '../app/session.dart';
import '../app/theme.dart';
import '../data/depots.dart';
import '../data/modeles.dart';
import '../data/regroupement.dart';
import '../widgets/etats.dart';
import '../widgets/lepus_ui.dart';
import '../widgets/menu_lepus.dart';
import '../i18n/i18n.dart';
import '../widgets/bouton_langue.dart';

/// Largeur maximale du contenu (laptop, desktop), comme les maquettes.
double largeurContenu(FormatEcran f) => switch (f) {
      FormatEcran.desktop => 1560,
      FormatEcran.laptop => 1200,
      _ => double.infinity,
    };

/// Photo de fond d'une rubrique (thème sombre).
({String image, Alignment alignement, double hauteur}) photoDe(String route) => switch (route) {
      '/accueil' => (image: 'assets/images/aujourdhui.jpg', alignement: const Alignment(0.76, -0.4), hauteur: 520.0),
      '/reproducteurs' => (image: 'assets/images/cheptel.jpg', alignement: const Alignment(0.2, -1), hauteur: 360.0),
      '/portees' => (image: 'assets/images/menu.jpg', alignement: const Alignment(0.1, -0.2), hauteur: 360.0),
      '/menu' => (image: 'assets/images/menu.jpg', alignement: const Alignment(0.1, -0.2), hauteur: 640.0),
      // Écrans sans photo dédiée : le lapin au téléphone
      _ => (image: 'assets/images/fond.jpg', alignement: const Alignment(0.3, -0.3), hauteur: 380.0),
    };

DateFormat get _jourEntete => formatDate('EEEE d MMMM', 'EEEE, MMMM d');

/// Prénom et nom de l'utilisateur (inscription), sinon le prénom tiré de l'e-mail.
String nomCompletDe(SessionLepus session) {
  final m = session.utilisateur?.userMetadata;
  final nom = m?['nom'];
  return [prenomDe(session), if (nom is String) nom.trim()].where((x) => x.isNotEmpty).join(' ');
}

/// Prénom de l'utilisateur (inscription), sinon début de l'e-mail.
String prenomDe(SessionLepus session) {
  final p = session.utilisateur?.userMetadata?['prenom'];
  if (p is String && p.trim().isNotEmpty) return p.trim();
  final base = (session.utilisateur?.email ?? '').split('@').first.split(RegExp(r'[._-]')).first;
  return base.isEmpty ? '' : base[0].toUpperCase() + base.substring(1);
}

/// Cadre commun des écrans de la ferme, selon le format :
/// téléphone (barre du bas) ; tablette, laptop et desktop (maquettes v2) : barre latérale sombre
/// et contenu dans un panneau clair aux coins arrondis.
class CadreLepus extends ConsumerStatefulWidget {
  const CadreLepus({super.key, required this.route, required this.child, this.chemin});

  /// Rubrique (racine du chemin, ex. `/reproducteurs`).
  final String route;

  /// Chemin complet (ex. `/reproducteurs/<id>`) : une sous-page affiche un bouton retour.
  final String? chemin;
  final Widget child;

  @override
  ConsumerState<CadreLepus> createState() => _CadreLepusState();
}

class _CadreLepusState extends ConsumerState<CadreLepus> {
  bool _actualisation = false;
  final _defilement = ScrollController();

  @override
  void didUpdateWidget(CadreLepus ancien) {
    super.didUpdateWidget(ancien);
    // Nouvel écran : l'en-tête réapparaît en entier.
    if (ancien.chemin != widget.chemin && _defilement.hasClients) _defilement.jumpTo(0);
  }

  @override
  void dispose() {
    _defilement.dispose();
    super.dispose();
  }

  Future<void> _actualiser(String fermeId) async {
    setState(() => _actualisation = true);
    try {
      await actualiserTout(ref, fermeId);
    } catch (e) {
      if (mounted) afficherMessage(context, messageLisible(e), erreur: true);
    } finally {
      if (mounted) setState(() => _actualisation = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final ferme = session.ferme;
    if (ferme == null) return const SizedBox.shrink(); // le routeur redirige
    final nbAlertes = ref.watch(alertesProvider(ferme.id)).maybeWhen(data: (l) => l.length, orElse: () => 0);
    final format = context.format;
    final sombre = context.estSombre;
    final sousPage = widget.chemin != null && widget.chemin != widget.route;
    final principale = entreesBarre.any((e) => e.route == widget.route);
    final email = session.utilisateur?.email ?? '';
    final nomComplet = nomCompletDe(session);
    final large = format == FormatEcran.laptop || format == FormatEcran.desktop;

    // Retour : sous-page → sa rubrique ; rubrique du Menu (téléphone) → Menu.
    final String? retour = sousPage ? widget.route : (format == FormatEcran.telephone && !principale ? '/menu' : null);

    final actions = _Actions(
      route: widget.route,
      email: email,
      nbAlertes: nbAlertes,
      actualisation: _actualisation,
      onActualiser: () => _actualiser(ferme.id),
      nom: nomComplet,
      onCompte: (choix) => _compte(choix, session),
      // Laptop, desktop : alertes et actualisation dans la barre du haut, profil en bas de la barre latérale
      avecCompte: !large,
    );

    final entete = _EnTete(
      route: widget.route,
      ferme: ferme,
      prenom: prenomDe(session),
      format: format,
      retour: retour,
      actions: large ? const SizedBox.shrink() : actions,
    );

    Widget contenu = NestedScrollView(
      controller: _defilement,
      headerSliverBuilder: (context, defile) => [SliverToBoxAdapter(child: entete)],
      // L'en-tête gère déjà la marge du haut (heure, encoche) : les listes n'en rajoutent pas.
      body: MediaQuery.removePadding(context: context, removeTop: true, child: widget.child),
    );
    final maxi = largeurContenu(format);
    if (maxi.isFinite) {
      contenu = Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxi), child: contenu),
      );
    }

    final photo = photoDe(widget.route);
    final zone = Stack(children: [
      if (sombre)
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: FondPhoto(image: photo.image, alignement: photo.alignement, hauteur: photo.hauteur),
        )
      else
        const Positioned(right: -140, top: -160, child: DisqueDecor(taille: 340)),
      contenu,
    ]);

    switch (format) {
      case FormatEcran.telephone:
        return Scaffold(
          body: zone,
          bottomNavigationBar: SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
              child: BarreNavigation(routeActive: widget.route, onChoix: (r) => context.go(r)),
            ),
          ),
        );
      case FormatEcran.tablette:
        return Scaffold(
          body: DecoratedBox(
            decoration: fondCadre(context),
            child: Row(children: [
              SizedBox(
                width: 214,
                child: MenuLepus(
                  rubriques: rubriquesPour(ferme.role),
                  routeActive: widget.route,
                  ferme: ferme.nom,
                  role: ferme.libelleRole,
                  nbAlertes: nbAlertes,
                  fixe: true,
                  onChoix: (r) => context.go(r.route),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(0, MediaQuery.paddingOf(context).top + 14, 14, 14),
                  child: _Panneau(rayon: 24, child: MediaQuery.removePadding(context: context, removeTop: true, child: zone)),
                ),
              ),
            ]),
          ),
        );
      case FormatEcran.laptop:
      case FormatEcran.desktop:
        return Scaffold(
          body: DecoratedBox(
            decoration: fondCadre(context),
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 20, 20, 20),
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(
                  width: 236,
                  child: MediaQuery.removePadding(
                    context: context,
                    removeTop: true,
                    child: MenuLepus(
                      rubriques: rubriquesPour(ferme.role),
                      routeActive: widget.route,
                      ferme: ferme.nom,
                      role: ferme.libelleRole,
                      nbAlertes: nbAlertes,
                      fixe: true,
                      large: true,
                      nomUtilisateur: nomComplet.isEmpty ? email : nomComplet,
                      initiales: AvatarInitiales.initiales(nomComplet.isEmpty ? email : nomComplet),
                      compte: (enfant) => _MenuCompte(email: email, onCompte: (choix) => _compte(choix, session), child: enfant),
                      onChoix: (r) => context.go(r.route),
                    ),
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: _Panneau(
                    rayon: 28,
                    child: MediaQuery.removePadding(
                      context: context,
                      removeTop: true,
                      child: Column(children: [
                        _BarreHaut(
                          ferme: ferme,
                          nbAlertes: nbAlertes,
                          route: widget.route,
                          actualisation: _actualisation,
                          onActualiser: () => _actualiser(ferme.id),
                        ),
                        Expanded(child: zone),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        );
    }
  }

  Future<void> _compte(String choix, SessionLepus session) async {
    switch (choix) {
      case 'apparence':
        await choisirApparence(context, ref);
      case 'langue':
        await choisirLangue(context, ref);
      case 'fermes':
        session.choisirFerme(null);
        context.go('/fermes');
      case 'sortir':
        await session.deconnecter();
    }
  }
}

/// Menu du profil (initiales) : apparence, changer de ferme, se déconnecter.
class _MenuCompte extends StatelessWidget {
  const _MenuCompte({required this.email, required this.onCompte, this.nom = '', this.child});

  final String email;
  final String nom;
  final ValueChanged<String> onCompte;

  /// Ce qui ouvre le menu ; les initiales par défaut.
  final Widget? child;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
        tooltip: tr('Mon compte'),
        onSelected: onCompte,
        itemBuilder: (context) => [
          PopupMenuItem(enabled: false, child: Text(email)),
          const PopupMenuDivider(),
          const PopupMenuItem(value: 'apparence', child: Text('Apparence (sombre, clair)…')),
          const PopupMenuItem(value: 'langue', child: Text('Langue (Language)…')),
          const PopupMenuItem(value: 'fermes', child: Text('Changer de ferme')),
          const PopupMenuItem(value: 'sortir', child: Text('Se déconnecter')),
        ],
        child: child ?? AvatarInitiales(texte: nom.isEmpty ? email : nom),
      );
}

/// Boutons d'en-tête : alertes, actualiser, profil.
class _Actions extends StatelessWidget {
  const _Actions({
    required this.route,
    required this.email,
    required this.nbAlertes,
    required this.actualisation,
    required this.onActualiser,
    required this.onCompte,
    required this.avecCompte,
    this.nom = '',
  });

  final String route;
  final String email;
  final String nom;
  final int nbAlertes;
  final bool actualisation;
  final VoidCallback onActualiser;
  final ValueChanged<String> onCompte;
  final bool avecCompte;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        if (avecCompte && route != '/alertes') ...[
          BoutonRond(
            icone: Icons.notifications_none,
            tooltip: tr(nbAlertes > 0 ? 'Alertes, $nbAlertes en cours' : 'Alertes'),
            badge: nbAlertes,
            onPressed: () => context.go('/alertes'),
          ),
          const SizedBox(width: 10),
        ],
        BoutonRond(icone: Icons.refresh, tooltip: tr('Actualiser'), enCours: actualisation, onPressed: onActualiser),
        if (avecCompte) ...[
          const SizedBox(width: 10),
          _MenuCompte(email: email, nom: nom, onCompte: onCompte),
        ],
      ]);
}

/// En-tête du contenu : logo (téléphone) ou retour, titre, sous-titre et actions.
class _EnTete extends StatelessWidget {
  const _EnTete({
    required this.route,
    required this.ferme,
    required this.prenom,
    required this.format,
    required this.retour,
    required this.actions,
  });

  final String route;
  final MaFerme ferme;
  final String prenom;
  final FormatEcran format;
  final String? retour;
  final Widget actions;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final theme = Theme.of(context);
    final rubrique = rubriqueDe(route);
    final accueil = route == '/accueil';
    final telephone = format == FormatEcran.telephone;

    final Widget titre;
    if (accueil) {
      titre = Text.rich(
        TextSpan(children: [
          TextSpan(text: prenom.isEmpty ? 'Bonjour' : 'Bonjour, '),
          if (prenom.isNotEmpty) TextSpan(text: prenom, style: TextStyle(color: t.accent)),
        ]),
        style: TextStyle(fontSize: _tailleTitre(format), fontWeight: FontWeight.w600, letterSpacing: -0.6, height: 1.1),
      );
    } else {
      // Titre en deux tons, comme les maquettes : « Repro » + « ducteurs » en vert (or en sombre)
      final (debut, fin) = decouperTitre(traduire(route == '/menu' ? 'Menu' : rubrique?.libelle ?? 'LEPUS'));
      titre = Text.rich(
        TextSpan(children: [TextSpan(text: debut), TextSpan(text: fin, style: TextStyle(color: t.accent))]),
        style: TextStyle(fontSize: _tailleTitre(format), fontWeight: FontWeight.w600, letterSpacing: -0.6, height: 1.1),
      );
    }
    final sousTitre = accueil
        ? '${ferme.nom} · ${_majuscule(_jourEntete.format(DateTime.now()))}'
        : route == '/menu'
            ? 'Tous les modules de Lepus'
            : '${ferme.nom} · ${ferme.libelleRole}';

    final blocTitre = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      titre,
      const SizedBox(height: 4),
      Text(sousTitre,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(color: t.texteDoux, fontSize: telephone ? 13 : (format == FormatEcran.tablette ? 14 : 15))),
    ]);
    final boutonRetour = retour == null
        ? null
        : BoutonRond(icone: Icons.arrow_back_ios_new, tooltip: tr('Retour'), onPressed: () => context.go(retour!));

    if (telephone) {
      return Padding(
        padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 12, 20, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            if (boutonRetour != null) ...[boutonRetour, const SizedBox(width: 12), const LogoLepus(taille: 22)] else const LogoLepus(taille: 26),
            const Spacer(),
            actions,
          ]),
          const SizedBox(height: 18),
          blocTitre,
        ]),
      );
    }
    // Tablette, laptop, desktop : titre à gauche, actions à droite (dans le panneau clair)
    final tablette = format == FormatEcran.tablette;
    final horizontal = tablette ? 30.0 : 32.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(horizontal, tablette ? 24 : 6, horizontal, 18),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        if (boutonRetour != null) ...[boutonRetour, const SizedBox(width: 14)],
        Expanded(child: blocTitre),
        const SizedBox(width: 16),
        actions,
      ]),
    );
  }
}

double _tailleTitre(FormatEcran f) => switch (f) {
      FormatEcran.telephone => 28,
      FormatEcran.tablette => 32,
      _ => 36,
    };

/// Panneau clair aux coins arrondis qui porte le contenu (tablette, laptop, desktop).
class _Panneau extends StatelessWidget {
  const _Panneau({required this.rayon, required this.child});

  final double rayon;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(rayon),
        child: ColoredBox(color: context.tons.fond, child: child),
      );
}

/// Barre du haut du panneau (laptop, desktop) : ferme et rôle, actualiser, alertes.
class _BarreHaut extends StatelessWidget {
  const _BarreHaut({
    required this.ferme,
    required this.nbAlertes,
    required this.route,
    required this.actualisation,
    required this.onActualiser,
  });

  final MaFerme ferme;
  final int nbAlertes;
  final String route;
  final bool actualisation;
  final VoidCallback onActualiser;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 18, 32, 0),
      child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        Flexible(
          child: Text('${ferme.nom} · ${ferme.libelleRole}',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: t.texteDoux)),
        ),
        const SizedBox(width: 14),
        BoutonRond(icone: Icons.refresh, tooltip: tr('Actualiser'), enCours: actualisation, onPressed: onActualiser),
        if (route != '/alertes') ...[
          const SizedBox(width: 10),
          BoutonRond(
            icone: Icons.notifications_none,
            tooltip: tr(nbAlertes > 0 ? 'Alertes, $nbAlertes en cours' : 'Alertes'),
            badge: nbAlertes,
            onPressed: () => context.go('/alertes'),
          ),
        ],
      ]),
    );
  }
}

/// Découpe un titre pour le colorer en deux tons : dernier mot pour un titre de plusieurs mots,
/// seconde moitié du mot sinon (« Portées » → « Port » + « ées »).
(String, String) decouperTitre(String titre) {
  final i = titre.lastIndexOf(' ');
  if (i > 0) return (titre.substring(0, i + 1), titre.substring(i + 1));
  if (titre.length < 4) return (titre, '');
  final m = (titre.length / 2).floor();
  return (titre.substring(0, m), titre.substring(m));
}

String _majuscule(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Choix de l'apparence (feuille du bas) : sombre, clair ou comme le téléphone.
Future<void> choisirApparence(BuildContext context, WidgetRef ref) async {
  final actuelle = ref.read(apparenceProvider);
  final choix = await showModalBottomSheet<Apparence>(
    context: context,
    useRootNavigator: true, // au-dessus de la barre du bas
    builder: (feuille) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Text('Apparence', style: Theme.of(feuille).textTheme.titleLarge),
          ),
          for (final a in Apparence.values)
            ListTile(
              leading: Icon(a.icone),
              title: Text(a.libelle),
              trailing: a == actuelle ? Icon(Icons.check, color: feuille.tons.accent) : null,
              onTap: () => Navigator.of(feuille).pop(a),
            ),
        ]),
      ),
    ),
  );
  if (choix == null || choix == actuelle) return;
  try {
    await ref.read(apparenceProvider.notifier).choisir(choix);
  } catch (e) {
    if (context.mounted) afficherMessage(context, 'Apparence appliquée, mais non enregistrée dans votre compte : ${messageLisible(e)}');
  }
}
