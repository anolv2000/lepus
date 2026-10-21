import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/session.dart';
import '../data/depots.dart';
import '../data/modeles.dart';
import '../data/regroupement.dart';
import '../widgets/etats.dart';

/// Choix de la ferme (un utilisateur peut travailler pour plusieurs fermes).
class FermesPage extends ConsumerWidget {
  const FermesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final fermes = ref.watch(mesFermesProvider);

    void ouvrir(MaFerme f) {
      session.choisirFerme(f);
      context.go('/accueil');
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mes fermes'),
        actions: [
          IconButton(
            tooltip: 'Se déconnecter',
            icon: const Icon(Icons.logout),
            onPressed: () => session.deconnecter(),
          ),
        ],
      ),
      body: fermes.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(mesFermesProvider)),
        data: (liste) {
          if (liste.length == 1 && session.ferme == null) {
            // Une seule ferme : on l'ouvre directement
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) ouvrir(liste.first);
            });
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (liste.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text('Vous n\'êtes membre d\'aucune ferme. Créez la vôtre, ou demandez au '
                      'propriétaire de votre ferme de vous ajouter avec votre adresse e-mail.'),
                ),
              for (final f in liste)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.agriculture),
                    title: Text(f.nom),
                    subtitle: Text([f.localite, f.libelleRole].whereType<String>().join(' · ')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => ouvrir(f),
                  ),
                ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Créer une ferme'),
                onPressed: () => _creerFerme(context, ref),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _creerFerme(BuildContext context, WidgetRef ref) async {
    final nom = TextEditingController();
    final localite = TextEditingController();
    final valide = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nouvelle ferme'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: nom, decoration: const InputDecoration(labelText: 'Nom de la ferme'), autofocus: true),
          const SizedBox(height: 12),
          TextField(controller: localite, decoration: const InputDecoration(labelText: 'Localité')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Créer')),
        ],
      ),
    );
    if (valide != true || nom.text.trim().isEmpty) return;
    final client = ref.read(supabaseProvider);
    final meta = client.auth.currentUser?.userMetadata ?? const {};
    try {
      await creerFerme(
        client,
        nomFerme: nom.text.trim(),
        localite: localite.text.trim().isEmpty ? null : localite.text.trim(),
        nom: meta['nom'] as String?,
        prenom: meta['prenom'] as String?,
      );
      ref.invalidate(mesFermesProvider);
      if (context.mounted) afficherMessage(context, 'Ferme créée : vous en êtes le propriétaire.');
    } catch (e) {
      if (context.mounted) afficherMessage(context, messageLisible(e), erreur: true);
    }
  }
}
