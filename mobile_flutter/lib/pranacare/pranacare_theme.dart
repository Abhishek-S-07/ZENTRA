import 'package:material_ui/material_ui.dart';

/// PranaGrid Clinical Light design tokens & professional gradients for PranaCare.
///
/// High-contrast, calm clinical palette with minimum 48dp tap targets,
/// 12px rounded corners, and subtle gradients for visual clarity.
class PranaCareTheme {
  PranaCareTheme._();

  // Brand & Surface Colors
  static const Color primary = Color(0xFF0F4C5C); // Deep Teal
  static const Color primaryLight = Color(0xFF16697A); // Refined Teal
  static const Color primaryContainer = Color(0xFFDCF5FF);
  static const Color onPrimaryContainer = Color(0xFF001F28);

  static const Color canvas = Color(0xFFF3F8F9); // Soft cool-teal canvas
  static const Color canvasBottom = Color(0xFFE7F1F4);
  static const Color card = Color(0xFFFFFFFF); // Pure White cards
  static const Color cardTint = Color(0xFFF7FBFC);
  static const Color border = Color(0xFFDBE7EA); // Subtle 1px border
  static const Color borderStrong = Color(0xFF94A3B8);

  // Text Colors (WCAG AA compliant)
  static const Color textPrimary = Color(0xFF0F172A);
  static const Color textSecondary = Color(0xFF475569);

  // Semantic Status Colors (always paired with icon + text label)
  static const Color verifiedGreen = Color(0xFF16A34A);
  static const Color verifiedGreenDark = Color(0xFF15803D);
  static const Color verifiedGreenBg = Color(0xFFDCFCE7);
  static const Color verifiedGreenText = Color(0xFF166534);

  static const Color alertAmber = Color(0xFFD97706);
  static const Color alertAmberBg = Color(0xFFFEF3C7);
  static const Color alertAmberBgDeep = Color(0xFFFDE68A);
  static const Color alertAmberText = Color(0xFF92400E);

  static const Color criticalRed = Color(0xFFDC2626);
  static const Color criticalRedDark = Color(0xFFB91C1C);
  static const Color criticalRedBg = Color(0xFFFEE2E2);
  static const Color criticalRedText = Color(0xFF991B1B);

  static const Color slateBg = Color(0xFFF1F5F9);
  static const Color slateText = Color(0xFF334155);

  static const double radius = 12.0;
  static const double minTapHeight = 48.0;

  // --- Professional Clinical Gradients ---

  static const LinearGradient primaryGradient = LinearGradient(
    colors: [primary, primaryLight],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient canvasGradient = LinearGradient(
    colors: [canvas, canvasBottom],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  static const LinearGradient cardGradient = LinearGradient(
    colors: [card, cardTint],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient criticalGradient = LinearGradient(
    colors: [criticalRed, criticalRedDark],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient verifiedGradient = LinearGradient(
    colors: [verifiedGreen, verifiedGreenDark],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient amberSoftGradient = LinearGradient(
    colors: [alertAmberBg, alertAmberBgDeep],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient greenSoftGradient = LinearGradient(
    colors: [Color(0xFFF0FDF4), verifiedGreenBg],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient redSoftGradient = LinearGradient(
    colors: [Color(0xFFFEF2F2), criticalRedBg],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static BoxDecoration cardDecoration({
    Gradient? gradient,
    Color borderColor = border,
    double borderWidth = 1,
  }) {
    return BoxDecoration(
      color: gradient == null ? card : null,
      gradient: gradient,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor, width: borderWidth),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0A0F4C5C),
          blurRadius: 8,
          offset: Offset(0, 2),
        ),
      ],
    );
  }

  static ThemeData buildTheme() {
    return ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: canvas,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primary,
        primary: primary,
        surface: canvas,
        error: criticalRed,
      ),
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: const BorderSide(color: border, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: card,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: const BorderSide(color: borderStrong),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: const BorderSide(color: borderStrong),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: const BorderSide(color: primary, width: 2),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          backgroundColor: card,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          side: const BorderSide(color: primary, width: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textTheme: const TextTheme(
        headlineMedium: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: textPrimary,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: textPrimary,
        ),
        bodyLarge: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w400,
          color: textPrimary,
        ),
        bodyMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          color: textSecondary,
        ),
        labelLarge: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: textPrimary,
        ),
      ),
    );
  }
}
