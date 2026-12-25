import 'dart:async';

import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/constants.dart';
import '../core/l10n/app_strings.dart';
import '../data/settings/app_settings.dart';
import '../data/youtube/models.dart' show Video;
import '../design/components.dart' show ZVideoIntent;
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
    ref.listen<String>(
      settingsControllerProvider.select((AppSettings s) => s.spokenLanguage),
      (String? _, String next) => ref.read(playbackControllerProvider).audioLanguage = next,
    );
    ref.listen<bool>(
      settingsControllerProvider.select((AppSettings s) => s.autoplay),
      (bool? _, bool next) => ref.read(playbackControllerProvider).autoplay = next,
    );
    ref.listen<bool>(
      settingsControllerProvider.select((AppSettings s) => s.backgroundPlayback),
      (bool? _, bool next) => activeAudioHandler?.setEnabled(next),
    );
    ref.listen<int?>(
      settingsControllerProvider.select((AppSettings s) => s.maxStartLines),
      (int? _, int? next) => ref.read(playbackControllerProvider).maxLines = next,
    );
    ref.listen<bool>(
      settingsControllerProvider.select((AppSettings s) => s.usePiped),
      (bool? _, bool _) => ref.read(sourceManagerProvider).disabled = disabledSources(ref.read(settingsControllerProvider)),
    );
    ref.listen<(String, List<String>)>(
      settingsControllerProvider.select((AppSettings s) => (s.regionCode, s.invidiousServers)),
      (_, _) => unawaited(configureEngine(ref.read(settingsControllerProvider))),
    );
    return ZVideoIntent(
      onIntent: (Video video, {required bool touch, required bool started}) {
        if (video.isLive) return;
        ref.read(preloaderProvider).hint(video.id, started: started, after: touch ? Duration.zero : const Duration(milliseconds: 250));
      },
      onEnd: () => ref.read(preloaderProvider).stop(),
      child: _app(settings),
    );
  }

  Widget _app(AppSettings settings) {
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
