import 'package:material_ui/material_ui.dart';

/// Zentro's semantic color contract. Every surface and text role has a value in
/// both themes; features never hard-code appearance.
@immutable
class ZScheme extends ThemeExtension<ZScheme> {
  const ZScheme({
    required this.bg,
    required this.surface,
    required this.surfaceAlt,
    required this.surfaceRaised,
    required this.surfaceHover,
    required this.border,
    required this.borderStrong,
    required this.text,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.accentSoft,
    required this.accentStrong,
    required this.watched,
    required this.blue,
    required this.blueSoft,
    required this.success,
    required this.warning,
    required this.danger,
    required this.dangerSoft,
    required this.skeletonBase,
    required this.skeletonHighlight,
    required this.scrim,
    required this.shadow,
  });

  final Color bg;
  final Color surface;
  final Color surfaceAlt;
  final Color surfaceRaised;
  final Color surfaceHover;
  final Color border;
  final Color borderStrong;
  final Color text;
  final Color textSecondary;
  final Color textMuted;
  final Color accent;
  final Color accentSoft;
  final Color accentStrong;

  /// How far a video was watched, over its picture.
  final Color watched;
  final Color blue;
  final Color blueSoft;
  final Color success;
  final Color warning;
  final Color danger;
  final Color dangerSoft;
  final Color skeletonBase;
  final Color skeletonHighlight;
  final Color scrim;
  final Color shadow;

  static const ZScheme dark = ZScheme(
    bg: Color(0xFF000000),
    surface: Color(0xFF0C0817),
    surfaceAlt: Color(0xFF181127),
    surfaceRaised: Color(0xFF1C1430),
    surfaceHover: Color(0xFF241A3C),
    border: Color(0xFF261C3B),
    borderStrong: Color(0xFF4A3D68),
    text: Color(0xFFF7F4FF),
    textSecondary: Color(0xFFCBC2DE),
    textMuted: Color(0xFFAAA0C0),
    accent: Color(0xFF7B4DFF),
    accentSoft: Color(0x337B4DFF),
    accentStrong: Color(0xFFC8B5FF),
    watched: Color(0xFF8A5BFF),
    blue: Color(0xFF8FA8FF),
    blueSoft: Color(0x1F8FA8FF),
    success: Color(0xFF5BD6A6),
    warning: Color(0xFFF2BC6B),
    danger: Color(0xFFFF7A8C),
    dangerSoft: Color(0x24FF7A8C),
    skeletonBase: Color(0xFF181127),
    skeletonHighlight: Color(0xFF261C3B),
    scrim: Color(0xCC000000),
    shadow: Color(0x80000000),
  );

  static const ZScheme light = ZScheme(
    bg: Color(0xFFFBFAFF),
    surface: Color(0xFFF1ECFF),
    surfaceAlt: Color(0xFFEEE8FF),
    surfaceRaised: Color(0xFFFFFFFF),
    surfaceHover: Color(0xFFE3D9FF),
    border: Color(0xFFD9CEF5),
    borderStrong: Color(0xFFB3A1E0),
    text: Color(0xFF120A24),
    textSecondary: Color(0xFF463A63),
    textMuted: Color(0xFF5F5478),
    accent: Color(0xFF6536EB),
    accentSoft: Color(0x1F6536EB),
    accentStrong: Color(0xFF5527D6),
    watched: Color(0xFF6536EB),
    blue: Color(0xFF3D4FD6),
    blueSoft: Color(0x143D4FD6),
    success: Color(0xFF0B7A55),
    warning: Color(0xFF8A5710),
    danger: Color(0xFFC4283F),
    dangerSoft: Color(0x1FC4283F),
    skeletonBase: Color(0xFFEEE8FF),
    skeletonHighlight: Color(0xFFF8F5FF),
    scrim: Color(0x66120A24),
    shadow: Color(0x1F1B0D3E),
  );

  static ZScheme of(BuildContext context) =>
      Theme.of(context).extension<ZScheme>() ?? dark;

