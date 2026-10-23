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
import '../widgets/logo_ferme.dart';
import '../widgets/menu_lepus.dart';
import '../i18n/i18n.dart';
import '../widgets/bouton_langue.dart';

/// Largeur maximale du contenu (laptop, desktop), comme les maquettes.
double largeurContenu(FormatEcran f) => switch (f) {
      FormatEcran.desktop => 1600,
      FormatEcran.laptop => 1240,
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

/// Prénom de l'utilisateur (inscription), sinon début de l'e-mail.
String prenomDe(SessionLepus session) {
  final p = session.utilisateur?.userMetadata?['prenom'];
  if (p is String && p.trim().isNotEmpty) return p.trim();
  final base = (session.utilisateur?.email ?? '').split('@').first.split(RegExp(r'[._-]')).first;
  return base.isEmpty ? '' : base[0].toUpperCase() + base.substring(1);
}

/// Cadre commun des écrans de la ferme, selon le format :
/// téléphone (barre du bas), tablette (barre latérale), laptop et desktop (bandeau + onglets).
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

    // Retour : sous-page → sa rubrique ; rubrique du Menu (téléphone) → Menu.
    final String? retour = sousPage ? widget.route : (format == FormatEcran.telephone && !principale ? '/menu' : null);

    final actions = _Actions(
      route: widget.route,
      email: email,
      nbAlertes: nbAlertes,
      actualisation: _actualisation,
      onActualiser: () => _actualiser(ferme.id),
      onCompte: (choix) => _compte(choix, session),
      // Laptop, desktop : alertes et profil sont dans le bandeau du haut
      avecCompte: format == FormatEcran.telephone || format == FormatEcran.tablette,
    );

    final entete = _EnTete(
      route: widget.route,
      ferme: ferme,
      prenom: prenomDe(session),
      format: format,
      retour: retour,
      actions: actions,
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
          body: Row(children: [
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
            Expanded(child: zone),
          ]),
        );
      case FormatEcran.laptop:
      case FormatEcran.desktop:
        return Scaffold(
          body: Column(children: [
            _Bandeau(
              format: format,
              ferme: ferme,
              email: email,
              nbAlertes: nbAlertes,
              route: widget.route,
              onCompte: (choix) => _compte(choix, session),
            ),
            _Onglets(format: format, role: ferme.role, route: widget.route, nbAlertes: nbAlertes),
            Expanded(child: zone),
          ]),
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
  const _MenuCompte({required this.email, required this.onCompte});

  final String email;
  final ValueChanged<String> onCompte;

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
        child: AvatarInitiales(texte: email),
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
  });

  final String route;
  final String email;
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
          _MenuCompte(email: email, onCompte: onCompte),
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
        style: TextStyle(fontSize: telephone ? 28 : 32, fontWeight: FontWeight.w600, letterSpacing: -0.6, height: 1.1),
      );
    } else {
      // Titre en deux tons, comme les maquettes : « Repro » + « ducteurs » en vert (or en sombre)
      final (debut, fin) = decouperTitre(traduire(route == '/menu' ? 'Menu' : rubrique?.libelle ?? 'LEPUS'));
      titre = Text.rich(
        TextSpan(children: [TextSpan(text: debut), TextSpan(text: fin, style: TextStyle(color: t.accent))]),
        style: TextStyle(fontSize: telephone ? 28 : 32, fontWeight: FontWeight.w600, letterSpacing: -0.6, height: 1.1),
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
      Text(sousTitre, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium?.copyWith(color: t.texteDiscret)),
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
    // Tablette, laptop, desktop : titre à gauche, actions à droite
    final horizontal = format == FormatEcran.tablette ? 34.0 : 32.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(horizontal, (format == FormatEcran.tablette ? MediaQuery.paddingOf(context).top : 0) + 26, horizontal, 18),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        if (boutonRetour != null) ...[boutonRetour, const SizedBox(width: 14)],
        Expanded(child: blocTitre),
        const SizedBox(width: 16),
        actions,
      ]),
    );
  }
}

/// Bandeau du haut (laptop, desktop) : logo, ferme et rôle, alertes, profil.
class _Bandeau extends StatelessWidget {
  const _Bandeau({
    required this.format,
    required this.ferme,
    required this.email,
    required this.nbAlertes,
    required this.route,
    required this.onCompte,
  });

  final FormatEcran format;
  final MaFerme ferme;
  final String email;
  final int nbAlertes;
  final String route;
  final ValueChanged<String> onCompte;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final sombre = context.estSombre;
    final laptop = format == FormatEcran.laptop;
    final marge = laptop ? 40.0 : 56.0;
    return Container(
      color: t.bandeau,
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
      child: SizedBox(
        height: 76,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Laptop : bloc vert du logo (maquettes « Laptop ») ; desktop : logo sur le bandeau
          Container(
            constraints: const BoxConstraints(minWidth: 200),
            width: laptop ? MediaQuery.sizeOf(context).width * 0.26 : null,
            color: laptop && !sombre ? vertLepus2 : null,
            padding: EdgeInsets.symmetric(horizontal: marge),
            alignment: Alignment.centerLeft,
            child: InkWell(
              onTap: () => context.go('/accueil'),
              child: LogoLepus(taille: 32, surVert: laptop && !sombre),
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: marge),
              child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                LogoFerme(nom: ferme.nom, chemin: ferme.logo, taille: 30),
                const SizedBox(width: 10),
                Flexible(
                  child: Text('${ferme.nom} · ${ferme.libelleRole}',
                      overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: t.texteDoux)),
                ),
                const SizedBox(width: 14),
                if (route != '/alertes') ...[
                  BoutonRond(
                    icone: Icons.notifications_none,
                    tooltip: tr(nbAlertes > 0 ? 'Alertes, $nbAlertes en cours' : 'Alertes'),
                    badge: nbAlertes,
                    onPressed: () => context.go('/alertes'),
                  ),
                  const SizedBox(width: 14),
                ],
                _MenuCompte(email: email, onCompte: onCompte),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Onglets des modules (laptop, desktop), sous le bandeau.
class _Onglets extends StatelessWidget {
  const _Onglets({required this.format, required this.role, required this.route, required this.nbAlertes});

  final FormatEcran format;
  final String role;
  final String route;
  final int nbAlertes;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: largeurContenu(format)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(32, 18, 32, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final r in rubriquesPour(role))
                  PiluleModule(
                    libelle: r.court,
                    icone: r.icone,
                    actif: r.route == route,
                    badge: r.route == '/alertes' ? nbAlertes : 0,
                    onTap: () => context.go(r.route),
                  ),
              ]),
            ),
          ),
        ),
      );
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
