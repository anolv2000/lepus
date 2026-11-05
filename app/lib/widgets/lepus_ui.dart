// LEPUS — Briques visuelles communes, d'après les maquettes du canevas :
// sombre = noir et or ; clair = Lepus v2 (crème et vert), en 4 formats
// (téléphone, tablette, laptop, desktop).
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../app/theme.dart';
import '../i18n/i18n.dart';

// ---------------------------------------------------------------------
// Formats d'écran
// ---------------------------------------------------------------------

/// Les 4 formats des maquettes v2.
enum FormatEcran { telephone, tablette, laptop, desktop }

/// Format selon la largeur (maquettes : 390, 1180, 1440, 1920) :
/// < 700 téléphone, < 1280 tablette, < 1700 laptop, sinon desktop.
FormatEcran formatDe(double largeur) => largeur < 700
    ? FormatEcran.telephone
    : largeur < 1280
        ? FormatEcran.tablette
        : largeur < 1700
            ? FormatEcran.laptop
            : FormatEcran.desktop;

extension FormatDuContexte on BuildContext {
  FormatEcran get format => formatDe(MediaQuery.sizeOf(this).width);
  bool get estSombre => Theme.of(this).brightness == Brightness.dark;

  /// Laptop ou desktop (maquettes v2 « L2 » et « D2 » : même contenu, bandeaux et barres d'outils).
  bool get grandEcran => format == FormatEcran.laptop || format == FormatEcran.desktop;
}

/// Ombres douces des cartes v2 (rien en sombre).
List<BoxShadow>? ombreCarte(BuildContext context, {double flou = 26, double y = 10}) =>
    context.estSombre ? null : [BoxShadow(color: context.tons.ombre, blurRadius: flou, offset: Offset(0, y))];

/// Halo lumineux des éléments choisis (vert vif et ombre nuit en clair, or en sombre).
List<BoxShadow> halo(BuildContext context, {Color? couleur}) {
  if (!context.estSombre && couleur == null) {
    return const [
      BoxShadow(color: Color(0x407BE08A), blurRadius: 12),
      BoxShadow(color: Color(0x3810241F), blurRadius: 18, offset: Offset(0, 8)),
    ];
  }
  final c = couleur ?? (context.estSombre ? orLepus : vertLepus2);
  return [
    BoxShadow(color: c.withValues(alpha: context.estSombre ? 0.3 : 0.35), blurRadius: 12),
    BoxShadow(color: c.withValues(alpha: context.estSombre ? 0.15 : 0.2), blurRadius: 28),
  ];
}

// ---------------------------------------------------------------------
// Logo « LepuS »
// ---------------------------------------------------------------------

class LogoLepus extends StatelessWidget {
  const LogoLepus({super.key, this.taille = 31, this.surVert = false});

  final double taille;

