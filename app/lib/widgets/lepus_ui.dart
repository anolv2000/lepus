// LEPUS — Briques visuelles communes (d'après les maquettes « Lepus — Application mobile ») :
// logo, cartes verre, boutons ronds, photo d'en-tête, barre de navigation flottante, tuiles.
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../app/theme.dart';

// ---------------------------------------------------------------------
// Logo « LepuS » : S doré lumineux, souligné d'une virgule
// ---------------------------------------------------------------------

class LogoLepus extends StatelessWidget {
  const LogoLepus({super.key, this.taille = 31});

  final double taille;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final sombre = Theme.of(context).brightness == Brightness.dark;
    final style = TextStyle(
      fontFamily: policeLepus,
      fontSize: taille,
      fontWeight: FontWeight.w500,
      letterSpacing: -taille * 0.016,
      height: 1.1,
      color: Theme.of(context).colorScheme.onSurface,
    );
    return Semantics(
      label: 'LEPUS',
      excludeSemantics: true,
      child: Padding(
        padding: EdgeInsets.only(right: taille * 0.42),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text('Lepu', style: style),
            Stack(clipBehavior: Clip.none, children: [
              Text('S',
                  style: style.copyWith(
                    color: t.accent,
                    shadows: sombre ? [Shadow(color: orLepus.withValues(alpha: 0.6), blurRadius: taille * 0.45)] : null,
                  )),
              Positioned(
                right: -taille * 0.39,
                bottom: -taille * 0.02,
                child: CustomPaint(size: Size(taille * 0.58, taille * 0.39), painter: _Virgule(t.accent)),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

class _Virgule extends CustomPainter {
  _Virgule(this.couleur);
  final Color couleur;

  @override
  void paint(Canvas canvas, Size size) {
    // Tracé de la maquette (boîte 18 × 12) : M1 2 C6 10, 12 11, 17 5
    final sx = size.width / 18, sy = size.height / 12;
    final chemin = Path()
      ..moveTo(1 * sx, 2 * sy)
      ..cubicTo(6 * sx, 10 * sy, 12 * sx, 11 * sy, 17 * sx, 5 * sy);
    canvas.drawPath(
      chemin,
      Paint()
        ..color = couleur
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2 * sx
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_Virgule ancien) => ancien.couleur != couleur;
}

// ---------------------------------------------------------------------
// Cartes et boutons
// ---------------------------------------------------------------------

/// Carte translucide aux grands arrondis. [surbrillance] : bordure dorée lumineuse.
class CarteVerre extends StatelessWidget {
  const CarteVerre({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.rayon = 24,
    this.surbrillance = false,
    this.onTap,
    this.marge,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double rayon;
  final bool surbrillance;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? marge;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final sombre = Theme.of(context).brightness == Brightness.dark;
    final forme = BorderRadius.circular(rayon);
    Widget contenu = Padding(padding: padding, child: child);
    if (onTap != null) contenu = InkWell(borderRadius: forme, onTap: onTap, child: contenu);
    return Container(
      margin: marge,
      decoration: BoxDecoration(
        color: surbrillance ? t.accentFond : t.verre,
        borderRadius: forme,
        border: Border.all(color: surbrillance ? t.accent : t.bordure, width: surbrillance ? 1.5 : 1),
        boxShadow: surbrillance && sombre ? [BoxShadow(color: orLepus.withValues(alpha: 0.3), blurRadius: 22)] : null,
      ),
      child: Material(type: MaterialType.transparency, child: contenu),
    );
  }
}

/// Bouton rond de 44 px (cible confortable au doigt), avec pastille de nombre facultative.
class BoutonRond extends StatelessWidget {
  const BoutonRond({
    super.key,
    required this.icone,
    required this.tooltip,
    required this.onPressed,
    this.badge = 0,
    this.accent = false,
    this.enCours = false,
  });

  final IconData icone;
  final String tooltip;
  final VoidCallback? onPressed;
  final int badge;
  final bool accent;
  final bool enCours;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final couleur = accent ? t.surAccent : Theme.of(context).colorScheme.onSurface;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: accent ? t.accentFond : t.verre,
        shape: CircleBorder(side: BorderSide(color: accent ? t.accentBordure : t.bordure)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: enCours ? null : onPressed,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: enCours
                  ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: couleur))
                  : Badge(
                      isLabelVisible: badge > 0,
                      label: Text(badge > 99 ? '99+' : '$badge'),
                      child: Icon(icone, size: 21, color: couleur),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Initiales dans un cercle cerclé d'or (profil).
class AvatarInitiales extends StatelessWidget {
  const AvatarInitiales({super.key, required this.texte});

  final String texte;

  static String initiales(String source) {
    final base = source.split('@').first;
    final mots = base.split(RegExp(r'[\s._-]+')).where((m) => m.isNotEmpty).toList();
    if (mots.isEmpty) return '?';
    if (mots.length == 1) return mots.first.substring(0, mots.first.length.clamp(1, 2)).toUpperCase();
    return (mots[0][0] + mots[1][0]).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: t.verre,
        border: Border.all(color: t.accentBordure, width: 1.5),
      ),
      child: Text(initiales(texte), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
    );
  }
}

/// Petite étiquette d'état en pilule (« Allaitante », « Rupture »…).
class PastilleStatut extends StatelessWidget {
  const PastilleStatut({super.key, required this.texte, required this.couleur});

  final String texte;
  final Color couleur;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: couleur.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: couleur.withValues(alpha: 0.5)),
        ),
        child: Text(texte, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: couleur)),
      );
}

/// Titre de section en petites capitales espacées (« TERRAIN », « GESTION »).
class TitreSection extends StatelessWidget {
  const TitreSection(this.texte, {super.key, this.padding = const EdgeInsets.fromLTRB(4, 18, 4, 10)});

  final String texte;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Text(texte.toUpperCase(),
            style: TextStyle(
              fontSize: 12,
              letterSpacing: 1.6,
              fontWeight: FontWeight.w500,
              color: Theme.of(context).colorScheme.onSurface,
            )),
      );
}

// ---------------------------------------------------------------------
// Photo d'en-tête fondue dans le fond
// ---------------------------------------------------------------------

class FondPhoto extends StatelessWidget {
  const FondPhoto({super.key, required this.image, this.hauteur = 420, this.alignement = Alignment.center});

  final String image;
  final double hauteur;
  final Alignment alignement;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final sombre = Theme.of(context).brightness == Brightness.dark;
    final f = t.fond;
    final voile = sombre
        ? [f.withValues(alpha: 0.55), f.withValues(alpha: 0.1), f.withValues(alpha: 0.18), f.withValues(alpha: 0.8), f]
        : [f.withValues(alpha: 0.82), f.withValues(alpha: 0.6), f.withValues(alpha: 0.66), f.withValues(alpha: 0.92), f];
    return ExcludeSemantics(
      child: SizedBox(
        height: hauteur,
        width: double.infinity,
        child: Stack(fit: StackFit.expand, children: [
          Image.asset(
            image,
            fit: BoxFit.cover,
            alignment: alignement,
            errorBuilder: (context, erreur, pile) => const SizedBox.shrink(),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: voile,
                stops: const [0, 0.28, 0.5, 0.78, 1],
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Barre de navigation flottante (téléphone)
// ---------------------------------------------------------------------

class EntreeBarre {
  const EntreeBarre(this.route, this.libelle, this.icone);
  final String route;
  final String libelle;
  final IconData icone;
}

/// Les cinq entrées de la barre du bas ; toute autre rubrique s'ouvre depuis « Menu ».
const entreesBarre = <EntreeBarre>[
  EntreeBarre('/accueil', 'Aujourd\'hui', Icons.calendar_today_outlined),
  EntreeBarre('/reproducteurs', 'Cheptel', Icons.pets_outlined),
  EntreeBarre('/reproduction', 'Reproduction', Icons.favorite_border),
  EntreeBarre('/portees', 'Portées', Icons.child_friendly_outlined),
  EntreeBarre('/menu', 'Menu', Icons.grid_view_rounded),
];

/// Entrée active de la barre pour une rubrique (« Menu » pour les autres rubriques).
int indexBarre(String route) {
  final i = entreesBarre.indexWhere((e) => e.route == route);
  return i < 0 ? entreesBarre.length - 1 : i;
}

class BarreNavigation extends StatelessWidget {
  const BarreNavigation({super.key, required this.routeActive, required this.onChoix});

  final String routeActive;
  final ValueChanged<String> onChoix;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final actif = indexBarre(routeActive);
    final forme = BorderRadius.circular(28);
    return Semantics(
      container: true,
      label: 'Navigation principale',
      child: ClipRRect(
        borderRadius: forme,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            height: 70,
            decoration: BoxDecoration(color: t.barre, borderRadius: forme, border: Border.all(color: t.bordure)),
            child: Material(
              type: MaterialType.transparency,
              child: Row(children: [
                for (var i = 0; i < entreesBarre.length; i++)
                  Expanded(
                    child: _EntreeBarre(
                      entree: entreesBarre[i],
                      actif: i == actif,
                      onTap: () => onChoix(entreesBarre[i].route),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _EntreeBarre extends StatelessWidget {
  const _EntreeBarre({required this.entree, required this.actif, required this.onTap});

  final EntreeBarre entree;
  final bool actif;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final couleur = actif ? t.accent : t.texteDiscret;
    return Semantics(
      button: true,
      selected: actif,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            height: 58,
            decoration: BoxDecoration(
              color: actif ? t.accentFond.withValues(alpha: 0.6) : null,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(entree.icone, size: 22, color: couleur),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(entree.libelle,
                    maxLines: 1,
                    style: TextStyle(fontSize: 11, color: couleur, fontWeight: actif ? FontWeight.w500 : FontWeight.w400)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Tuile du Menu
// ---------------------------------------------------------------------

class TuileMenu extends StatelessWidget {
  const TuileMenu({
    super.key,
    required this.icone,
    required this.libelle,
    required this.onTap,
    this.actif = false,
    this.badge = 0,
  });

  final IconData icone;
  final String libelle;
  final VoidCallback onTap;
  final bool actif;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final couleur = actif ? t.accent : t.texteDoux;
    final forme = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: actif ? t.accentBordure : t.bordure),
    );
    return Material(
      color: actif ? t.accentFond : t.verre,
      shape: forme,
      child: InkWell(
        customBorder: forme,
        onTap: onTap,
        child: Stack(children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icone, size: 24, color: couleur),
                const SizedBox(height: 8),
                Text(libelle,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, height: 1.2, color: couleur, fontWeight: actif ? FontWeight.w500 : FontWeight.w400)),
              ]),
            ),
          ),
          if (badge > 0)
            Positioned(
              top: 8,
              right: 8,
              child: Container(
                constraints: const BoxConstraints(minWidth: 20),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: orLepus, borderRadius: BorderRadius.circular(9)),
                child: Text(badge > 99 ? '99+' : '$badge',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xFF1A1712))),
              ),
            ),
        ]),
      ),
    );
  }
}