  @override
  ZScheme copyWith({
    Color? bg,
    Color? surface,
    Color? surfaceAlt,
    Color? surfaceRaised,
    Color? surfaceHover,
    Color? border,
    Color? borderStrong,
    Color? text,
    Color? textSecondary,
    Color? textMuted,
    Color? accent,
    Color? accentSoft,
    Color? accentStrong,
    Color? watched,
    Color? blue,
    Color? blueSoft,
    Color? success,
    Color? warning,
    Color? danger,
    Color? dangerSoft,
    Color? skeletonBase,
    Color? skeletonHighlight,
    Color? scrim,
    Color? shadow,
  }) {
    return ZScheme(
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      surfaceRaised: surfaceRaised ?? this.surfaceRaised,
      surfaceHover: surfaceHover ?? this.surfaceHover,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      text: text ?? this.text,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      accentStrong: accentStrong ?? this.accentStrong,
      watched: watched ?? this.watched,
      blue: blue ?? this.blue,
      blueSoft: blueSoft ?? this.blueSoft,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      dangerSoft: dangerSoft ?? this.dangerSoft,
      skeletonBase: skeletonBase ?? this.skeletonBase,
      skeletonHighlight: skeletonHighlight ?? this.skeletonHighlight,
      scrim: scrim ?? this.scrim,
      shadow: shadow ?? this.shadow,
    );
  }

  @override
  ZScheme lerp(ThemeExtension<ZScheme>? other, double t) {
    if (other is! ZScheme) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t) ?? a;
    return ZScheme(
      bg: c(bg, other.bg),
      surface: c(surface, other.surface),
      surfaceAlt: c(surfaceAlt, other.surfaceAlt),
      surfaceRaised: c(surfaceRaised, other.surfaceRaised),
      surfaceHover: c(surfaceHover, other.surfaceHover),
      border: c(border, other.border),
      borderStrong: c(borderStrong, other.borderStrong),
      text: c(text, other.text),
      textSecondary: c(textSecondary, other.textSecondary),
      textMuted: c(textMuted, other.textMuted),
      accent: c(accent, other.accent),
      accentSoft: c(accentSoft, other.accentSoft),
      accentStrong: c(accentStrong, other.accentStrong),
      watched: c(watched, other.watched),
      blue: c(blue, other.blue),
      blueSoft: c(blueSoft, other.blueSoft),
      success: c(success, other.success),
      warning: c(warning, other.warning),
      danger: c(danger, other.danger),
      dangerSoft: c(dangerSoft, other.dangerSoft),
      skeletonBase: c(skeletonBase, other.skeletonBase),
      skeletonHighlight: c(skeletonHighlight, other.skeletonHighlight),
      scrim: c(scrim, other.scrim),
      shadow: c(shadow, other.shadow),
    );
  }
}

abstract final class ZSpace {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;
  static const double xxxl = 64;
}

/// The colours of the identity, the same in both themes. See tool/brand.
abstract final class ZBrand {
  /// Behind the app icon and Zetti.
  static const Color violet = Color(0xFF6A3BF5);
  static const Color snow = Color(0xFFF7F4FF);
  static const Color black = Color(0xFF000000);
}

/// Soft corners, larger on larger things. [pill] is only for
/// things that are round by nature, such as progress lines.
abstract final class ZRadius {
  static const double xs = 6;
  static const double sm = 9;
  static const double md = 12;
  static const double lg = 14;
  static const double xl = 22;
  static const double pill = 999;
}

abstract final class ZMotion {
  static const Duration fast = Duration(milliseconds: 140);
  static const Duration normal = Duration(milliseconds: 220);
  static const Duration slow = Duration(milliseconds: 360);
  static const Curve enter = Curves.easeOutCubic;
  static const Curve exit = Curves.easeInCubic;
  static const Curve emphasized = Cubic(0.2, 0.0, 0.0, 1.0);
}

abstract final class ZLayout {
  static const double desktopBreakpoint = 1080;
  static const double tabletBreakpoint = 760;
  static const double sidebarWidth = 236;
  static const double railWidth = 84;
  static const double maxContentWidth = 1680;
  static const double playerMaxWidth = 1280;
}

BoxShadow zShadow(ZScheme colors, {double opacity = 1}) => BoxShadow(
  color: colors.shadow.withValues(alpha: colors.shadow.a * opacity),
  blurRadius: 36,
  offset: const Offset(0, 16),
);

BoxShadow zSoftShadow(ZScheme colors) => BoxShadow(
  color: colors.shadow.withValues(alpha: colors.shadow.a * 0.6),
  blurRadius: 18,
  offset: const Offset(0, 6),
);
