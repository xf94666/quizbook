import 'package:material_ui/material_ui.dart';

import 'app_palette.dart';

export 'app_palette.dart';

/// SlipBook的语义色入口。
///
/// 页面里统一写 `AppColors.xxx`；具体色值来自 [palette]，由 `SlipBookApp`
/// 按当前主题（跟随系统 / 浅色 / 深色）在构建整棵树之前切换。
class AppColors {
  const AppColors._();

  static AppPalette palette = AppPalette.light;

  static Color get paper => palette.paper;
  static Color get card => palette.card;
  static Color get ink => palette.ink;
  static Color get ink2 => palette.ink2;
  static Color get muted => palette.muted;
  static Color get line => palette.line;
  static Color get accent => palette.accent;
  static Color get accentDeep => palette.accentDeep;
  static Color get accentSoft => palette.accentSoft;
  static Color get blueFill => palette.blueFill;
  static Color get blueFill2 => palette.blueFill2;
  static Color get blueBorder => palette.blueBorder;
  static Color get indigoSoft => palette.indigoSoft;
  static Color get indigo => palette.indigo;
  static Color get amberSoft => palette.amberSoft;
  static Color get amber => palette.amber;
  static Color get violetSoft => palette.violetSoft;
  static Color get violet => palette.violet;
  static Color get coralSoft => palette.coralSoft;
  static Color get coral => palette.coral;
  static Color get danger => palette.danger;
  static Color get dangerSoft => palette.dangerSoft;
  static Color get dangerBorder => palette.dangerBorder;
  static Color get shadow => palette.shadow;

  /// 深色骨架常量，保留给需要写死深色的少数场景。
  static const Color darkPaper = Color(0xFF0F171E);
  static const Color darkCard = Color(0xFF17232D);
  static const Color darkInk = Color(0xFFE6EFF5);
  static const Color darkMuted = Color(0xFF9DAFBC);
  static const Color darkLine = Color(0xFF263845);
  static const Color darkAccent = Color(0xFF8FC5E3);
}

class AppTheme {
  const AppTheme._();

  static ThemeData get light =>
      _build(AppPalette.light, Brightness.light);

  static ThemeData get dark => _build(AppPalette.dark, Brightness.dark);

  static ThemeData _build(AppPalette palette, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final Color paper = palette.paper;
    final Color card = palette.card;
    final Color ink = palette.ink;
    final Color muted = palette.muted;
    final Color line = palette.line;
    final Color accent = palette.accent;
    final Color accentDeep = palette.accentDeep;
    final Color accentSoft = palette.accentSoft;

    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: brightness,
        ).copyWith(
          primary: accent,
          onPrimary: isDark ? palette.paper : Colors.white,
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
      extensions: <ThemeExtension<dynamic>>[palette],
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
        selectedColor: palette.blueFill2,
        labelStyle: TextStyle(fontSize: 12, color: accentDeep),
        secondaryLabelStyle: TextStyle(fontSize: 12, color: accentDeep),
        side: BorderSide(color: line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: palette.blueFill,
        foregroundColor: palette.accentDeep,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: const StadiumBorder(),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark ? palette.card : palette.ink,
        contentTextStyle: TextStyle(color: isDark ? palette.ink : Colors.white),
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