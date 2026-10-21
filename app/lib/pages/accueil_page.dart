import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/session.dart';
import '../data/depots.dart';
import '../data/regroupement.dart';
import '../widgets/etats.dart';
import '../widgets/listes.dart';

/// Accueil : tâches du jour et alertes de la ferme choisie.
class AccueilPage extends ConsumerStatefulWidget {
  const AccueilPage({super.key});

  @override
  ConsumerState<AccueilPage> createState() => _AccueilPageState();
}

class _AccueilPageState extends ConsumerState<AccueilPage> {
  int _onglet = 0;
  bool _actualisation = false;

  Future<void> _actualiser(String fermeId) async {
    setState(() => _actualisation = true);
    try {
      await actualiserAlertes(ref.read(supabaseProvider), fermeId);
    } catch (e) {
      if (mounted) afficherMessage(context, messageLisible(e), erreur: true);
    } finally {
      ref.invalidate(tachesProvider(fermeId));
      ref.invalidate(alertesProvider(fermeId));
      if (mounted) setState(() => _actualisation = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final ferme = session.ferme;
    if (ferme == null) return const SizedBox.shrink(); // le routeur redirige
    final taches = ref.watch(tachesProvider(ferme.id));
    final alertes = ref.watch(alertesProvider(ferme.id));
    final nbAlertes = alertes.maybeWhen(data: (l) => l.length, orElse: () => 0);

    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(ferme.nom, overflow: TextOverflow.ellipsis),
          Text(ferme.libelleRole, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.white70)),
        ]),
        actions: [
          IconButton(
            tooltip: 'Actualiser',
            onPressed: _actualisation ? null : () => _actualiser(ferme.id),
            icon: _actualisation
                ? const SizedBox(
                    width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.refresh),
          ),
          PopupMenuButton<String>(
            tooltip: 'Menu',
            onSelected: (choix) {
              if (choix == 'fermes') {
                session.choisirFerme(null);
                context.go('/fermes');
              } else if (choix == 'sortir') {
                session.deconnecter();
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'fermes', child: Text('Changer de ferme')),
              PopupMenuItem(value: 'sortir', child: Text('Se déconnecter')),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _actualiser(ferme.id),
        child: IndexedStack(index: _onglet, children: [
          taches.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(tachesProvider(ferme.id))),
            data: (l) => ListeTaches(taches: l, maintenant: DateTime.now()),
          ),
          alertes.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(alertesProvider(ferme.id))),
            data: (l) => ListeAlertes(alertes: l),
          ),
        ]),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _onglet,
        onDestinationSelected: (i) => setState(() => _onglet = i),
        destinations: [
          const NavigationDestination(icon: Icon(Icons.today_outlined), selectedIcon: Icon(Icons.today), label: 'Aujourd\'hui'),
          NavigationDestination(
            icon: Badge(isLabelVisible: nbAlertes > 0, label: Text('$nbAlertes'), child: const Icon(Icons.notifications_outlined)),
            selectedIcon: Badge(isLabelVisible: nbAlertes > 0, label: Text('$nbAlertes'), child: const Icon(Icons.notifications)),
            label: 'Alertes',
          ),
        ],
      ),
    );
  }
}
