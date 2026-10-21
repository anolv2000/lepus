import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/menu.dart';
import '../app/session.dart';
import '../data/depots.dart';
import '../data/regroupement.dart';
import '../widgets/etats.dart';
import '../widgets/menu_lepus.dart';

/// Largeur à partir de laquelle le menu reste affiché à gauche (ordinateur, tablette).
const largeurMenuFixe = 900.0;

/// Cadre commun des écrans de la ferme : barre du haut, menu, contenu.
class CadreLepus extends ConsumerStatefulWidget {
  const CadreLepus({super.key, required this.route, required this.child});

  final String route;
  final Widget child;

  @override
  ConsumerState<CadreLepus> createState() => _CadreLepusState();
}

class _CadreLepusState extends ConsumerState<CadreLepus> {
  final _cle = GlobalKey<ScaffoldState>();
  bool _actualisation = false;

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
    final liste = rubriquesPour(ferme.role);
    final rubrique = rubriqueDe(widget.route);
    final nbAlertes = ref.watch(alertesProvider(ferme.id)).maybeWhen(data: (l) => l.length, orElse: () => 0);
    final fixe = MediaQuery.sizeOf(context).width >= largeurMenuFixe;

    final menu = MenuLepus(
      rubriques: liste,
      routeActive: widget.route,
      ferme: ferme.nom,
      role: ferme.libelleRole,
      nbAlertes: nbAlertes,
      fixe: fixe,
      onChoix: (r) {
        if (!fixe) _cle.currentState?.closeDrawer();
        context.go(r.route);
      },
    );

    return Scaffold(
      key: _cle,
      drawer: fixe ? null : menu,
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(rubrique?.libelle ?? 'LEPUS', overflow: TextOverflow.ellipsis),
          Text('${ferme.nom} · ${ferme.libelleRole}',
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.white70)),
        ]),
        actions: [
          if (widget.route != '/alertes')
            IconButton(
              tooltip: 'Alertes',
              onPressed: () => context.go('/alertes'),
              icon: Badge(isLabelVisible: nbAlertes > 0, label: Text('$nbAlertes'), child: const Icon(Icons.notifications_outlined)),
            ),
          IconButton(
            tooltip: 'Actualiser',
            onPressed: _actualisation ? null : () => _actualiser(ferme.id),
            icon: _actualisation
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.refresh),
          ),
          PopupMenuButton<String>(
            tooltip: 'Compte',
            icon: const Icon(Icons.account_circle_outlined),
            onSelected: (choix) {
              if (choix == 'fermes') {
                session.choisirFerme(null);
                context.go('/fermes');
              } else if (choix == 'sortir') {
                session.deconnecter();
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(enabled: false, child: Text(session.utilisateur?.email ?? '')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'fermes', child: Text('Changer de ferme')),
              const PopupMenuItem(value: 'sortir', child: Text('Se déconnecter')),
            ],
          ),
        ],
      ),
      body: fixe
          ? Row(children: [
              SizedBox(width: 280, child: menu),
              const VerticalDivider(width: 1),
              Expanded(child: widget.child),
            ])
          : widget.child,
    );
  }
}
