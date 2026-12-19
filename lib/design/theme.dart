
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

FontWeight _weight(int value) {
  if (value <= 100) return FontWeight.w100;
  if (value <= 200) return FontWeight.w200;
  if (value <= 300) return FontWeight.w300;
  if (value <= 400) return FontWeight.w400;
  if (value <= 500) return FontWeight.w500;
  if (value <= 600) return FontWeight.w600;
  if (value <= 700) return FontWeight.w700;
  if (value <= 800) return FontWeight.w800;
  return FontWeight.w900;
}

TextStyle zText({
  required double size,
  int weight = 400,
  double? height,
  double spacing = 0,
  Color? color,
  String family = 'Manrope',
}) {
  return TextStyle(
    fontFamily: family,
    // Sora has Latin letters only; Cyrillic headings use the body font instead
    // of whatever the system would pick.
    fontFamilyFallback: family == 'Manrope' ? null : const <String>['Manrope'],
    fontSize: size,
    height: height,
    letterSpacing: spacing,
    color: color,
    fontWeight: _weight(weight),
    fontVariations: <FontVariation>[FontVariation('wght', weight.toDouble())],
  );
}

TextTheme zTextTheme(ZScheme c) {
  return TextTheme(
    displayLarge: zText(size: 56, weight: 700, height: 1.04, spacing: -1.8, color: c.text, family: 'Sora'),
    displayMedium: zText(size: 44, weight: 700, height: 1.06, spacing: -1.3, color: c.text, family: 'Sora'),
    displaySmall: zText(size: 34, weight: 600, height: 1.1, spacing: -0.8, color: c.text, family: 'Sora'),
    headlineLarge: zText(size: 30, weight: 600, height: 1.15, spacing: -0.6, color: c.text, family: 'Sora'),
    headlineMedium: zText(size: 26, weight: 600, height: 1.2, spacing: -0.4, color: c.text, family: 'Sora'),
    headlineSmall: zText(size: 22, weight: 600, height: 1.25, spacing: -0.2, color: c.text, family: 'Sora'),
    titleLarge: zText(size: 20, weight: 600, height: 1.3, spacing: -0.2, color: c.text),
    titleMedium: zText(size: 16, weight: 600, height: 1.35, spacing: -0.1, color: c.text),
    titleSmall: zText(size: 14, weight: 600, height: 1.35, color: c.text),
    bodyLarge: zText(size: 16, weight: 400, height: 1.55, color: c.text),
    bodyMedium: zText(size: 14, weight: 400, height: 1.5, color: c.text),
    bodySmall: zText(size: 12.5, weight: 400, height: 1.45, color: c.textSecondary),
    labelLarge: zText(size: 14, weight: 600, height: 1.2, spacing: 0.1, color: c.text),
    labelMedium: zText(size: 12, weight: 600, height: 1.2, spacing: 0.2, color: c.text),
    labelSmall: zText(size: 10.5, weight: 700, height: 1.2, spacing: 1.2, color: c.textSecondary),
  );
}

