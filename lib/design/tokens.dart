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
    bg: Color(0xFF080A0F),
    surface: Color(0xFF0E121A),
    surfaceAlt: Color(0xFF121722),
    surfaceRaised: Color(0xFF171D29),
    surfaceHover: Color(0xFF1D2432),
    border: Color(0xFF202736),
    borderStrong: Color(0xFF2E3749),
    text: Color(0xFFF2F4F9),
    textSecondary: Color(0xFFA5ACBC),
    textMuted: Color(0xFF6E7689),
    accent: Color(0xFF8474FF),
    accentSoft: Color(0x248474FF),
    accentStrong: Color(0xFF9C8FFF),
    blue: Color(0xFF4C8DFF),
    blueSoft: Color(0x1F4C8DFF),
    success: Color(0xFF45D6A0),
    warning: Color(0xFFF4B860),
    danger: Color(0xFFFF7088),
    dangerSoft: Color(0x24FF7088),
    skeletonBase: Color(0xFF141A25),
    skeletonHighlight: Color(0xFF1F2735),
    scrim: Color(0xCC000000),
    shadow: Color(0x66000000),
  );

  static const ZScheme light = ZScheme(
    bg: Color(0xFFF5F6FA),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFEDF0F6),
    surfaceRaised: Color(0xFFFFFFFF),
    surfaceHover: Color(0xFFE9EDF5),
    border: Color(0xFFE1E5EE),
    borderStrong: Color(0xFFCBD1DE),
    text: Color(0xFF0C111C),
    textSecondary: Color(0xFF515B70),
    textMuted: Color(0xFF838C9F),
    accent: Color(0xFF6552E8),
    accentSoft: Color(0x1F6552E8),
    accentStrong: Color(0xFF5340D6),
    blue: Color(0xFF2563EB),
    blueSoft: Color(0x142563EB),
    success: Color(0xFF0E9F6E),
    warning: Color(0xFFB7791F),
    danger: Color(0xFFD93A54),
    dangerSoft: Color(0x1FD93A54),
    skeletonBase: Color(0xFFE8EBF2),
    skeletonHighlight: Color(0xFFF4F6FA),
    scrim: Color(0x66000000),
    shadow: Color(0x1A1B2233),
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

abstract final class ZRadius {
  static const double xs = 6;
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 18;
  static const double xl = 24;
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
  static const double sidebarWidth = 244;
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
