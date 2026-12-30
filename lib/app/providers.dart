import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/backup/backup_service.dart';
import '../data/local/app_database.dart';
import '../data/local/daos/download_dao.dart';
import '../data/phrases/phrase_library.dart';
import '../data/phrases/phrase_store.dart';
import '../data/repositories/catalog_repository.dart';
import '../data/repositories/library_repository.dart';
import '../data/repositories/settings_repository.dart';
import '../data/repositories/video_details_loader.dart';
import '../data/settings/app_settings.dart';
import '../data/youtube/data_source.dart';
import '../data/youtube/models.dart' show Video;
import '../data/youtube/engine_data_source.dart';
import '../data/youtube/fallback_data_source.dart';
import '../data/youtube/piped_invidious_data_source.dart';
import '../engine/zentro_engine.dart';
import '../playback/audio_handler.dart';
import '../playback/play_queue.dart';
import '../playback/player_controller.dart';
import '../playback/preloader.dart';
import '../playback/sleep_timer.dart';
import '../playback/source_manager.dart';
import '../playback/speed_memory.dart';
import '../playback/video_opener.dart';

// -----------------------------------------------------------------------------
// Infrastructure
// -----------------------------------------------------------------------------

/// Overridden in `main` with the opened database instance.
final Provider<AppDatabase> databaseProvider = Provider<AppDatabase>(
  (Ref ref) => throw StateError('databaseProvider must be overridden at startup'),
);

final Provider<SettingsRepository> settingsRepositoryProvider = Provider<SettingsRepository>(
  (Ref ref) => SettingsRepository(ref.watch(databaseProvider).settings),
);

/// Overridden at startup with the persisted settings so the first frame has
/// the correct theme and no flash of the wrong appearance.
final Provider<AppSettings> initialSettingsProvider = Provider<AppSettings>(
  (Ref ref) => const AppSettings(),
);

/// Search and descriptions: Zentro's own engine first, then public servers. No
/// API key, no quota.
final Provider<YouTubeDataSource> dataSourceProvider = Provider<YouTubeDataSource>(
  (Ref ref) => FallbackYouTubeDataSource(
    primary: const EngineDataSource(),
    secondary: PipedInvidiousDataSource(
      usePiped: () => ref.read(settingsControllerProvider).usePiped,
      invidiousServers: () => ref.read(settingsControllerProvider).invidiousServers,
    ),
  ),
);

final Provider<CatalogRepository> catalogRepositoryProvider = Provider<CatalogRepository>((Ref ref) {
  final AppDatabase database = ref.watch(databaseProvider);
  return CatalogRepository(
    source: ref.watch(dataSourceProvider),
    videos: database.videos,
    channels: database.channels,
    cache: database.cache,
  );
});

/// Grows with every library write (likes, history, playlists, imports…).
/// Lists watch it, so no screen keeps showing old data.
final StateProvider<int> libraryRevisionProvider = StateProvider<int>((Ref ref) => 0);

final Provider<LibraryRepository> libraryRepositoryProvider = Provider<LibraryRepository>((Ref ref) {
  final AppDatabase database = ref.watch(databaseProvider);
  final SettingsRepository settings = ref.watch(settingsRepositoryProvider);
  return LibraryRepository(
    library: database.library,
    videos: database.videos,
    interests: database.interests,
    settings: settings.load,
    onChanged: () => ref.read(libraryRevisionProvider.notifier).state++,
  );
});

final Provider<VideoDetailsLoader> videoDetailsLoaderProvider = Provider<VideoDetailsLoader>((Ref ref) {
  final VideoDetailsLoader loader = VideoDetailsLoader(
    ref.watch(catalogRepositoryProvider),
    onLoaded: () => ref.read(libraryRevisionProvider.notifier).state++,
  );
  ref.onDispose(loader.dispose);
  return loader;
});

/// Call after a backup was written straight into the database, so that every
/// screen shows the new data without a restart.
Future<void> refreshAfterImport(WidgetRef ref) async {
  final StateController<int> library = ref.read(libraryRevisionProvider.notifier);
  final StateController<int> feed = ref.read(recommendationsRevisionProvider.notifier);
  final PlayQueue queue = ref.read(playQueueProvider);
  await ref.read(settingsControllerProvider.notifier).reload();
  await queue.reload();
  library.state++;
  feed.state++;
}

final Provider<BackupService> backupServiceProvider = Provider<BackupService>(
  (Ref ref) => BackupService(ref.watch(databaseProvider)),
);

/// Resolves playable streams from the registered video sources.
final Provider<SourceManager> sourceManagerProvider = Provider<SourceManager>(
  (Ref ref) => SourceManager()..disabled = disabledSources(ref.read(initialSettingsProvider)),
);

/// The same sources for work in the background. A manager gives up a video as
/// soon as another is asked for, so the player has one to itself.
final Provider<SourceManager> quietSourcesProvider = Provider<SourceManager>((Ref ref) {
  final SourceManager sources = SourceManager()..disabled = disabledSources(ref.read(settingsControllerProvider));
  ref.listen<bool>(
    settingsControllerProvider.select((AppSettings s) => s.usePiped),
    (_, _) => sources.disabled = disabledSources(ref.read(settingsControllerProvider)),
  );
  return sources;
});

