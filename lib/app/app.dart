import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/constants.dart';
import '../core/l10n/app_strings.dart';
import '../data/settings/app_settings.dart';
import '../design/theme.dart';
import '../design/tokens.dart';
import '../playback/audio_handler.dart';
import 'providers.dart';
import 'router.dart';

class ZentroApp extends ConsumerStatefulWidget {
  const ZentroApp({super.key});

  @override
  ConsumerState<ZentroApp> createState() => _ZentroAppState();
}

class _ZentroAppState extends ConsumerState<ZentroApp> {
  static const MethodChannel _deepLinks = MethodChannel('app.zentro/deep_links');

  @override
  void initState() {
    super.initState();
    // Warm-start deep links (app already running): the native side
    // forwards onNewIntent URIs here; cold starts go through go_router's
    // redirect in router.dart instead.
    _deepLinks.setMethodCallHandler((MethodCall call) async {
      if (call.method != 'open') return;
      final Uri? uri = Uri.tryParse('${call.arguments ?? ''}');
      if (uri == null) return;
      final String? target = deepLinkTarget(uri);
      if (target != null) {
        ref.read(routerProvider).go(target);
      }
    });
  }

  @override
  void dispose() {
    _deepLinks.setMethodCallHandler(null);
    super.dispose();
  }

  ThemeMode _themeMode(ThemePreference preference) {
    return switch (preference) {
      ThemePreference.system => ThemeMode.system,
      ThemePreference.dark => ThemeMode.dark,
      ThemePreference.light => ThemeMode.light,
    };
  }

  @override
  Widget build(BuildContext context) {
    final AppSettings settings = ref.watch(settingsControllerProvider);
    ref.listen<bool>(
      settingsControllerProvider.select((AppSettings s) => s.autoplay),
      (bool? _, bool next) => ref.read(playbackControllerProvider).autoplay = next,
    );
    ref.listen<bool>(
      settingsControllerProvider.select((AppSettings s) => s.backgroundPlayback),
      (bool? _, bool next) => activeAudioHandler?.setEnabled(next),
    );
    return MaterialApp.router(
      title: appName,
      debugShowCheckedModeBanner: false,
      locale: Locale(settings.languageCode),
      supportedLocales: <Locale>[for (final String code in supportedLanguages.keys) Locale(code)],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppStringsDelegate(),
        // Material, Cupertino and widget texts of the interface packages.
        ...GlobalMaterialLocalizations.delegates,
      ],
      localeResolutionCallback: (Locale? locale, Iterable<Locale> supported) {
        if (locale == null) return const Locale('en');
        for (final Locale candidate in supported) {
          if (candidate.languageCode == locale.languageCode) return candidate;
        }
        return const Locale('en');
      },
      theme: buildZTheme(Brightness.light),
      darkTheme: buildZTheme(Brightness.dark),
      themeMode: _themeMode(settings.theme),
      themeAnimationDuration: ZMotion.normal,
      themeAnimationCurve: ZMotion.emphasized,
      routerConfig: ref.watch(routerProvider),
      scrollBehavior: const _ZScrollBehavior(),
      builder: (BuildContext context, Widget? child) {
        final bool dark = Theme.of(context).brightness == Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}

/// Desktop users expect to drag a list with the mouse, while touch devices
/// keep their normal scrolling physics.
class _ZScrollBehavior extends MaterialScrollBehavior {
  const _ZScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => <PointerDeviceKind>{
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
  };
}
