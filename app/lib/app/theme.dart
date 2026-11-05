// LEPUS — Thèmes sombre (noir et or, celui des maquettes) et clair (crème et or).
import 'package:flutter/material.dart';

/// Vert LEPUS historique (bulletins de paie PDF) : n'est plus la couleur de l'interface.
const vertLepus = Color(0xFF21693F);

/// Or LEPUS (accent des maquettes, thème sombre).
const orLepus = Color(0xFFE9CF98);

/// Vert Lepus v2 (thème clair) et terre cuite (portées, sevrages).
const vertLepus2 = Color(0xFF2F7D5B);

/// Maquettes v2 : vert nuit (boutons principaux, barres, cadre), vert vif (halo, élément actif),
/// sapin (cartes vedettes) et orange (pastilles, alertes).
const nuitLepus = Color(0xFF10241F);
const nuitLepus2 = Color(0xFF1D4038);
const sapinLepus = Color(0xFF24524A);
const vertVif = Color(0xFF7BE08A);
const orangeLepus = Color(0xFFEE7A3B);

/// Dégradé du cadre (barre latérale, barre du bas) en clair.
const degradeNuit = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [nuitLepus2, nuitLepus], stops: [0, 0.7]);
const terreCuite = Color(0xFFB87444);

/// Couleurs d'état, lisibles sur fond sombre comme sur fond clair
/// (toujours accompagnées d'un libellé ou d'une icône).
const couleurCritique = Color(0xFFE0453A);
const couleurAttention = Color(0xFFC97418);
const couleurInfo = Color(0xFF4A8FE0);
const couleurSucces = Color(0xFF3E9B5F);

/// Or des courbes et barres des graphiques (visible sur les deux fonds).
const orGraphique = Color(0xFFA9842F);

/// Police intégrée à l'application (assets/fonts).
const policeLepus = 'Outfit';

/// Tons propres à LEPUS, en plus du ColorScheme : verre, voile des photos, barre du bas…
@immutable
class TonsLepus extends ThemeExtension<TonsLepus> {
  const TonsLepus({
    required this.fond,
    required this.verre,
    required this.bordure,
    required this.texteDoux,
    required this.texteDiscret,
    required this.accent,
    required this.accentFond,
    required this.accentBordure,
    required this.surAccent,
    required this.barre,
    required this.voileHaut,
    required this.pale,
    required this.bandeau,
    required this.ombre,
    required this.logoS,
    required this.heros,
  });

  /// Fond des écrans.
  final Color fond;

  /// Cartes « verre » (translucides) et leur bordure.
  final Color verre;
  final Color bordure;

  /// Textes secondaires et discrets.
  final Color texteDoux;
  final Color texteDiscret;

  /// Or : texte et icônes actifs, fond et bordure des éléments choisis, texte posé sur l'or.
  final Color accent;
  final Color accentFond;
  final Color accentBordure;
  final Color surAccent;

  /// Barre de navigation flottante.
  final Color barre;

  /// Voile posé en haut des photos (lisibilité du titre).
  final Color voileHaut;

  /// Bulle des icônes (vert pâle en clair), bandeau du haut (laptop, desktop), ombre des cartes.
  final Color pale;
  final Color bandeau;
  final Color ombre;

  /// Couleur du « S » du logo et fond des cartes vedettes (« 3 tâches prioritaires »).
  final Color logoS;
  final Color heros;

  static const sombre = TonsLepus(
    fond: Color(0xFF0F0E0C),
    verre: Color(0x12FFFFFF),
    bordure: Color(0x1FFFFFFF),
    texteDoux: Color(0xFFCFC5B4),
    texteDiscret: Color(0xFFB3AA9B),
    accent: orLepus,
    accentFond: Color(0x3DE9CF98),
    accentBordure: Color(0x99E9CF98),
    surAccent: Color(0xFFFFF8EA),
    barre: Color(0xE026231E),
    voileHaut: Color(0x8C0F0E0C),
    pale: Color(0x1FE9CF98),
    bandeau: Color(0xFF171512),
    ombre: Color(0x00000000),
    logoS: orLepus,
    heros: Color(0xFF3A3326),
  );

