import 'package:material_ui/material_ui.dart';

/// SlipBook的语义调色板，浅色与深色各一套。
///
/// 页面统一通过 [AppColors] 的同名 token 取色，[AppColors.palette] 由
/// `SlipBookApp` 在构建整棵树之前按当前主题切换，因此切换主题时整棵树
/// 会随 `setState` 重建，取出的是新的一套色值。
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.paper,
    required this.card,
    required this.ink,
    required this.ink2,
    required this.muted,
    required this.line,
    required this.accent,
    required this.accentDeep,
    required this.accentSoft,
    required this.blueFill,
    required this.blueFill2,
    required this.blueBorder,
    required this.indigoSoft,
    required this.indigo,
    required this.amberSoft,
    required this.amber,
    required this.violetSoft,
    required this.violet,
    required this.coralSoft,
    required this.coral,
    required this.danger,
    required this.dangerSoft,
    required this.dangerBorder,
    required this.shadow,
  });

  final Color paper;
  final Color card;
  final Color ink;
  final Color ink2;
  final Color muted;
  final Color line;
  final Color accent;
  final Color accentDeep;
  final Color accentSoft;
  final Color blueFill;
  final Color blueFill2;
  final Color blueBorder;
  final Color indigoSoft;
  final Color indigo;
  final Color amberSoft;
  final Color amber;
  final Color violetSoft;
  final Color violet;
  final Color coralSoft;
  final Color coral;
  final Color danger;
  final Color dangerSoft;
  final Color dangerBorder;
  final Color shadow;

  /// 浅色：与 `.local/mockups/slipbook-v2/mock.css` 保持一致。
  static const AppPalette light = AppPalette(
    paper: Color(0xFFF6FAFE),
    card: Color(0xFFFFFFFF),
    ink: Color(0xFF22303A),
    ink2: Color(0xFF33434E),
    muted: Color(0xFF6F808C),
    line: Color(0xFFE3EBF2),
    accent: Color(0xFF4F7F9E),
    accentDeep: Color(0xFF35617D),
    accentSoft: Color(0xFFE9F3FA),
    blueFill: Color(0xFFD7EAF7),
    blueFill2: Color(0xFFC9E3F5),
    blueBorder: Color(0xFFB9D8EB),
    indigoSoft: Color(0xFFEEF1FA),
    indigo: Color(0xFF5B6591),
    amberSoft: Color(0xFFFCF6E8),
    amber: Color(0xFF9A7B45),
    violetSoft: Color(0xFFF2F1F9),
    violet: Color(0xFF7D7A9E),
    coralSoft: Color(0xFFFBF0ED),
    coral: Color(0xFFB77B70),
    danger: Color(0xFFD14343),
    dangerSoft: Color(0xFFFDECEC),
    dangerBorder: Color(0xFFF2B8B5),
    shadow: Color(0x0D22303A),
  );

  /// 深色：沿用原有 darkPaper/darkCard/darkInk 骨架，补全其余语义色。
  static const AppPalette dark = AppPalette(
    paper: Color(0xFF0F171E),
    card: Color(0xFF17232D),
    ink: Color(0xFFE6EFF5),
    ink2: Color(0xFFD2DFE8),
    muted: Color(0xFF9DAFBC),
    line: Color(0xFF263845),
    accent: Color(0xFF8FC5E3),
    accentDeep: Color(0xFFA9D6EE),
    accentSoft: Color(0xFF1B2A35),
    blueFill: Color(0xFF1E3341),
    blueFill2: Color(0xFF26424F),
    blueBorder: Color(0xFF32505F),
    indigoSoft: Color(0xFF1C2231),
    indigo: Color(0xFF9FA8CC),
    amberSoft: Color(0xFF2A2519),
    amber: Color(0xFFD8B77C),
    violetSoft: Color(0xFF201F2B),
    violet: Color(0xFFB3ADC9),
    coralSoft: Color(0xFF2B211D),
    coral: Color(0xFFD9A398),
    danger: Color(0xFFF08080),
    dangerSoft: Color(0xFF2E1A1A),
    dangerBorder: Color(0xFF5D3030),
    shadow: Color(0x33000000),
  );

  @override
  AppPalette copyWith({
    Color? paper,
    Color? card,
    Color? ink,
    Color? ink2,
    Color? muted,
    Color? line,
    Color? accent,
    Color? accentDeep,
    Color? accentSoft,
    Color? blueFill,
    Color? blueFill2,
    Color? blueBorder,
    Color? indigoSoft,
    Color? indigo,
    Color? amberSoft,
    Color? amber,
    Color? violetSoft,
    Color? violet,
    Color? coralSoft,
    Color? coral,
    Color? danger,
    Color? dangerSoft,
    Color? dangerBorder,
    Color? shadow,
  }) {
    return AppPalette(
      paper: paper ?? this.paper,
      card: card ?? this.card,
      ink: ink ?? this.ink,
      ink2: ink2 ?? this.ink2,
      muted: muted ?? this.muted,
      line: line ?? this.line,
      accent: accent ?? this.accent,
      accentDeep: accentDeep ?? this.accentDeep,
      accentSoft: accentSoft ?? this.accentSoft,
      blueFill: blueFill ?? this.blueFill,
      blueFill2: blueFill2 ?? this.blueFill2,
      blueBorder: blueBorder ?? this.blueBorder,
      indigoSoft: indigoSoft ?? this.indigoSoft,
      indigo: indigo ?? this.indigo,
      amberSoft: amberSoft ?? this.amberSoft,
      amber: amber ?? this.amber,
      violetSoft: violetSoft ?? this.violetSoft,
      violet: violet ?? this.violet,
      coralSoft: coralSoft ?? this.coralSoft,
      coral: coral ?? this.coral,
      danger: danger ?? this.danger,
      dangerSoft: dangerSoft ?? this.dangerSoft,
      dangerBorder: dangerBorder ?? this.dangerBorder,
      shadow: shadow ?? this.shadow,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t) ?? a;
    return AppPalette(
      paper: mix(paper, other.paper),
      card: mix(card, other.card),
      ink: mix(ink, other.ink),
      ink2: mix(ink2, other.ink2),
      muted: mix(muted, other.muted),
      line: mix(line, other.line),
      accent: mix(accent, other.accent),
      accentDeep: mix(accentDeep, other.accentDeep),
      accentSoft: mix(accentSoft, other.accentSoft),
      blueFill: mix(blueFill, other.blueFill),
      blueFill2: mix(blueFill2, other.blueFill2),
      blueBorder: mix(blueBorder, other.blueBorder),
      indigoSoft: mix(indigoSoft, other.indigoSoft),
      indigo: mix(indigo, other.indigo),
      amberSoft: mix(amberSoft, other.amberSoft),
      amber: mix(amber, other.amber),
      violetSoft: mix(violetSoft, other.violetSoft),
      violet: mix(violet, other.violet),
      coralSoft: mix(coralSoft, other.coralSoft),
      coral: mix(coral, other.coral),
      danger: mix(danger, other.danger),
      dangerSoft: mix(dangerSoft, other.dangerSoft),
      dangerBorder: mix(dangerBorder, other.dangerBorder),
      shadow: mix(shadow, other.shadow),
    );
  }
}