/// Where the subtitles are kept; tests keep them in memory.
final Provider<Future<PhraseStore> Function()> phraseStoreProvider = Provider<Future<PhraseStore> Function()>(
  (Ref ref) => PhraseStore.open,
);

final Provider<PhraseLibrary> phraseLibraryProvider = Provider<PhraseLibrary>((Ref ref) {
  final PhraseLibrary phrases = PhraseLibrary(
    open: ref.watch(phraseStoreProvider),
    library: ref.watch(libraryRepositoryProvider),
    downloads: ref.watch(databaseProvider).downloads,
    player: ref.watch(playbackControllerProvider),
    settings: () => ref.read(settingsControllerProvider),
    sources: SourceManager()..disabled = disabledSources(ref.read(settingsControllerProvider)),
  );
  ref.onDispose(phrases.dispose);
  return phrases;
});

Set<String> disabledSources(AppSettings settings) => settings.usePiped ? const <String>{} : const <String>{'piped'};

/// Tells the engine what the settings say about its sources.
Future<void> configureEngine(AppSettings settings) async {
  try {
    await ZentroEngine.ask(<String, Object?>{
      'do': 'configure',
      'region': settings.regionCode,
      'invidious': settings.invidiousServers,
    });
  } on EngineFailure {
    // The other sources go on without it.
  }
}

final Provider<Preloader> preloaderProvider = Provider<Preloader>((Ref ref) {
  final Preloader preloader = Preloader(
    ref.watch(sourceManagerProvider),
    enabled: () => ref.read(settingsControllerProvider).preload,
    maxLines: () => ref.read(settingsControllerProvider).maxStartLines,
    language: () => ref.read(settingsControllerProvider).spokenLanguage,
  );
  ref.onDispose(preloader.stop);
  return preloader;
});

/// The single app-wide playback controller. It lives for the whole session
/// so playback survives navigation: closing the watch page shrinks it into
/// the mini player instead of disposing the engine. Disposed only with the
/// provider scope.
final Provider<PlaybackController> playbackControllerProvider = Provider<PlaybackController>(
  (Ref ref) {
    final PlaybackController controller = PlaybackController(
      sourceManager: ref.watch(sourceManagerProvider),
      autoplay: ref.read(initialSettingsProvider).autoplay,
      audioLanguage: ref.read(initialSettingsProvider).spokenLanguage,
    )..maxLines = ref.read(initialSettingsProvider).maxStartLines;
    ref.onDispose(controller.dispose);
    return controller;
  },
);

/// Gives every channel its own speed. Watched by the app itself, so that it
/// also works with no watch page open.
final Provider<SpeedMemory> speedMemoryProvider = Provider<SpeedMemory>((Ref ref) {
  final AppDatabase database = ref.watch(databaseProvider);
  final SpeedMemory memory = SpeedMemory(
    player: ref.watch(playbackControllerProvider),
    speeds: database.speeds,
    channelOf: (String videoId) async => (await database.videos.get(videoId))?.channelId,
    defaultSpeed: () => ref.read(settingsControllerProvider).defaultSpeed,
  );
  ref.onDispose(memory.dispose);
  return memory;
});

final Provider<SleepTimer> sleepTimerProvider = Provider<SleepTimer>((Ref ref) {
  final SleepTimer timer = SleepTimer()..attach(ref.watch(playbackControllerProvider));
  ref.onDispose(timer.dispose);
  return timer;
});

final Provider<VideoOpener> videoOpenerProvider = Provider<VideoOpener>(
  (Ref ref) => VideoOpener(
    player: ref.watch(playbackControllerProvider),
    library: ref.watch(libraryRepositoryProvider),
    downloads: ref.watch(databaseProvider).downloads,
  ),
);

final Provider<PlayQueue> playQueueProvider = Provider<PlayQueue>((Ref ref) {
  final LibraryRepository library = ref.watch(libraryRepositoryProvider);
  final PlayQueue queue = PlayQueue(
    player: ref.watch(playbackControllerProvider),
    store: ref.watch(databaseProvider).queue,
    sleep: ref.watch(sleepTimerProvider),
    // Whoever fills a queue has asked for these videos, autoplay or not.
    open: (String id) => ref.read(videoOpenerProvider).open(id, play: true),
    onFinished: (String id, Duration duration) => library.updateProgress(id, duration, duration),
    onProgress: (String id, Duration position, Duration duration) =>
        unawaited(library.updateProgress(id, position, duration).catchError((Object _) {})),
    onStarted: (Video video) async {
      try {
        // The queue may know no more than the id.
        final Video known = await ref.read(databaseProvider).videos.get(video.id) ?? video;
        activeAudioHandler?.updateMetadata(known);
        await library.recordWatchStart(known);
      } catch (_) {
        // The video plays all the same.
      }
    },
    isOnline: () => ref.read(isOnlineProvider),
    isHere: (String id) async {
      for (final DownloadRecord r in await ref.read(databaseProvider).downloads.completedForVideo(id)) {
        if (await File(r.videoPath).exists()) return true;
      }
      return false;
    },
  );
  activeAudioHandler?.queue = queue;
  ref.onDispose(() {
    activeAudioHandler?.queue = null;
    queue.dispose();
  });
  return queue;
});

