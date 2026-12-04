import 'package:flutter/material.dart';

// Warm paper + ink, matching the tree scene so the WebView never looks
// pasted in. Orange is the "you are here" accent from the roadmap.
class Palette {
  static const paper = Color(0xFFF4EFE6);
  static const card = Color(0xFFFFFDF9);
  static const ink = Color(0xFF2B2722);
  static const muted = Color(0xFF8A8276);
  static const line = Color(0x14000000);
  static const leaf = Color(0xFF5A8F3C);
  static const accent = Color(0xFFF97316);
}

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: Palette.leaf,
      surface: Palette.paper,
      primary: Palette.ink,
      secondary: Palette.leaf,
    ),
    scaffoldBackgroundColor: Palette.paper,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: Palette.ink, displayColor: Palette.ink),
    appBarTheme: const AppBarTheme(
      backgroundColor: Palette.paper,
      foregroundColor: Palette.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Palette.card,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Palette.line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Palette.line)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Palette.ink,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Palette.card,
      indicatorColor: Palette.paper,
      elevation: 0,
      labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
    ),
  );
}

Color hexColor(String? hex, [Color fallback = Palette.leaf]) {
  if (hex == null || !hex.startsWith('#') || hex.length != 7) return fallback;
  return Color(int.parse('FF${hex.substring(1)}', radix: 16));
}
