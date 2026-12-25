import 'dart:async';
import 'dart:io';
import 'dart:ui' show FlutterView;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/legacy.dart';

import 'app/profile_controller.dart';
import 'app/app.dart';
import 'app/providers.dart';
import 'core/constants.dart';
import 'core/l10n/app_strings.dart';
import 'data/local/app_database.dart';
import 'data/repositories/settings_repository.dart';
import 'data/settings/app_settings.dart';
import 'design/logo.dart';
import 'design/theme.dart';
import 'design/tokens.dart';
import 'design/zetti3d/zetti_scene.dart';
import 'engine/zentro_engine.dart';
import 'playback/audio_handler.dart';
import 'playback/player_controller.dart';
import 'playback/source_manager.dart';
import 'core/guarded_http.dart';
import 'core/native_licenses.dart';

Future<void> main() => runZentro();

/// [overrides] lets the checks in integration_test/ answer file dialogs.
Future<void> runZentro({List<Override> overrides = const <Override>[]}) async {
  WidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = GuardedHttp();
  // Initialises the libmpv/libmpv-android engine used by the player.
  MediaKit.ensureInitialized();
  registerNativeLicenses();

  if (isWindows) {
    await windowManager.ensureInitialized();
    const WindowOptions options = WindowOptions(
      size: Size(1440, 920),
      minimumSize: Size(1000, 700),
      center: true,
      title: 'Zentro',
      backgroundColor: Color(0xFF000000),
      titleBarStyle: TitleBarStyle.normal,
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  }

  if (isAndroid) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    // media_kit cannot render video through EGL on Android emulators
    // (black surface, EGL_BAD_ATTRIBUTE). Detect the emulator here, before
    // any PlaybackController exists, so the controller can pick the
    // mediacodec_embed output instead. See player_controller.dart.
    try {
      androidEmulatorPlayback =
          await const MethodChannel('app.zentro/device').invokeMethod<bool>('isEmulator') ?? false;
    } catch (_) {
      androidEmulatorPlayback = false;
    }
  }

  AppSettings settings = const AppSettings();

  final AppDatabase database;
  try {
    database = await AppDatabase.open();
  } catch (error) {
    // The saved language is in the database that failed to open.
    final AppStrings strings = stringsForLocale(Platform.localeName);
    runApp(_BootstrapFailureApp(
      title: strings.startupFailed,
      message: strings.startupFailedText,
      detail: '$error',
    ));
    return;
  }

  try {
    settings = await SettingsRepository(database.settings).load();
  } catch (_) {
    settings = const AppSettings();
  }

  final ProfileState profile = await ProfileController.load(database.db);

  unawaited(configureEngine(settings));
  // A visitor's mark from YouTube, so that the first video need not wait for it.
  unawaited(ZentroEngine.ask(const <String, Object?>{'do': 'warm'}).then((_) {}, onError: (Object _) {}));
  final SourceManager sources = SourceManager()..disabled = disabledSources(settings);

  PlaybackController? sharedController;
  if (isAndroid) {
    // One controller instance backs both the UI player and the MediaSession
    // handler, so lock-screen/media controls drive the same playback.
    sharedController = PlaybackController(
      sourceManager: sources,
      autoplay: settings.autoplay,
      audioLanguage: settings.spokenLanguage,
    )..maxLines = settings.maxStartLines;
    try {
      await AudioService.init<PlaybackAudioHandler>(
        builder: () => PlaybackAudioHandler(
          sharedController!,
          enabled: settings.backgroundPlayback,
        ),
        config: AudioServiceConfig(
          androidNotificationChannelId: 'app.zentro.playback',
          androidNotificationChannelName: stringsForLocale(settings.languageCode).playback,
          androidNotificationIcon: 'mipmap/launcher_icon',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
          androidShowNotificationBadge: false,
        ),
      );
    } catch (_) {
      // Background audio is best-effort; the in-app player still works.
    }
  }

  runApp(
    ProviderScope(
      overrides: <Override>[
        databaseProvider.overrideWithValue(database),
        initialSettingsProvider.overrideWithValue(settings),
        sourceManagerProvider.overrideWithValue(sources),
        initialProfileProvider.overrideWithValue(profile),
        if (sharedController != null)
          playbackControllerProvider.overrideWithValue(sharedController),
        ...overrides,
      ],
      child: const ZentroApp(),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback(_warmUpZetti);
}

/// Prepares the 3D Zetti once a frame is really on screen, so the shader
/// compile never delays startup. On Android audio_service runs [main] in a
/// second engine that has no screen; that one never gets here.
void _warmUpZetti(Duration _) {
  final bool onScreen = WidgetsBinding.instance.platformDispatcher.views
      .any((FlutterView view) => !view.physicalSize.isEmpty);
  if (onScreen) {
    unawaited(ZettiScene.warmUp());
  } else {
    WidgetsBinding.instance.addPostFrameCallback(_warmUpZetti);
  }
}

class _BootstrapFailureApp extends StatelessWidget {
  const _BootstrapFailureApp({
    required this.title,
    required this.message,
    required this.detail,
  });

  final String title;
  final String message;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: appName,
      theme: buildZTheme(Brightness.dark),
      home: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(ZSpace.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const ZAppTile(size: 76),
                  const SizedBox(height: ZSpace.lg),
                  Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: ZSpace.sm),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: ZScheme.of(context).textSecondary,
                    ),
                  ),
                  const SizedBox(height: ZSpace.md),
                  Text(
                    detail,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: ZScheme.of(context).textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
