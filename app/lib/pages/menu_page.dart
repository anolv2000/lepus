import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/apparence.dart';
import '../app/langue.dart';
import '../app/menu.dart';
import '../app/session.dart';
import '../app/theme.dart';
import '../data/depots.dart';
import '../data/regroupement.dart';
import '../widgets/defilant.dart';
import '../widgets/etats.dart';
import '../widgets/lepus_ui.dart';
import '../i18n/i18n.dart';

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
    final langue = ref.watch(langueProvider);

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
        // Carte vedette de la ferme (maquette « v2 — Menu »)
        CarteVedette(
          image: 'assets/images/tablette.jpg',
          hauteur: 110,
          largeurPhoto: 0.5,
          alignementPhoto: const Alignment(0, -0.2),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(ferme.nom,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, height: 1.2, color: Colors.white)),
                const SizedBox(height: 4),
                Text(ferme.libelleRole, style: const TextStyle(fontSize: 13, color: Color(0xFFE2C98E))),
              ]),
            ),
            IconButton(
              tooltip: tr('Changer de ferme'),
              onPressed: changerDeFerme,
              style: IconButton.styleFrom(backgroundColor: const Color(0x33FFFFFF)),
              icon: const Icon(Icons.unfold_more, color: Colors.white),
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
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: ((contraintes.maxWidth - 8 * (colonnes - 1)) / colonnes) / 82,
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
                  tooltip: tr(a.libelle),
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
        const TitreSection('Langue'),
        Defilant(
          child: SegmentedButton<Langue>(
            segments: [
              for (final l in Langue.values)
                ButtonSegment(value: l, icon: const Icon(Icons.translate), label: Text(l.libelle)),
            ],
            selected: {langue},
            showSelectedIcon: false,
            onSelectionChanged: (s) async {
              try {
                await ref.read(langueProvider.notifier).choisir(s.first);
              } catch (e) {
                if (context.mounted) {
                  afficherMessage(context, 'Langue appliquée, mais non enregistrée dans votre compte : ${messageLisible(e)}');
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