  /// Posé sur un aplat vert (bandeau laptop, accueil) : lettres crème, S doré clair.
  final bool surVert;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final sombre = context.estSombre;
    final style = TextStyle(
      fontFamily: policeLepus,
      fontSize: taille,
      fontWeight: sombre ? FontWeight.w500 : FontWeight.w600,
      letterSpacing: -taille * 0.02,
      height: 1.1,
      color: surVert ? Colors.white : Theme.of(context).colorScheme.onSurface,
    );
    final couleurS = surVert ? const Color(0xFFE2C98E) : t.logoS;
    return Semantics(
      label: tr('LEPUS'),
      excludeSemantics: true,
      child: Padding(
        padding: EdgeInsets.zero,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text('Lepu', style: style),
            // S doré, sans queue, dans les deux thèmes (léger halo en sombre)
            Text('S',
                style: style.copyWith(
                  color: couleurS,
                  shadows: sombre ? [Shadow(color: orLepus.withValues(alpha: 0.6), blurRadius: taille * 0.45)] : null,
                )),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Cartes et boutons
// ---------------------------------------------------------------------

/// Carte : blanche et ombrée en clair (v2), translucide en sombre.
/// [surbrillance] : élément mis en avant (vert lumineux en clair, or en sombre).
class CarteVerre extends StatelessWidget {
  const CarteVerre({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.rayon = 22,
    this.surbrillance = false,
    this.onTap,
    this.marge,
    this.couleur,
    this.nuit = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double rayon;
  final bool surbrillance;

  /// Clair (v2) : carte mise en avant en vert nuit, textes blancs (tâches du jour).
  /// Sinon, une carte mise en avant reste blanche, cerclée de vert vif.
  final bool nuit;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? marge;

  /// Teinte de mise en avant (ex. terre cuite pour un sevrage) ; vert ou or par défaut.
  final Color? couleur;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final sombre = context.estSombre;
    final forme = BorderRadius.circular(rayon);
    Widget contenu = Padding(padding: padding, child: child);
    if (onTap != null) contenu = InkWell(borderRadius: forme, onTap: onTap, child: contenu);
    final Color fond;
    final Border? bord;
    final List<BoxShadow>? ombres;
    if (surbrillance) {
      final enNuit = !sombre && couleur == null && nuit;
      fond = couleur != null
          ? couleur!.withValues(alpha: sombre ? 0.22 : 0.16)
          : (sombre || enNuit ? t.accentFond : t.verre);
      bord = Border.all(
          color: sombre ? (couleur ?? t.accent) : (couleur == null ? t.accentBordure : const Color(0xF2FFFFFF)), width: sombre ? 1.5 : 1);
      ombres = halo(context, couleur: couleur);
      if (enNuit) contenu = SurNuit(child: contenu);
    } else {
      fond = t.verre;
      bord = sombre ? Border.all(color: t.bordure) : null;
      ombres = ombreCarte(context);
    }
    return Container(
      margin: marge,
      decoration: BoxDecoration(color: fond, borderRadius: forme, border: bord, boxShadow: ombres),
      child: Material(type: MaterialType.transparency, child: contenu),
    );
  }
}

/// Contenu posé sur le vert nuit (cartes mises en avant, cadre) : textes blancs, accent vert vif.
class SurNuit extends StatelessWidget {
  const SurNuit({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (theme.brightness == Brightness.dark) return child;
    final t = context.tons;
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(onSurface: Colors.white, onSurfaceVariant: const Color(0xCCFFFFFF), primary: vertVif),
        iconTheme: theme.iconTheme.copyWith(color: Colors.white),
        textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: vertVif)),
        extensions: [
          t.copyWith(
            accent: vertVif,
            verre: const Color(0x14FFFFFF),
            bordure: const Color(0x24FFFFFF),
            texteDoux: const Color(0xD9FFFFFF),
            texteDiscret: const Color(0xB3FFFFFF),
          ),
        ],
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: IconTheme.merge(data: const IconThemeData(color: Colors.white), child: child),
      ),
    );
  }
}

/// Bouton rond de 44 px, avec pastille de nombre facultative.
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
    final sombre = context.estSombre;
    final couleur = accent ? t.surAccent : (sombre ? Theme.of(context).colorScheme.onSurface : vertLepus2);
    return Tooltip(
      message: tr(tooltip),
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: accent ? halo(context) : ombreCarte(context, flou: 16, y: 6),
        ),
        child: Material(
          color: accent ? t.accentFond : (sombre ? t.verre : Colors.white),
          shape: CircleBorder(
            side: BorderSide(color: accent ? t.accentBordure : (sombre ? t.bordure : Colors.transparent)),
          ),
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
      ),
    );
  }
}

/// Initiales dans un cercle (profil) : cerclé d'or en sombre, vert lumineux en clair.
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
    final sombre = context.estSombre;
    return Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: sombre ? t.verre : t.accentFond,
        border: Border.all(color: t.accentBordure, width: sombre ? 1.5 : 1),
        boxShadow: sombre ? null : halo(context),
      ),
      child: Text(initiales(texte),
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: sombre ? null : t.surAccent)),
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
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: couleur.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(14),
          border: context.estSombre ? Border.all(color: couleur.withValues(alpha: 0.5)) : null,
        ),
        child: Text(texte, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: couleur)),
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
              fontWeight: FontWeight.w600,
              color: context.estSombre ? Theme.of(context).colorScheme.onSurface : context.tons.texteDiscret,
            )),
      );
}

