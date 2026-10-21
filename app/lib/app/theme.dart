import 'package:flutter/material.dart';

/// Vert LEPUS (le même que sur les bulletins de paie).
const vertLepus = Color(0xFF21693F);

/// Couleurs des gravités d'alerte (toujours accompagnées d'un libellé et d'une icône).
const couleurCritique = Color(0xFFC62828);
const couleurAttention = Color(0xFFE08A00);
const couleurInfo = Color(0xFF1565C0);

ThemeData themeLepus() {
  final schema = ColorScheme.fromSeed(seedColor: vertLepus);
  return ThemeData(
    useMaterial3: true,
    colorScheme: schema,
    appBarTheme: AppBarTheme(
      backgroundColor: schema.primary,
      foregroundColor: schema.onPrimary,
      centerTitle: false,
    ),
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
    filledButtonTheme: FilledButtonThemeData(
      // Hauteur confortable au doigt ; la largeur suit le contenu (un bouton dans une liste
      // ou une ligne ne doit pas réclamer une largeur infinie).
      style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
    ),
  );
}
