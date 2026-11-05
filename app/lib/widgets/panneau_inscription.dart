// Photo des écrans « Créer un compte » et « Créer ma ferme » (maquettes Desktop — Inscription).
import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../app/theme.dart';
import 'lepus_ui.dart';
import '../i18n/i18n.dart';

/// Photo de la maquette : l'éleveur (rejoindre) ou la grange (créer), titre en deux tons et pastilles.
class PanneauInscription extends StatelessWidget {
  const PanneauInscription({super.key, required this.rejoindre, this.compact = false});
  final bool rejoindre;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final titre1 = rejoindre ? 'Toute l\'équipe,' : 'Votre ferme,';
    final titre2 = rejoindre ? 'sur la même ferme' : 'prête en quelques minutes';
    final texte = rejoindre
        ? 'Soigneurs, gérants et vétérinaires suivent les mêmes lapins, les mêmes tâches et les mêmes alertes, chacun avec son rôle.'
        : 'Un assistant vous guide pas à pas : la ferme, les bâtiments et les cages, puis les couleurs de boucle. Vous invitez ensuite votre équipe.';
    final pastilles = rejoindre
        ? const ['Boucles et fiches', 'Tâches du jour', 'Rôles et accès']
        : const ['Ferme', 'Bâtiments et cages', 'Couleurs de boucle'];
    final marge = compact ? 20.0 : 40.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(compact ? 24 : 30),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: vertLepus2,
          boxShadow: [BoxShadow(color: Color(0x400F231B), blurRadius: 50, offset: Offset(0, 24))],
        ),
        child: Stack(fit: StackFit.expand, children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            child: SizedBox.expand(
              key: ValueKey(rejoindre),
              child: Image.asset(
                rejoindre ? 'assets/images/equipe.jpg' : 'assets/images/grange.jpg',
                fit: BoxFit.cover,
                alignment: rejoindre ? const Alignment(0.04, -0.2) : const Alignment(0.2, 0.1),
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 0.22, 0.5, 0.86],
                colors: [Color(0x8024524A), Color(0x0024524A), Color(0x0024524A), Color(0xEB10241F)],
              ),
            ),
          ),
          if (!compact)
            Positioned(
              left: 32,
              top: 30,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF4F7F5),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: const [BoxShadow(color: Color(0x2E0F231B), blurRadius: 24, offset: Offset(0, 10))],
                ),
                child: const LogoLepus(taille: 30),
              ),
            ),
          Positioned(
            left: marge,
            right: marge,
            bottom: compact ? 18 : 40,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: '$titre1\n'),
                  TextSpan(text: titre2, style: const TextStyle(color: Color(0xFFE2C98E))),
                ]),
                style: TextStyle(
                  fontSize: compact ? 26 : 46,
                  fontWeight: FontWeight.w600,
                  height: 1.08,
                  letterSpacing: compact ? -0.4 : -1,
                  color: Colors.white,
                ),
              ),
              if (!compact) ...[
                const SizedBox(height: 14),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Text(texte, style: const TextStyle(fontSize: 17, height: 1.55, color: Color(0xFFE6F0EA))),
                ),
                const SizedBox(height: 18),
                Wrap(spacing: 10, runSpacing: 10, children: [
                  for (final p in pastilles)
                    Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0x29FFFFFF),
                        borderRadius: BorderRadius.circular(17),
                        border: Border.all(color: const Color(0x59FFFFFF)),
                      ),
                      child: Text(p, style: const TextStyle(fontSize: 14, color: Colors.white)),
                    ),
                ]),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}