/// Titre v2 en deux tons : « À faire » + « aujourd'hui » (en vert ou en or).
class TitreDeuxTons extends StatelessWidget {
  const TitreDeuxTons(this.debut, this.fin, {super.key, this.taille = 18});

  final String debut;
  final String fin;
  final double taille;

  @override
  Widget build(BuildContext context) {
    // Traduit la phrase entière (l'ordre des mots change en anglais), puis colore le dernier mot.
    var (premier, dernier) = (debut, fin);
    if (langueActive != Langue.fr) {
      final phrase = traduire('$debut $fin');
      final i = phrase.lastIndexOf(' ');
      if (phrase != '$debut $fin' && i > 0) {
        (premier, dernier) = (phrase.substring(0, i), phrase.substring(i + 1));
      }
    }
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: '$premier '),
        TextSpan(text: dernier, style: TextStyle(color: context.tons.accent)),
      ]),
      style: TextStyle(fontSize: taille, fontWeight: FontWeight.w600, letterSpacing: -0.3),
    );
  }
}

/// Bulle ronde d'icône (vert pâle en clair).
class BulleIcone extends StatelessWidget {
  const BulleIcone({super.key, required this.icone, this.taille = 36, this.couleur, this.fond});

  final IconData icone;
  final double taille;
  final Color? couleur;
  final Color? fond;

  @override
  Widget build(BuildContext context) => Container(
        width: taille,
        height: taille,
        decoration: BoxDecoration(shape: BoxShape.circle, color: fond ?? context.tons.pale),
        child: Icon(icone, size: taille * 0.52, color: couleur ?? context.tons.accent),
      );
}

// ---------------------------------------------------------------------
// Photo d'en-tête fondue dans le fond (thème sombre)
// ---------------------------------------------------------------------

class FondPhoto extends StatelessWidget {
  const FondPhoto({super.key, required this.image, this.hauteur = 420, this.alignement = Alignment.center});

  final String image;
  final double hauteur;
  final Alignment alignement;

  @override
  Widget build(BuildContext context) {
    final f = context.tons.fond;
    // Voile vertical (haut lisible, bas fondu) et voile latéral depuis la gauche (titres, cartes).
    final voile = [f.withValues(alpha: 0.62), f.withValues(alpha: 0.3), f.withValues(alpha: 0.5), f.withValues(alpha: 0.88), f];
    final lateral = [f.withValues(alpha: 0.78), f.withValues(alpha: 0.45), f.withValues(alpha: 0)];
    return ExcludeSemantics(
      child: SizedBox(
        height: hauteur,
        width: double.infinity,
        child: Stack(fit: StackFit.expand, children: [
          Image.asset(image, fit: BoxFit.cover, alignment: alignement, errorBuilder: (context, erreur, pile) => const SizedBox.shrink()),
          DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: lateral, stops: const [0, 0.55, 0.9]))),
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

/// Disque décoratif en haut à droite (v2, thème clair).
class DisqueDecor extends StatelessWidget {
  const DisqueDecor({super.key, this.taille = 300});
  final double taille;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: taille,
          height: taille,
          // Clair (v2) : halo vert vif qui s'efface vers le bord
          decoration: context.estSombre
              ? BoxDecoration(shape: BoxShape.circle, color: context.tons.pale)
              : const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [Color(0x4D7BE08A), Color(0x007BE08A)]),
                ),
        ),
      );
}

/// Carte vedette v2 : aplat vert (or foncé en sombre) avec une photo fondue à droite.
class CarteVedette extends StatelessWidget {
  const CarteVedette({
    super.key,
    required this.image,
    required this.child,
    this.hauteur = 172,
    this.largeurPhoto = 0.58,
    this.alignementPhoto = const Alignment(0.56, -0.1),
  });

