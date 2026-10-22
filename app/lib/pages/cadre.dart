import 'package:flutter/material.dart';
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

/// Largeur à partir de laquelle le menu reste affiché à gauche (ordinateur, tablette).
/// En dessous (téléphone) : barre de navigation flottante en bas et écran « Menu ».
const largeurMenuFixe = 900.0;

/// Photo d'en-tête d'une rubrique (null = fond uni).
({String image, Alignment alignement, double hauteur})? photoDe(String route) => switch (route) {
      '/accueil' => (image: 'assets/images/aujourdhui.jpg', alignement: const Alignment(0.76, -0.4), hauteur: 520.0),
      '/reproducteurs' => (image: 'assets/images/cheptel.jpg', alignement: const Alignment(0.2, -1), hauteur: 360.0),
      '/portees' => (image: 'assets/images/menu.jpg', alignement: const Alignment(0.1, -0.2), hauteur: 360.0),
      '/menu' => (image: 'assets/images/menu.jpg', alignement: const Alignment(0.1, -0.2), hauteur: 640.0),
      _ => null,
    };

final _jourEntete = DateFormat('EEEE d MMMM', 'fr_FR');

/// Cadre commun des écrans de la ferme : photo, en-tête, contenu, navigation.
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
    final large = MediaQuery.sizeOf(context).width >= largeurMenuFixe;
    final sousPage = widget.chemin != null && widget.chemin != widget.route;
    final principale = entreesBarre.any((e) => e.route == widget.route);

    // Retour : sous-page → sa rubrique ; rubrique du Menu (téléphone) → Menu.
    final String? retour = sousPage ? widget.route : (!large && !principale ? '/menu' : null);

    final entete = _EnTete(
      route: widget.route,
      ferme: ferme,
      email: session.utilisateur?.email ?? '',
      nbAlertes: nbAlertes,
      large: large,
      retour: retour,
      actualisation: _actualisation,
      onActualiser: () => _actualiser(ferme.id),
      onCompte: (choix) => _compte(choix, session),
    );

    final photo = photoDe(widget.route);
    Widget corps = Stack(children: [
      if (photo != null)
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: FondPhoto(image: photo.image, alignement: photo.alignement, hauteur: photo.hauteur),
        ),
      NestedScrollView(
        controller: _defilement,
        headerSliverBuilder: (context, defile) => [SliverToBoxAdapter(child: entete)],
        // L'en-tête gère déjà la marge du haut (heure, encoche) : les listes n'en rajoutent pas.
        body: MediaQuery.removePadding(context: context, removeTop: true, child: widget.child),
      ),
    ]);

    if (large) {
      corps = Row(children: [
        SizedBox(
          width: 280,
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
        VerticalDivider(width: 1, color: context.tons.bordure),
        Expanded(child: corps),
      ]);
    }

    return Scaffold(
      body: corps,
      bottomNavigationBar: large
          ? null
          : SafeArea(
              top: false,
              minimum: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
                child: BarreNavigation(routeActive: widget.route, onChoix: (r) => context.go(r)),
              ),
            ),
    );
  }

  Future<void> _compte(String choix, SessionLepus session) async {
    switch (choix) {
      case 'apparence':
        await choisirApparence(context, ref);
      case 'fermes':
        session.choisirFerme(null);
        context.go('/fermes');
      case 'sortir':
        await session.deconnecter();
    }
  }
}

/// En-tête des rubriques : logo ou retour, alertes, actualiser, compte ; puis le titre.
class _EnTete extends StatelessWidget {
  const _EnTete({
    required this.route,
    required this.ferme,
    required this.email,
    required this.nbAlertes,
    required this.large,
    required this.retour,
    required this.actualisation,
    required this.onActualiser,
    required this.onCompte,
  });

  final String route;
  final MaFerme ferme;
  final String email;
  final int nbAlertes;
  final bool large;
  final String? retour;
  final bool actualisation;
  final VoidCallback onActualiser;
  final ValueChanged<String> onCompte;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final theme = Theme.of(context);
    final rubrique = rubriqueDe(route);
    final accueil = route == '/accueil';

    final String? surtitre = accueil ? ferme.nom : null;
    final titre = switch (route) {
      '/accueil' => 'Votre élevage, d\'un seul regard',
      '/menu' => 'Menu',
      _ => rubrique?.libelle ?? 'LEPUS',
    };
    final sousTitre = accueil
        ? '${_majuscule(_jourEntete.format(DateTime.now()))} · ce qui demande votre attention'
        : route == '/menu'
            ? null
            : '${ferme.nom} · ${ferme.libelleRole}';

    return Padding(
      padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 12, 20, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (retour != null)
            BoutonRond(icone: Icons.arrow_back_ios_new, tooltip: 'Retour', onPressed: () => context.go(retour!))
          else if (!large)
            const LogoLepus(taille: 30),
          if (retour != null && !large) ...[const SizedBox(width: 12), const LogoLepus(taille: 22)],
          const Spacer(),
          if (route != '/alertes') ...[
            BoutonRond(
              icone: Icons.notifications_none,
              tooltip: nbAlertes > 0 ? 'Alertes, $nbAlertes en cours' : 'Alertes',
              badge: nbAlertes,
              onPressed: () => context.go('/alertes'),
            ),
            const SizedBox(width: 8),
          ],
          BoutonRond(icone: Icons.refresh, tooltip: 'Actualiser', enCours: actualisation, onPressed: onActualiser),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            tooltip: 'Mon compte',
            onSelected: onCompte,
            itemBuilder: (context) => [
              PopupMenuItem(enabled: false, child: Text(email)),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'apparence', child: Text('Apparence (sombre, clair)…')),
              const PopupMenuItem(value: 'fermes', child: Text('Changer de ferme')),
              const PopupMenuItem(value: 'sortir', child: Text('Se déconnecter')),
            ],
            child: AvatarInitiales(texte: email),
          ),
        ]),
        const SizedBox(height: 20),
        if (surtitre != null) ...[
          Text(surtitre, style: theme.textTheme.bodyMedium?.copyWith(color: t.texteDoux)),
          const SizedBox(height: 6),
        ],
        Text(titre, style: accueil ? theme.textTheme.headlineLarge?.copyWith(height: 1.12) : theme.textTheme.headlineMedium),
        if (sousTitre != null) ...[
          const SizedBox(height: 6),
          Text(sousTitre,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(color: t.texteDoux, fontWeight: FontWeight.w300)),
        ],
      ]),
    );
  }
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
