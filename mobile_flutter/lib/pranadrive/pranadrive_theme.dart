import 'package:flutter/material.dart';

/// Shared visual tokens and Material theme for every PranaDrive surface.
abstract final class PranaDriveTheme {
  static const background = Color(0xFFF8FAFC);
  static const surface = Color(0xFFFFFFFF);
  static const elevatedSurface = Color(0xFFFFFFFF);
  static const border = Color(0xFFE2E8F0);
  static const text = Color(0xFF0F172A);
  static const mutedText = Color(0xFF475569);
  static const brand = Color(0xFF0F4C5C);
  static const brandBright = Color(0xFF0F4C5C);
  static const green = Color(0xFF16A34A);
  static const greenBright = Color(0xFF22C55E);
  static const greenSurface = Color(0xFFDCFCE7);
  static const amber = Color(0xFFD97706);
  static const amberSurface = Color(0xFFFEF3C7);
  static const red = Color(0xFFDC2626);
  static const redBright = Color(0xFFEF4444);
  static const redSurface = Color(0xFFFEE2E2);
  static const radiusCard = 16.0;
  static const radiusControl = 12.0;
  static const radiusSheet = 20.0;
  static const screenPadding = 16.0;
  static const cardGap = 12.0;
  static const chipGap = 8.0;
  static const minimumControlHeight = 48.0;

  static ThemeData get material => ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    scaffoldBackgroundColor: background,
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: brandBright,
          brightness: Brightness.light,
        ).copyWith(
          primary: brand,
          secondary: greenBright,
          error: redBright,
          surface: surface,
          onSurface: text,
          outline: border,
        ),
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        color: text,
        fontSize: 28,
        fontWeight: FontWeight.w900,
      ),
      headlineMedium: TextStyle(
        color: text,
        fontSize: 24,
        fontWeight: FontWeight.w800,
      ),
      titleLarge: TextStyle(
        color: text,
        fontSize: 20,
        fontWeight: FontWeight.w800,
      ),
      bodyLarge: TextStyle(
        color: text,
        fontSize: 18,
        fontWeight: FontWeight.w600,
      ),
      bodyMedium: TextStyle(
        color: text,
        fontSize: 15,
        fontWeight: FontWeight.w500,
      ),
      bodySmall: TextStyle(color: mutedText, fontSize: 12),
    ),
    cardTheme: CardThemeData(
      color: surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radiusCard),
        side: const BorderSide(color: border),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radiusCard),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: surface,
      modalBackgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(radiusSheet)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: elevatedSurface,
      contentTextStyle: const TextStyle(
        color: text,
        fontWeight: FontWeight.w600,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radiusControl),
      ),
      behavior: SnackBarBehavior.floating,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radiusControl),
        borderSide: const BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radiusControl),
        borderSide: const BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radiusControl),
        borderSide: const BorderSide(color: brandBright, width: 1.5),
      ),
      hintStyle: const TextStyle(color: mutedText),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, minimumControlHeight),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusControl),
        ),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, minimumControlHeight),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusControl),
        ),
        side: const BorderSide(color: border),
      ),
    ),
  );
}