  final String image;
  final Widget child;
  final double hauteur;
  final double largeurPhoto;
  final Alignment alignementPhoto;

  @override
  Widget build(BuildContext context) {
    final sombre = context.estSombre;
    // Clair (v2) : dégradé sapin → nuit, photo fondue dans un vert profond
    final fond = sombre ? context.tons.heros : const Color(0xFF163A31);
    return Container(
      height: hauteur,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: sombre ? fond : null,
        gradient: sombre ? null : const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [sapinLepus, nuitLepus]),
        borderRadius: BorderRadius.circular(22),
        boxShadow: sombre ? null : const [BoxShadow(color: Color(0x4710241F), blurRadius: 34, offset: Offset(0, 16))],
      ),
      child: Stack(fit: StackFit.expand, children: [
        Align(
          alignment: Alignment.centerRight,
          child: FractionallySizedBox(
            widthFactor: largeurPhoto,
            heightFactor: 1,
            child: ExcludeSemantics(
              child: Image.asset(image, fit: BoxFit.cover, alignment: alignementPhoto,
                  errorBuilder: (context, erreur, pile) => const SizedBox.shrink()),
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [fond, fond, fond.withValues(alpha: 0)], stops: const [0, 0.42, 0.74]),
          ),
        ),
        Padding(padding: const EdgeInsets.all(20), child: child),
      ]),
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
    final sombre = context.estSombre;
    final actif = indexBarre(routeActive);
    final forme = BorderRadius.circular(sombre ? 28 : 24);
    final barre = Container(
      height: sombre ? 70 : 68,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: sombre ? t.barre : null,
        gradient: sombre ? null : degradeNuit,
        borderRadius: forme,
        border: sombre ? Border.all(color: t.bordure) : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Row(children: [
          for (var i = 0; i < entreesBarre.length; i++)
            Expanded(
              child: _EntreeBarre(entree: entreesBarre[i], actif: i == actif, onTap: () => onChoix(entreesBarre[i].route)),
            ),
        ]),
      ),
    );
    return Semantics(
      container: true,
      label: tr('Navigation principale'),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: forme,
          boxShadow: sombre ? null : const [BoxShadow(color: Color(0x4D10241F), blurRadius: 34, offset: Offset(0, 14))],
        ),
        child: ClipRRect(
          borderRadius: forme,
          child: sombre ? BackdropFilter(filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20), child: barre) : barre,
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
    final sombre = context.estSombre;
    final couleur = actif ? (sombre ? t.accent : vertVif) : (sombre ? t.texteDiscret : const Color(0xB8FFFFFF));
    return Semantics(
      button: true,
      selected: actif,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Container(
            height: 54,
            decoration: actif
                ? BoxDecoration(
                    color: sombre ? t.accentFond.withValues(alpha: 0.6) : const Color(0x1FFFFFFF),
                    borderRadius: BorderRadius.circular(18),
                    border: sombre ? null : Border.all(color: const Color(0x667BE08A)),
                    boxShadow: sombre ? null : const [BoxShadow(color: Color(0x4D7BE08A), blurRadius: 12)],
                  )
                : null,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(entree.icone, size: 21, color: couleur),
              const SizedBox(height: 3),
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
// Onglets des modules (laptop, desktop) et lien de navigation (tablette)
// ---------------------------------------------------------------------

/// Pilule de module : vert lumineux si active, blanc translucide sinon.
class PiluleModule extends StatelessWidget {
  const PiluleModule({super.key, required this.libelle, required this.icone, required this.actif, required this.onTap, this.badge = 0});

  final String libelle;
  final IconData icone;
  final bool actif;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final sombre = context.estSombre;
    final couleur = actif ? t.surAccent : (sombre ? t.texteDoux : const Color(0xFF3E4A44));
    final forme = BorderRadius.circular(12);
    return Semantics(
      button: true,
      selected: actif,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: forme,
          boxShadow: actif ? halo(context) : null,
        ),
        child: Material(
          color: actif ? t.accentFond : (sombre ? t.verre : const Color(0x8CFFFFFF)),
          shape: RoundedRectangleBorder(
            borderRadius: forme,
            side: BorderSide(color: actif ? t.accentBordure : (sombre ? t.bordure : const Color(0xF2FFFFFF))),
          ),
          child: InkWell(
            borderRadius: forme,
            onTap: onTap,
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icone, size: 18, color: actif ? t.surAccent : t.accent),
                const SizedBox(width: 8),
                Text(libelle, style: TextStyle(fontSize: 14, color: couleur, fontWeight: actif ? FontWeight.w600 : FontWeight.w400)),
                if (badge > 0) ...[
                  const SizedBox(width: 6),
                  Badge(label: Text(badge > 99 ? '99+' : '$badge')),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Tuile du Menu (téléphone)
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
    final sombre = context.estSombre;
    final couleur = actif ? (sombre ? t.accent : t.surAccent) : (sombre ? t.texteDoux : const Color(0xFF3E4A44));
    final forme = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: actif ? t.accentBordure : (sombre ? t.bordure : Colors.transparent)),
    );
    return Container(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), boxShadow: ombreCarte(context, flou: 16, y: 6)),
      child: Material(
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
                  if (sombre) Icon(icone, size: 24, color: couleur) else BulleIcone(icone: icone),
                  const SizedBox(height: 7),
                  Text(libelle,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, height: 1.2, color: couleur, fontWeight: sombre ? FontWeight.w400 : FontWeight.w500)),
                ]),
              ),
            ),
            if (badge > 0)
              Positioned(
                top: 6,
                right: 6,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 20),
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: Theme.of(context).badgeTheme.backgroundColor ?? orLepus,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(badge > 99 ? '99+' : '$badge',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).badgeTheme.textColor ?? const Color(0xFF1A1712),
                      )),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Briques des écrans de rubrique (maquettes v2, 4 formats)