ThemeData buildZTheme(Brightness brightness) {
  final bool dark = brightness == Brightness.dark;
  final ZScheme c = dark ? ZScheme.dark : ZScheme.light;

  final ColorScheme scheme = ColorScheme(
    brightness: brightness,
    primary: c.accent,
    onPrimary: dark ? Colors.white : Colors.white,
    primaryContainer: c.accentSoft,
    onPrimaryContainer: c.text,
    secondary: c.blue,
    onSecondary: Colors.white,
    secondaryContainer: c.blueSoft,
    onSecondaryContainer: c.text,
    tertiary: c.accentStrong,
    onTertiary: Colors.white,
    error: c.danger,
    onError: Colors.white,
    errorContainer: c.dangerSoft,
    onErrorContainer: c.text,
    surface: c.surface,
    onSurface: c.text,
    surfaceContainerHighest: c.surfaceRaised,
    onSurfaceVariant: c.textSecondary,
    outline: c.borderStrong,
    outlineVariant: c.border,
    shadow: c.shadow,
    scrim: c.scrim,
    inverseSurface: c.text,
    onInverseSurface: c.bg,
    inversePrimary: c.accentStrong,
  );

  final TextTheme textTheme = zTextTheme(c);
  final RoundedRectangleBorder cardShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(ZRadius.lg),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.bg,
    canvasColor: c.bg,
    fontFamily: 'Manrope',
    textTheme: textTheme,
    extensions: <ThemeExtension<dynamic>>[c],
    visualDensity: VisualDensity.standard,
    splashFactory: InkRipple.splashFactory,
    focusColor: c.accentSoft,
    hoverColor: c.surfaceHover.withValues(alpha: 0.6),
    highlightColor: c.accentSoft.withValues(alpha: 0.5),
    dividerColor: c.border,
    disabledColor: c.textMuted.withValues(alpha: 0.5),
    appBarTheme: AppBarThemeData(
      backgroundColor: c.bg,
      foregroundColor: c.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: textTheme.titleLarge,
      iconTheme: IconThemeData(color: c.textSecondary, size: 20),
      actionsIconTheme: IconThemeData(color: c.textSecondary, size: 20),
      toolbarHeight: 64,
    ),
    cardTheme: CardThemeData(
      color: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: cardShape,
      clipBehavior: Clip.antiAlias,
    ),
    dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
    iconTheme: IconThemeData(color: c.textSecondary, size: 20),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.accent,
        foregroundColor: Colors.white,
        disabledBackgroundColor: c.surfaceRaised,
        disabledForegroundColor: c.textMuted,
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ZRadius.pill)),
        textStyle: zText(size: 14, weight: 700, color: Colors.white),
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.text,
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
        side: BorderSide(color: c.borderStrong),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ZRadius.pill)),
        textStyle: zText(size: 14, weight: 600, color: c.text),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.textSecondary,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: ZSpace.sm),
        textStyle: zText(size: 14, weight: 600, color: c.textSecondary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ZRadius.sm)),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: c.textSecondary,
        highlightColor: c.accentSoft,
        minimumSize: const Size(40, 40),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ZRadius.pill)),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: c.surfaceAlt,
      hintStyle: zText(size: 14, weight: 400, color: c.textMuted),
      labelStyle: zText(size: 13, weight: 500, color: c.textSecondary),
      helperStyle: zText(size: 12, weight: 400, color: c.textMuted),
      errorStyle: zText(size: 12, weight: 500, color: c.danger),
      contentPadding: const EdgeInsets.symmetric(horizontal: ZSpace.md, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(ZRadius.md),
        borderSide: BorderSide(color: c.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(ZRadius.md),
        borderSide: BorderSide(color: c.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(ZRadius.md),
        borderSide: BorderSide(color: c.accent.withValues(alpha: 0.7), width: 1.4),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(ZRadius.md),
        borderSide: BorderSide(color: c.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(ZRadius.md),
        borderSide: BorderSide(color: c.danger, width: 1.4),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.surfaceAlt,
      selectedColor: c.text,
      disabledColor: c.surfaceAlt,
      side: BorderSide(color: c.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ZRadius.pill)),
      padding: const EdgeInsets.symmetric(horizontal: ZSpace.sm, vertical: 7),
      labelStyle: zText(size: 12.5, weight: 600, color: c.textSecondary),
      secondaryLabelStyle: zText(size: 12.5, weight: 600, color: c.bg),
      showCheckmark: false,
      pressElevation: 0,
      elevation: 0,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.surfaceRaised,
      contentTextStyle: zText(size: 13.5, weight: 500, color: c.text),
      actionTextColor: c.accent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ZRadius.md),
        side: BorderSide(color: c.border),
      ),
      insetPadding: const EdgeInsets.all(ZSpace.md),
      elevation: 8,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 24,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ZRadius.xl)),
      titleTextStyle: zText(size: 20, weight: 600, color: c.text, family: 'Sora'),
      contentTextStyle: zText(size: 14, weight: 400, color: c.textSecondary, height: 1.5),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: c.surface,
      modalBarrierColor: c.scrim,
      showDragHandle: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(ZRadius.xl)),
      ),
      elevation: 0,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      textStyle: zText(size: 13.5, weight: 500, color: c.text),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ZRadius.md),
        side: BorderSide(color: c.border),
      ),
      elevation: 18,
      position: PopupMenuPosition.under,
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: c.text,
      unselectedLabelColor: c.textMuted,
      indicatorColor: c.accent,
      indicatorSize: TabBarIndicatorSize.label,
      dividerColor: Colors.transparent,
      labelStyle: zText(size: 13.5, weight: 600, color: c.text),
      unselectedLabelStyle: zText(size: 13.5, weight: 500, color: c.textMuted),
      overlayColor: WidgetStatePropertyAll<Color>(c.accentSoft),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: c.accent,
      inactiveTrackColor: c.borderStrong,
      thumbColor: Colors.white,
      overlayColor: c.accentSoft,
      trackHeight: 3,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.accent,
      linearTrackColor: c.surfaceRaised,
      circularTrackColor: c.surfaceRaised,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: BorderRadius.circular(ZRadius.xs),
        border: Border.all(color: c.border),
      ),
      textStyle: zText(size: 12, weight: 500, color: c.text),
      waitDuration: const Duration(milliseconds: 500),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll<Color>(c.borderStrong),
      thickness: const WidgetStatePropertyAll<double>(6),
      radius: const Radius.circular(3),
      crossAxisMargin: 2,
    ),
    splashColor: c.accentSoft,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: <TargetPlatform, PageTransitionsBuilder>{
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
      },
    ),
  );
}