/// Whether the user liked [videoId] on this device.
final isLikedProvider = FutureProvider.autoDispose.family<bool, String>((Ref ref, String id) {
  ref.watch(libraryRevisionProvider);
  return ref.watch(libraryRepositoryProvider).isLiked(id);
});

/// Whether the user is subscribed to the channel on this device.
final isSubscribedProvider = FutureProvider.autoDispose.family<bool, String>((Ref ref, String id) {
  ref.watch(libraryRevisionProvider);
  return ref.watch(libraryRepositoryProvider).isSubscribed(id);
});

/// Bumped whenever a recommendation signal changes (like, not-interested,
/// watched progress saved with a new category, profile reset) so feeds refresh.
final recommendationsRevisionProvider = StateProvider<int>((Ref ref) => 0);

// -----------------------------------------------------------------------------
// Settings
// -----------------------------------------------------------------------------

class SettingsController extends StateNotifier<AppSettings> {
  SettingsController(this._repository, AppSettings initial) : super(initial);

  final SettingsRepository _repository;

  Future<bool> update(AppSettings next) async {
    final AppSettings previous = state;
    state = next;
    try {
      await _repository.save(next);
      return true;
    } catch (_) {
      state = previous;
      return false;
    }
  }

  Future<void> reload() async {
    state = await _repository.load();
  }

  Future<bool> setTheme(ThemePreference theme) => update(state.copyWith(theme: theme));
  Future<bool> setRegion(String regionCode) => update(state.copyWith(regionCode: regionCode));
  Future<bool> setLanguage(String languageCode) =>
      update(state.copyWith(languageCode: languageCode));
  Future<bool> setRecordHistory(bool value) => update(state.copyWith(recordHistory: value));
  Future<bool> setAutoplay(bool value) => update(state.copyWith(autoplay: value));
  Future<bool> setResumePlayback(bool value) => update(state.copyWith(resumePlayback: value));
  Future<bool> setPersonalization(bool value) => update(state.copyWith(personalization: value));
  Future<bool> setBackgroundPlayback(bool value) =>
      update(state.copyWith(backgroundPlayback: value));
  Future<bool> setZettiSound(bool value) => update(state.copyWith(zettiSound: value));
  Future<bool> setAudioLanguage(String value) => update(state.copyWith(audioLanguage: value));
  Future<bool> setBestQualityAtStart(bool value) => update(state.copyWith(bestQualityAtStart: value));
  Future<bool> setPreload(bool value) => update(state.copyWith(preload: value));
  Future<bool> setDefaultSpeed(double value) => update(state.copyWith(defaultSpeed: value));
  Future<bool> setTunnel(bool value) => update(state.copyWith(tunnel: value));
  Future<bool> setTunnelOnMobile(bool value) => update(state.copyWith(tunnelOnMobile: value));
  Future<bool> setTunnelLimit(int megabytes) => update(state.copyWith(tunnelLimitMb: megabytes));
  Future<bool> setKeepCaptions(bool value) => update(state.copyWith(keepCaptions: value));
  Future<bool> setVertical(bool value) => update(state.copyWith(vertical: value));
  Future<bool> setVerticalAheadOnMobile(bool value) => update(state.copyWith(verticalAheadOnMobile: value));
  Future<bool> setVerticalReminder(int minutes) => update(state.copyWith(verticalReminderMinutes: minutes));
  Future<bool> setUsePiped(bool value) => update(state.copyWith(usePiped: value));
  Future<bool> setInvidiousServers(List<String> value) => update(state.copyWith(invidiousServers: value));
  Future<bool> resetRecommendationProfile() =>
      update(state.copyWith(recommendationResetAtMs: DateTime.now().millisecondsSinceEpoch));
}

final StateNotifierProvider<SettingsController, AppSettings> settingsControllerProvider =
    StateNotifierProvider<SettingsController, AppSettings>((Ref ref) {
      return SettingsController(
        ref.watch(settingsRepositoryProvider),
        ref.watch(initialSettingsProvider),
      );
    });

final Provider<bool> isRecordingHistoryProvider = Provider<bool>(
  (Ref ref) => ref.watch(settingsControllerProvider).recordHistory,
);

// -----------------------------------------------------------------------------
// Connectivity
// -----------------------------------------------------------------------------

final StreamProvider<List<ConnectivityResult>> connectivityProvider =
    StreamProvider<List<ConnectivityResult>>(
      (Ref ref) => Connectivity().onConnectivityChanged,
    );

final Provider<bool> isOnlineProvider = Provider<bool>((Ref ref) {
  return ref.watch(connectivityProvider).maybeWhen(
    data: (List<ConnectivityResult> results) =>
        !results.contains(ConnectivityResult.none) && results.isNotEmpty,
    orElse: () => true,
  );
});