// ---------------------------------------------------------------------

/// Marge horizontale du contenu selon le format (20 téléphone, 34 tablette, 32 laptop et desktop).
double margeContenu(BuildContext context) => switch (context.format) {
      FormatEcran.telephone => 20,
      FormatEcran.tablette => 34,
      _ => 32,
    };

/// Bandeau d'une rubrique : carte vedette (photo) et, à partir de la tablette,
/// une carte de chiffres clés à côté.
class BandeauRubrique extends StatelessWidget {
  const BandeauRubrique({
    super.key,
    required this.image,
    required this.surtitre,
    required this.titre,
    this.ligne,
    this.chiffres = const [],
    this.alignementPhoto = const Alignment(0, -0.3),
  });

  final String image;
  final String surtitre;
  final String titre;
  final String? ligne;

  /// (valeur, libellé) affichés à côté de la carte sur les grands écrans.
  final List<(String, String)> chiffres;
  final Alignment alignementPhoto;

  @override
  Widget build(BuildContext context) {
    final large = context.format != FormatEcran.telephone;
    final t = context.tons;
    final vedette = CarteVedette(
      image: image,
      hauteur: large ? 130 : 132,
      largeurPhoto: 0.55,
      alignementPhoto: alignementPhoto,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
        Text(surtitre, style: TextStyle(fontSize: 13, color: context.estSombre ? const Color(0xFFCFE3D7) : vertVif)),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(titre, maxLines: 1, style: const TextStyle(fontSize: 30, height: 1.05, fontWeight: FontWeight.w700, color: Colors.white)),
        ),
        if (ligne != null) ...[
          const SizedBox(height: 4),
          Text(ligne!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: Color(0xFFE6F0EA))),
        ],
      ]),
    );
    if (!large || chiffres.isEmpty) return vedette;
    return Row(children: [
      Expanded(flex: 13, child: vedette),
      const SizedBox(width: 14),
      Expanded(
        flex: 10,
        child: SizedBox(
          height: 130,
          child: CarteVerre(
            rayon: 20,
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(children: [
              for (var i = 0; i < chiffres.length; i++)
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      border: i < chiffres.length - 1 ? Border(right: BorderSide(color: t.bordure)) : null,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(chiffres[i].$1, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600, color: t.accent)),
                      ),
                      const SizedBox(height: 2),
                      Text(chiffres[i].$2,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, height: 1.25, color: t.texteDiscret)),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      ),
    ]);
  }
}

