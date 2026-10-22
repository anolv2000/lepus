// Choix segmentés adaptés au téléphone : pleine largeur quand la place suffit,
// défilement horizontal quand elle manque (au lieu de déborder de l'écran).
import 'package:flutter/material.dart';

class Defilant extends StatelessWidget {
  const Defilant({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, contraintes) {
        // Largeur libre (dans une Row, par exemple) : rien à adapter
        if (!contraintes.hasBoundedWidth) return child;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(constraints: BoxConstraints(minWidth: contraintes.maxWidth), child: child),
        );
      });
}