  // Lepus v2 (maquettes « v2 », « Tablette », « Laptop », « Desktop ») : gris-vert, vert et vert nuit.
  // Élément choisi : vert nuit, texte blanc, halo vert vif.
  static const clair = TonsLepus(
    fond: Color(0xFFF4F7F5),
    verre: Color(0xFFFFFFFF),
    bordure: Color(0x1A1D2A24),
    texteDoux: Color(0xFF56625D),
    texteDiscret: Color(0xFF5E6964),
    accent: vertLepus2,
    accentFond: nuitLepus,
    accentBordure: Color(0x597BE08A),
    surAccent: Color(0xFFFFFFFF),
    barre: nuitLepus,
    voileHaut: Color(0x00F4F7F5),
    pale: Color(0xFFE3F4E6),
    bandeau: Color(0xFFE8EEEA),
    ombre: Color(0x1210241F),
    logoS: Color(0xFFC9A15E),
    heros: nuitLepus,
  );

  @override
  TonsLepus copyWith({Color? fond, Color? verre, Color? bordure, Color? accent, Color? texteDoux, Color? texteDiscret}) => TonsLepus(
        fond: fond ?? this.fond,
        verre: verre ?? this.verre,
        bordure: bordure ?? this.bordure,
        texteDoux: texteDoux ?? this.texteDoux,
        texteDiscret: texteDiscret ?? this.texteDiscret,
        accent: accent ?? this.accent,
        accentFond: accentFond,
        accentBordure: accentBordure,
        surAccent: surAccent,
        barre: barre,
        voileHaut: voileHaut,
        pale: pale,
        bandeau: bandeau,
        ombre: ombre,
        logoS: logoS,
        heros: heros,
      );

  @override
  TonsLepus lerp(TonsLepus? autre, double t) {
    if (autre == null) return this;
    Color m(Color a, Color b) => Color.lerp(a, b, t)!;
    return TonsLepus(
      fond: m(fond, autre.fond),
      verre: m(verre, autre.verre),
      bordure: m(bordure, autre.bordure),
      texteDoux: m(texteDoux, autre.texteDoux),
      texteDiscret: m(texteDiscret, autre.texteDiscret),
      accent: m(accent, autre.accent),
      accentFond: m(accentFond, autre.accentFond),
      accentBordure: m(accentBordure, autre.accentBordure),
      surAccent: m(surAccent, autre.surAccent),
      barre: m(barre, autre.barre),
      voileHaut: m(voileHaut, autre.voileHaut),
      pale: m(pale, autre.pale),
      bandeau: m(bandeau, autre.bandeau),
      ombre: m(ombre, autre.ombre),
      logoS: m(logoS, autre.logoS),
      heros: m(heros, autre.heros),
    );
  }
}

extension TonsDuContexte on BuildContext {
  /// Tons LEPUS du thème courant (sombre ou clair).
  TonsLepus get tons => Theme.of(this).extension<TonsLepus>() ?? TonsLepus.sombre;
}

const _schemaSombre = ColorScheme(
  brightness: Brightness.dark,
  primary: orLepus,
  onPrimary: Color(0xFF1A1712),
  primaryContainer: Color(0xFF4A4234),
  onPrimaryContainer: Color(0xFFF4EFE6),
  secondary: Color(0xFFCFC5B4),
  onSecondary: Color(0xFF1A1712),
  secondaryContainer: Color(0xFF3A352D),
  onSecondaryContainer: Color(0xFFF4EFE6),
  tertiary: Color(0xFFB5CEFF),
  onTertiary: Color(0xFF0F1A2E),
  error: Color(0xFFF28B82),
  onError: Color(0xFF1A1712),
  errorContainer: Color(0xFF5C1F1A),
  onErrorContainer: Color(0xFFFFDAD5),
  surface: Color(0xFF0F0E0C),
  onSurface: Color(0xFFF4EFE6),
  onSurfaceVariant: Color(0xFFB3AA9B),
  surfaceContainerLowest: Color(0xFF0B0A09),
  surfaceContainerLow: Color(0xFF171512),
  surfaceContainer: Color(0xFF1C1A16),
  surfaceContainerHigh: Color(0xFF24211C),
  surfaceContainerHighest: Color(0xFF2E2A23),
  outline: Color(0xFF8A8173),
  outlineVariant: Color(0xFF3A352D),
  inverseSurface: Color(0xFFF4EFE6),
  onInverseSurface: Color(0xFF1A1712),
  inversePrimary: Color(0xFF8A6A2B),
  shadow: Colors.black,
  scrim: Colors.black,
);