/// Éléments en 1 colonne (étroit) ou 2 colonnes (à partir de 640 px de large).
class GrilleAdaptative extends StatelessWidget {
  const GrilleAdaptative({super.key, required this.children, this.espacement = 8, this.largeurMin = 640});

  final List<Widget> children;
  final double espacement;
  final double largeurMin;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, contraintes) {
        if (contraintes.maxWidth < largeurMin) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(height: espacement), children[i]],
          ]);
        }
        final largeur = (contraintes.maxWidth - espacement) / 2;
        return Wrap(spacing: espacement, runSpacing: espacement, children: [
          for (final c in children) SizedBox(width: largeur, child: c),
        ]);
      });
}

/// Ligne v2 : bulle colorée, titre, détail, alerte facultative, action à droite.
class LigneV2 extends StatelessWidget {
  const LigneV2({
    super.key,
    required this.titre,
    this.icone,
    this.texteBulle,
    this.couleur,
    this.sousTitre,
    this.alerte,
    this.couleurAlerte,
    this.trailing,
    this.onTap,
    this.image,
  });

  final String titre;
  final IconData? icone;

  /// Texte court dans la bulle à la place de l'icône (ex. effectif d'un lot).
  final String? texteBulle;
  final Color? couleur;
  final String? sousTitre;
  final String? alerte;
  final Color? couleurAlerte;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Image ronde à la place de l'icône (ex. logo d'une ferme) ; l'icône reste affichée si l'image échoue.
  final ImageProvider? image;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final c = couleur ?? t.accent;
    return CarteVerre(
      rayon: 16,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: c.withValues(alpha: context.estSombre ? 0.18 : 0.12)),
            clipBehavior: image != null ? Clip.antiAlias : Clip.none,
            child: image != null
                ? Image(
                    image: image!,
                    width: 42,
                    height: 42,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Icon(icone ?? Icons.circle_outlined, size: 19, color: c),
                  )
                : texteBulle != null
                    ? Text(texteBulle!, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c))
                    : Icon(icone ?? Icons.circle_outlined, size: 19, color: c),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(titre, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              if (sousTitre != null && sousTitre!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(sousTitre!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: t.texteDiscret)),
              ],
              if (alerte != null && alerte!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(alerte!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: couleurAlerte ?? couleurV2(context, TonV2.terre))),
              ],
            ]),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ]),
      ),
    );
  }
}

/// Bouton d'action compact d'une ligne (Sevrer, Peser…).
class BoutonAction extends StatelessWidget {
  const BoutonAction({super.key, required this.libelle, required this.onPressed});

  final String libelle;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 16)),
        onPressed: onPressed,
        child: Text(libelle, style: const TextStyle(fontSize: 14)),
      );
}

/// Tons d'état des maquettes v2.
enum TonV2 { vert, bleu, terre, or, rouge, neutre }

/// Couleur d'un ton v2 (texte et icône), adaptée au thème.
Color couleurV2(BuildContext context, TonV2 ton) {
  final sombre = context.estSombre;
  return switch (ton) {
    TonV2.vert => sombre ? orLepus : vertLepus2,
    TonV2.bleu => sombre ? const Color(0xFFB5CEFF) : const Color(0xFF2F5FB8),
    TonV2.terre => sombre ? const Color(0xFFF0B48A) : const Color(0xFF8E5228),
    TonV2.or => sombre ? const Color(0xFFE9CF98) : const Color(0xFF7E5A0C),
    TonV2.rouge => sombre ? const Color(0xFFF28B82) : const Color(0xFFB23E2C),
    TonV2.neutre => sombre ? const Color(0xFFCFC5B4) : const Color(0xFF4E5A54),
  };
}

