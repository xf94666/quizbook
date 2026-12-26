import 'package:material_ui/material_ui.dart';

/// 拾笺的浅蓝配色。色值与 `.local/mockups/shijian-v2/mock.css` 保持一致。
class AppColors {
  const AppColors._();

  static const Color paper = Color(0xFFF6FAFE);
  static const Color card = Color(0xFFFFFFFF);
  static const Color ink = Color(0xFF22303A);
  static const Color ink2 = Color(0xFF33434E);
  static const Color muted = Color(0xFF6F808C);
  static const Color line = Color(0xFFE3EBF2);
  static const Color accent = Color(0xFF4F7F9E);
  static const Color accentDeep = Color(0xFF35617D);
  static const Color accentSoft = Color(0xFFE9F3FA);
  static const Color blueFill = Color(0xFFD7EAF7);
  static const Color blueFill2 = Color(0xFFC9E3F5);
  static const Color blueBorder = Color(0xFFB9D8EB);
  static const Color indigoSoft = Color(0xFFEEF1FA);
  static const Color indigo = Color(0xFF5B6591);
  static const Color amberSoft = Color(0xFFFCF6E8);
  static const Color amber = Color(0xFF9A7B45);
  static const Color violetSoft = Color(0xFFF2F1F9);
  static const Color violet = Color(0xFF7D7A9E);
  static const Color coralSoft = Color(0xFFFBF0ED);
  static const Color coral = Color(0xFFB77B70);
  static const Color danger = Color(0xFFD14343);
  static const Color dangerSoft = Color(0xFFFDECEC);
  static const Color dangerBorder = Color(0xFFF2B8B5);
  static const Color shadow = Color(0x0D22303A);

  static const Color darkPaper = Color(0xFF0F171E);
  static const Color darkCard = Color(0xFF17232D);
  static const Color darkInk = Color(0xFFE6EFF5);
  static const Color darkMuted = Color(0xFF9DAFBC);
  static const Color darkLine = Color(0xFF263845);
  static const Color darkAccent = Color(0xFF8FC5E3);
}

class AppTheme {
  const AppTheme._();

  static ThemeData get light => _build(
    brightness: Brightness.light,
    paper: AppColors.paper,
    card: AppColors.card,
    ink: AppColors.ink,
    muted: AppColors.muted,
    line: AppColors.line,
    accent: AppColors.accent,
    accentDeep: AppColors.accentDeep,
    accentSoft: AppColors.accentSoft,
  );

  static ThemeData get dark => _build(
    brightness: Brightness.dark,
    paper: AppColors.darkPaper,
    card: AppColors.darkCard,
    ink: AppColors.darkInk,
    muted: AppColors.darkMuted,
    line: AppColors.darkLine,
    accent: AppColors.darkAccent,
    accentDeep: AppColors.darkAccent,
    accentSoft: const Color(0xFF1B2A35),
  );

  static ThemeData _build({
    required Brightness brightness,
    required Color paper,
    required Color card,
    required Color ink,
    required Color muted,
    required Color line,
    required Color accent,
    required Color accentDeep,
    required Color accentSoft,
  }) {
    final isDark = brightness == Brightness.dark;
    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: brightness,
        ).copyWith(
          primary: accent,
          onPrimary: isDark ? AppColors.darkPaper : Colors.white,
          primaryContainer: accentSoft,
          onPrimaryContainer: accentDeep,
          surface: card,
          onSurface: ink,
          outline: line,
          outlineVariant: line,
        );

    final base = ThemeData(brightness: brightness).textTheme;
    final textTheme = base.copyWith(
      displaySmall: TextStyle(
        fontSize: 30,
        height: 1.18,
        fontWeight: FontWeight.w700,
        color: ink,
        letterSpacing: -0.6,
      ),
      headlineSmall: TextStyle(
        fontSize: 24,
        height: 1.25,
        fontWeight: FontWeight.w700,
        color: ink,
        letterSpacing: -0.3,
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        height: 1.3,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        height: 1.35,
        fontWeight: FontWeight.w600,
        color: ink,
      ),
      bodyLarge: TextStyle(fontSize: 16, height: 1.65, color: ink),
      bodyMedium: TextStyle(fontSize: 14, height: 1.55, color: ink),
      bodySmall: TextStyle(fontSize: 12, height: 1.45, color: muted),
      labelLarge: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: ink,
      ),
      labelSmall: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: muted,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: paper,
      canvasColor: paper,
      textTheme: textTheme,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: paper,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: ink,
        ),
      ),
      dividerTheme: DividerThemeData(color: line, thickness: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: card,
        hintStyle: TextStyle(color: muted, fontSize: 15),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: accent),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: accentSoft,
        selectedColor: AppColors.blueFill2,
        labelStyle: TextStyle(fontSize: 12, color: accentDeep),
        secondaryLabelStyle: TextStyle(fontSize: 12, color: accentDeep),
        side: BorderSide(color: line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: AppColors.blueFill,
        foregroundColor: AppColors.accentDeep,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: const StadiumBorder(),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark ? AppColors.darkCard : AppColors.ink,
        contentTextStyle: TextStyle(
          color: isDark ? AppColors.darkInk : Colors.white,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: accent),
    );
  }
}