const _schemaClair = ColorScheme(
  brightness: Brightness.light,
  primary: vertLepus2,
  onPrimary: Colors.white,
  primaryContainer: Color(0xFFE3F4E6),
  onPrimaryContainer: Color(0xFF1F6B45),
  secondary: terreCuite,
  onSecondary: Colors.white,
  secondaryContainer: Color(0xFFF1E1D3),
  onSecondaryContainer: Color(0xFF6E3D1C),
  tertiary: Color(0xFFC9A15E),
  onTertiary: Color(0xFF1D2A24),
  error: Color(0xFFB23E2C),
  onError: Colors.white,
  errorContainer: Color(0xFFF6DDD7),
  onErrorContainer: Color(0xFF5A1A10),
  surface: Color(0xFFF4F7F5),
  onSurface: Color(0xFF14201C),
  onSurfaceVariant: Color(0xFF56625D),
  surfaceContainerLowest: Colors.white,
  surfaceContainerLow: Color(0xFFF9FBFA),
  surfaceContainer: Color(0xFFEEF2EF),
  surfaceContainerHigh: Color(0xFFFFFFFF),
  surfaceContainerHighest: Color(0xFFE8EEEA),
  outline: Color(0xFF86918C),
  outlineVariant: Color(0xFFD5DDD8),
  inverseSurface: nuitLepus,
  onInverseSurface: Color(0xFFF4F7F5),
  inversePrimary: Color(0xFF9FD3B0),
  shadow: Color(0xFF1E2D26),
  scrim: Colors.black,
);