/// Champ de recherche v2 (pilule cerclée de vert).
class ChampRecherche extends StatelessWidget {
  const ChampRecherche({super.key, required this.indication, required this.onChanged});

  final String indication;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final bord = OutlineInputBorder(
      borderRadius: BorderRadius.circular(23),
      borderSide: BorderSide(color: context.estSombre ? t.bordure : vertLepus2, width: 1.5),
    );
    return TextField(
      onChanged: onChanged,
      decoration: InputDecoration(
        isDense: true,
        hintText: indication,
        prefixIcon: Icon(Icons.search, color: t.accent),
        filled: true,
        fillColor: context.estSombre ? t.verre : const Color(0x8CFFFFFF),
        border: bord,
        enabledBorder: bord,
        focusedBorder: bord.copyWith(borderSide: BorderSide(color: t.accent, width: 2)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Écrans v2 (maquettes du 22/10) : actions, bandeau desktop, chiffres,
// onglets en pilule, barre recherche + onglets
// ---------------------------------------------------------------------

/// Actions principales d'une rubrique (« Servir des aliments », « Saillie »…) :
/// à droite sur grand écran, pleine largeur sur téléphone.
class ActionsRubrique extends StatelessWidget {
  const ActionsRubrique({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    if (context.format == FormatEcran.telephone) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: children[i])],
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Align(alignment: Alignment.centerRight, child: Wrap(spacing: 10, runSpacing: 10, children: children)),
    );
  }
}

/// Chiffre clé (valeur en couleur, libellé discret).
class ChiffreCle {
  const ChiffreCle(this.valeur, this.libelle, {this.couleur});
  final String valeur;
  final String libelle;
  final Color? couleur;
}

/// Carte de chiffres clés sur une ligne, séparés par de fins traits.
class CarteChiffres extends StatelessWidget {
  const CarteChiffres(this.chiffres, {super.key, this.hauteur, this.taille = 26});

  final List<ChiffreCle> chiffres;
  final double? hauteur;
  final double taille;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return SizedBox(
      height: hauteur,
      child: CarteVerre(
        rayon: 20,
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(children: [
          for (var i = 0; i < chiffres.length; i++)
            Expanded(
              child: Container(
                decoration: BoxDecoration(border: i < chiffres.length - 1 ? Border(right: BorderSide(color: t.bordure)) : null),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(chiffres[i].valeur,
                        style: TextStyle(fontSize: taille, fontWeight: FontWeight.w600, color: chiffres[i].couleur ?? t.accent)),
                  ),
                  const SizedBox(height: 2),
                  Text(chiffres[i].libelle,
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, height: 1.3, color: t.texteDiscret)),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Bandeau des maquettes « Desktop » : carte vedette (photo) et carte de 4 chiffres côte à côte.
/// Laptop et desktop seulement (les maquettes téléphone et tablette n'en ont pas).
class BandeauDesktop extends StatelessWidget {
  const BandeauDesktop({
    super.key,
    required this.image,
    required this.surtitre,
    required this.titre,
    this.ligne,
    this.chiffres = const [],
    this.alignementPhoto = const Alignment(0, -0.3),
  });

  final String image;
  final String surtitre;
  final String titre;
  final String? ligne;
  final List<ChiffreCle> chiffres;
  final Alignment alignementPhoto;

  @override
  Widget build(BuildContext context) {
    if (!context.grandEcran) return const SizedBox.shrink();
    const hauteur = 150.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(children: [
        Expanded(
          child: CarteVedette(
            image: image,
            hauteur: hauteur,
            largeurPhoto: 0.55,
            alignementPhoto: alignementPhoto,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(surtitre, style: TextStyle(fontSize: 14, color: context.estSombre ? const Color(0xFFCFE3D7) : vertVif)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(titre, maxLines: 1, style: const TextStyle(fontSize: 32, height: 1.05, fontWeight: FontWeight.w700, color: Colors.white)),
              ),
              if (ligne != null) ...[
                const SizedBox(height: 6),
                Text(ligne!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, color: Color(0xFFE6F0EA))),
              ],
            ]),
          ),
        ),
        if (chiffres.isNotEmpty) ...[
          const SizedBox(width: 16),
          Expanded(child: CarteChiffres(chiffres, hauteur: hauteur, taille: 28)),
        ],
      ]),
    );
  }
}

/// Onglets v2 : conteneur blanc, onglet choisi en vert nuit (or en sombre).
/// [pleineLargeur] : onglets de même largeur (téléphone) ; sinon largeur du texte, défilement si besoin.
class OngletsV2<T> extends StatelessWidget {
  const OngletsV2({super.key, required this.valeurs, required this.choisi, required this.onChoix, this.pleineLargeur});

  final List<(T, String)> valeurs;
  final T choisi;
  final ValueChanged<T> onChoix;

  /// null : pleine largeur sur téléphone si 4 onglets au plus.
  final bool? pleineLargeur;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final sombre = context.estSombre;
    final plein = pleineLargeur ?? (context.format == FormatEcran.telephone && valeurs.length <= 4);
    Widget onglet((T, String) v) {
      final actif = v.$1 == choisi;
      return Semantics(
        selected: actif,
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => onChoix(v.$1),
          child: Container(
            height: 40,
            alignment: Alignment.center,
            padding: EdgeInsets.symmetric(horizontal: plein ? 4 : 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: actif ? t.accentFond : Colors.transparent,
              border: actif && sombre ? Border.all(color: t.accent, width: 1.5) : null,
              boxShadow: actif && !sombre ? const [BoxShadow(color: Color(0x477BE08A), blurRadius: 10)] : null,
            ),
            child: Text(v.$2,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: plein ? 13 : 14,
                  fontWeight: FontWeight.w600,
                  color: actif ? (sombre ? t.accent : t.surAccent) : t.texteDoux,
                )),
          ),
        ),
      );
    }

    final contenu = plein
        ? Row(children: [
            for (var i = 0; i < valeurs.length; i++) ...[if (i > 0) const SizedBox(width: 4), Expanded(child: onglet(valeurs[i]))],
          ])
        : SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (var i = 0; i < valeurs.length; i++) ...[if (i > 0) const SizedBox(width: 4), onglet(valeurs[i])],
            ]),
          );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: t.verre,
        borderRadius: BorderRadius.circular(14),
        border: sombre ? Border.all(color: t.bordure) : null,
        boxShadow: ombreCarte(context, flou: 20, y: 8),
      ),
      child: Material(type: MaterialType.transparency, child: contenu),
    );
  }
}

