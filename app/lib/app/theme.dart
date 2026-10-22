// LEPUS — Thèmes sombre (noir et or, celui des maquettes) et clair (crème et or).
import 'package:flutter/material.dart';

/// Vert LEPUS historique (bulletins de paie PDF) : n'est plus la couleur de l'interface.
const vertLepus = Color(0xFF21693F);

/// Or LEPUS (accent des maquettes, thème sombre).
const orLepus = Color(0xFFE9CF98);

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
  );

  static const clair = TonsLepus(
    fond: Color(0xFFF7F3EC),
    verre: Color(0xC7FFFFFF),
    bordure: Color(0x14000000),
    texteDoux: Color(0xFF5E574B),
    texteDiscret: Color(0xFF7A7264),
    accent: Color(0xFF8A6A2B),
    accentFond: Color(0x47E9CF98),
    accentBordure: Color(0xFFC9A961),
    surAccent: Color(0xFF3A2C0E),
    barre: Color(0xEBFFFFFF),
    voileHaut: Color(0xB8F7F3EC),
  );

  @override
  TonsLepus copyWith({Color? fond, Color? verre, Color? bordure, Color? accent}) => TonsLepus(
        fond: fond ?? this.fond,
        verre: verre ?? this.verre,
        bordure: bordure ?? this.bordure,
        texteDoux: texteDoux,
        texteDiscret: texteDiscret,
        accent: accent ?? this.accent,
        accentFond: accentFond,
        accentBordure: accentBordure,
        surAccent: surAccent,
        barre: barre,
        voileHaut: voileHaut,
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
  primary: Color(0xFF8A6A2B),
  onPrimary: Colors.white,
  primaryContainer: Color(0xFFF3E5C4),
  onPrimaryContainer: Color(0xFF3A2C0E),
  secondary: Color(0xFF5E574B),
  onSecondary: Colors.white,
  secondaryContainer: Color(0xFFEDE4D3),
  onSecondaryContainer: Color(0xFF2A251C),
  tertiary: Color(0xFF1F5FAD),
  onTertiary: Colors.white,
  error: Color(0xFFB3261E),
  onError: Colors.white,
  errorContainer: Color(0xFFF9DEDC),
  onErrorContainer: Color(0xFF410E0B),
  surface: Color(0xFFF7F3EC),
  onSurface: Color(0xFF1C1A16),
  onSurfaceVariant: Color(0xFF5E574B),
  surfaceContainerLowest: Colors.white,
  surfaceContainerLow: Color(0xFFF2EDE4),
  surfaceContainer: Color(0xFFEDE7DC),
  surfaceContainerHigh: Color(0xFFE7E0D3),
  surfaceContainerHighest: Color(0xFFE0D8C9),
  outline: Color(0xFF8C8475),
  outlineVariant: Color(0xFFD6CFC1),
  inverseSurface: Color(0xFF2A251C),
  onInverseSurface: Color(0xFFF4EFE6),
  inversePrimary: orLepus,
  shadow: Colors.black,
  scrim: Colors.black,
);

/// Thème LEPUS. [sombre] : noir et or (par défaut) ; sinon crème et or.
ThemeData themeLepus({bool sombre = true}) {
  final s = sombre ? _schemaSombre : _schemaClair;
  final t = sombre ? TonsLepus.sombre : TonsLepus.clair;
  final base = ThemeData(useMaterial3: true, colorScheme: s, fontFamily: policeLepus);
  final txt = base.textTheme;
  const pilule = StadiumBorder();
  final rayon16 = BorderRadius.circular(16);

  // Bouton principal : or translucide et lumineux (sombre), or plein (clair).
  final principal = FilledButton.styleFrom(
    minimumSize: const Size(64, 50),
    shape: pilule,
    backgroundColor: sombre ? const Color(0x61E9CF98) : s.primary,
    foregroundColor: sombre ? t.surAccent : s.onPrimary,
    disabledBackgroundColor: s.onSurface.withValues(alpha: 0.08),
    side: sombre ? const BorderSide(color: Color(0xD9F3DCA8)) : null,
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
      elevation: 0,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: t.bordure)),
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
        shape: pilule,
        foregroundColor: s.onSurface,
        backgroundColor: t.verre,
        side: BorderSide(color: sombre ? const Color(0x38FFFFFF) : t.bordure),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: t.accent, shape: pilule)),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(44, 44))),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: sombre ? const Color(0xFF6B5F48) : s.primary,
      foregroundColor: sombre ? t.surAccent : s.onPrimary,
      elevation: 2,
      shape: pilule,
      extendedTextStyle: const TextStyle(fontFamily: policeLepus, fontWeight: FontWeight.w600),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: t.verre,
        foregroundColor: t.texteDoux,
        selectedBackgroundColor: t.accentFond,
        selectedForegroundColor: t.surAccent,
        side: BorderSide(color: t.bordure),
        shape: pilule,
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
      checkmarkColor: t.accent,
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
    badgeTheme: BadgeThemeData(backgroundColor: orLepus, textColor: const Color(0xFF1A1712)),
  );
}