/// Thème LEPUS. [sombre] : noir et or ; sinon Lepus v2, gris-vert et vert nuit (le défaut de l'appli, voir apparence.dart).
ThemeData themeLepus({bool sombre = true}) {
  final s = sombre ? _schemaSombre : _schemaClair;
  final t = sombre ? TonsLepus.sombre : TonsLepus.clair;
  final base = ThemeData(useMaterial3: true, colorScheme: s, fontFamily: policeLepus);
  final txt = base.textTheme;
  const pilule = StadiumBorder();
  final rayon16 = BorderRadius.circular(16);
  // Boutons : pilules en sombre, coins de 12 px en clair (v2)
  final OutlinedBorder formeBouton = sombre ? pilule : RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));

  // Bouton principal : or translucide et lumineux (sombre).
  // Clair (v2) : vert nuit, texte blanc, bord et halo vert vif
  final principal = FilledButton.styleFrom(
    minimumSize: const Size(64, 50),
    shape: formeBouton,
    backgroundColor: sombre ? const Color(0x61E9CF98) : nuitLepus,
    foregroundColor: t.surAccent,
    disabledBackgroundColor: s.onSurface.withValues(alpha: 0.08),
    side: BorderSide(color: sombre ? const Color(0xD9F3DCA8) : const Color(0x597BE08A)),
    shadowColor: sombre ? null : const Color(0x997BE08A),
    elevation: sombre ? 0 : 4,
    textStyle: const TextStyle(fontFamily: policeLepus, fontSize: 15, fontWeight: FontWeight.w600),
  );

  return base.copyWith(
    scaffoldBackgroundColor: t.fond,
    canvasColor: t.fond,
    extensions: [t],
    textTheme: txt.copyWith(
      displaySmall: txt.displaySmall?.copyWith(fontWeight: FontWeight.w500, letterSpacing: -1),
      headlineLarge: txt.headlineLarge?.copyWith(fontWeight: FontWeight.w500, letterSpacing: -0.8),
      headlineMedium: txt.headlineMedium?.copyWith(fontWeight: FontWeight.w500, letterSpacing: -0.6),
      headlineSmall: txt.headlineSmall?.copyWith(fontWeight: FontWeight.w500, letterSpacing: -0.4),
      titleLarge: txt.titleLarge?.copyWith(fontWeight: FontWeight.w500),
      titleMedium: txt.titleMedium?.copyWith(fontWeight: FontWeight.w500),
      bodySmall: txt.bodySmall?.copyWith(color: t.texteDiscret),
      labelSmall: txt.labelSmall?.copyWith(letterSpacing: 1.2),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: s.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: txt.titleLarge?.copyWith(fontFamily: policeLepus, color: s.onSurface, fontWeight: FontWeight.w500),
    ),
    cardTheme: CardThemeData(
      color: t.verre,
      surfaceTintColor: Colors.transparent,
      elevation: sombre ? 0 : 2,
      shadowColor: t.ombre,
      // Les pages posent déjà leurs marges (20 à 34 px selon le format)
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(sombre ? 22 : 16),
        side: sombre ? BorderSide(color: t.bordure) : BorderSide.none,
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: t.texteDoux,
      subtitleTextStyle: txt.bodyMedium?.copyWith(fontFamily: policeLepus, color: t.texteDiscret),
      shape: RoundedRectangleBorder(borderRadius: rayon16),
    ),
    dividerTheme: DividerThemeData(color: t.bordure, space: 1),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: sombre ? const Color(0x14FFFFFF) : Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(borderRadius: rayon16, borderSide: BorderSide(color: t.bordure)),
      enabledBorder: OutlineInputBorder(borderRadius: rayon16, borderSide: BorderSide(color: t.bordure)),
      focusedBorder: OutlineInputBorder(borderRadius: rayon16, borderSide: BorderSide(color: t.accent, width: 1.5)),
      labelStyle: TextStyle(color: t.texteDoux),
      floatingLabelStyle: TextStyle(color: t.accent),
      hintStyle: TextStyle(color: t.texteDiscret),
    ),
    filledButtonTheme: FilledButtonThemeData(style: principal),
    elevatedButtonTheme: ElevatedButtonThemeData(style: principal),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: formeBouton,
        foregroundColor: sombre ? s.onSurface : vertLepus2,
        backgroundColor: sombre ? t.verre : Colors.white,
        side: BorderSide(color: sombre ? const Color(0x38FFFFFF) : const Color(0x402F7D5B)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: t.accent, shape: pilule)),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(44, 44))),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: sombre ? const Color(0xFF6B5F48) : nuitLepus,
      foregroundColor: t.surAccent,
      elevation: 2,
      shape: formeBouton,
      extendedTextStyle: const TextStyle(fontFamily: policeLepus, fontWeight: FontWeight.w600),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      // Clair (v2) : onglets blancs, onglet choisi vert nuit
      style: SegmentedButton.styleFrom(
        backgroundColor: t.verre,
        foregroundColor: t.texteDoux,
        selectedBackgroundColor: t.accentFond,
        selectedForegroundColor: t.surAccent,
        side: BorderSide(color: sombre ? t.bordure : const Color(0x1A1D2A24)),
        shape: formeBouton,
        minimumSize: const Size(0, 44),
        textStyle: const TextStyle(fontFamily: policeLepus, fontWeight: FontWeight.w500),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: t.verre,
      selectedColor: t.accentFond,
      side: BorderSide(color: t.bordure),
      shape: pilule,
      labelStyle: TextStyle(fontFamily: policeLepus, color: s.onSurface),
      secondaryLabelStyle: TextStyle(fontFamily: policeLepus, color: sombre ? s.onSurface : t.surAccent, fontWeight: FontWeight.w600),
      checkmarkColor: sombre ? t.accent : vertVif,
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: t.accent,
      unselectedLabelColor: t.texteDoux,
      indicatorColor: t.accent,
      dividerColor: Colors.transparent,
      labelStyle: const TextStyle(fontFamily: policeLepus, fontWeight: FontWeight.w600),
      unselectedLabelStyle: const TextStyle(fontFamily: policeLepus, fontWeight: FontWeight.w400),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: s.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: s.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: s.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: rayon16),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: rayon16),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((e) => e.contains(WidgetState.selected) ? Colors.white : null),
      trackColor: WidgetStateProperty.resolveWith((e) => e.contains(WidgetState.selected) ? s.primary : null),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: t.accent, linearTrackColor: t.bordure),
    navigationDrawerTheme: NavigationDrawerThemeData(
      backgroundColor: t.fond,
      surfaceTintColor: Colors.transparent,
      indicatorColor: t.accentFond,
      indicatorShape: pilule,
    ),
    badgeTheme: sombre
        ? const BadgeThemeData(backgroundColor: orLepus, textColor: Color(0xFF1A1712))
        : const BadgeThemeData(backgroundColor: orangeLepus, textColor: Colors.white),
  );
}
