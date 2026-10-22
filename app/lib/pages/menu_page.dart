import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/apparence.dart';
import '../app/menu.dart';
import '../app/session.dart';
import '../app/theme.dart';
import '../data/depots.dart';
import '../data/regroupement.dart';
import '../widgets/defilant.dart';
import '../widgets/etats.dart';
import '../widgets/lepus_ui.dart';

/// « Menu » : la ferme, toutes les rubriques en tuiles (Terrain, Gestion…), l'apparence et le compte.
class MenuPage extends ConsumerWidget {
  const MenuPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final ferme = session.ferme;
    if (ferme == null) return const SizedBox.shrink();
    final t = context.tons;
    final nbAlertes = ref.watch(alertesProvider(ferme.id)).maybeWhen(data: (l) => l.length, orElse: () => 0);
    final apparence = ref.watch(apparenceProvider);

    final sections = <String, List<Rubrique>>{};
    for (final r in rubriquesPour(ferme.role)) {
      sections.putIfAbsent(r.section, () => []).add(r);
    }

    void changerDeFerme() {
      session.choisirFerme(null);
      context.go('/fermes');
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        CarteVerre(
          padding: const EdgeInsets.all(12),
          rayon: 26,
          child: Row(children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                color: t.accentFond.withValues(alpha: 0.5),
                border: Border.all(color: t.accentBordure),
              ),
              child: Icon(Icons.agriculture_outlined, color: t.accent, size: 30),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(ferme.nom, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500, height: 1.25)),
                const SizedBox(height: 3),
                Text(ferme.libelleRole, style: TextStyle(fontSize: 13, color: t.accent)),
              ]),
            ),
            IconButton(
              tooltip: 'Changer de ferme',
              onPressed: changerDeFerme,
              icon: Icon(Icons.unfold_more, color: t.texteDoux),
            ),
          ]),
        ),
        for (final entree in sections.entries) ...[
          TitreSection(entree.key),
          LayoutBuilder(builder: (context, contraintes) {
            final colonnes = contraintes.maxWidth >= 640 ? 6 : 4;
            return GridView.count(
              crossAxisCount: colonnes,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: ((contraintes.maxWidth - 10 * (colonnes - 1)) / colonnes) / 84,
              children: [
                for (final r in entree.value)
                  TuileMenu(
                    icone: r.icone,
                    libelle: r.court,
                    badge: r.route == '/alertes' ? nbAlertes : 0,
                    onTap: () => context.go(r.route),
                  ),
              ],
            );
          }),
        ],
        const TitreSection('Apparence'),
        Defilant(
          child: SegmentedButton<Apparence>(
            segments: [
              for (final a in Apparence.values)
                ButtonSegment(
                  value: a,
                  icon: Icon(a.icone),
                  label: Text(a == Apparence.automatique ? 'Auto' : a.libelle),
                  tooltip: a.libelle,
                ),
            ],
            selected: {apparence},
            showSelectedIcon: false,
            onSelectionChanged: (s) async {
              try {
                await ref.read(apparenceProvider.notifier).choisir(s.first);
              } catch (e) {
                if (context.mounted) {
                  afficherMessage(context, 'Apparence appliquée, mais non enregistrée dans votre compte : ${messageLisible(e)}');
                }
              }
            },
          ),
        ),
        const TitreSection('Compte'),
        CarteVerre(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(session.utilisateur?.email ?? ''),
            ),
            Divider(indent: 16, endIndent: 16, color: t.bordure),
            ListTile(
              leading: const Icon(Icons.swap_horiz),
              title: const Text('Changer de ferme'),
              onTap: changerDeFerme,
            ),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Se déconnecter'),
              onTap: () => session.deconnecter(),
            ),
          ]),
        ),
      ],
    );
  }
}