/// Recherche et onglets : côte à côte sur grand écran, l'un sous l'autre sinon.
class BarreOutils extends StatelessWidget {
  const BarreOutils({super.key, this.recherche, this.onglets});

  final Widget? recherche;
  final Widget? onglets;

  @override
  Widget build(BuildContext context) {
    final elements = [?recherche, ?onglets];
    if (elements.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: LayoutBuilder(builder: (context, c) {
        if (c.maxWidth >= 760 && recherche != null && onglets != null) {
          return Row(children: [
            Expanded(child: recherche!),
            const SizedBox(width: 12),
            ConstrainedBox(constraints: BoxConstraints(maxWidth: c.maxWidth * 0.6), child: onglets!),
          ]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < elements.length; i++) ...[if (i > 0) const SizedBox(height: 10), elements[i]],
        ]);
      }),
    );
  }
}

/// Bandeau d'information teinté (ex. « Rien d'enregistré aujourd'hui »).
class BandeauInfo extends StatelessWidget {
  const BandeauInfo({super.key, required this.texte, required this.couleur, this.icone = Icons.info_outline});

  final String texte;
  final Color couleur;
  final IconData icone;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(color: couleur.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Icon(icone, size: 18, color: couleur),
          const SizedBox(width: 10),
          Expanded(child: Text(texte, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: couleur))),
        ]),
      );
}
