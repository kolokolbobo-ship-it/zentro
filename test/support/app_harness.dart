import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show FlutterExceptionHandler;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Page;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zentro/app/app.dart';
import 'package:zentro/app/providers.dart';
import 'package:zentro/app/router.dart';
import 'package:zentro/app/youtube_transfer_controller.dart';
import 'package:zentro/core/cancellation.dart';
import 'package:zentro/core/constants.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/repositories/settings_repository.dart';
import 'package:zentro/data/phrases/phrase_store.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/data/youtube/data_source.dart';
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/player_controller.dart';
import 'package:zentro/playback/sources/source_utils.dart';

import 'fake_vertical.dart';
import 'fake_youtube.dart';

/// A catalog without a network. Titles are long on purpose.
class FakeCatalog implements YouTubeDataSource {
  static const List<String> topics = <String>[
    'music', 'gaming', 'news', 'movies', 'sports', 'comedy', 'science', 'tech',
  ];

  final List<String> detailRequests = <String>[];

  static Video make(String id, {String channel = 'UC1', String? topic}) => Video(
    id: id,
    title: 'A rather long video title that always needs two lines, number $id',
    channelId: channel,
    channelTitle: 'Channel with quite a long name $channel',
    description: 'Description of $id. ' * 12,
    categoryId: topic,
    viewCount: 1234567,
    duration: const Duration(minutes: 12, seconds: 34),
    publishedAt: DateTime(2026, 11, 2),
  );

  static Channel makeChannel(String id) => Channel(
    id: id,
    title: 'Channel with quite a long name $id',
    description: 'What this channel is about. ' * 6,
    subscriberCount: 1234567,
    videoCount: 321,
  );

  static Playlist makePlaylist(int i) => Playlist(
    id: 'PL$i',
    title: 'A playlist with a long name that wraps, number $i',
    channelTitle: 'Channel with quite a long name',
    description: 'Playlist description',
    itemCount: 12 + i,
  );

  Page<Video> _videos(String prefix, {String? topic, String channel = 'UC1'}) => Page<Video>(
    items: <Video>[for (int i = 0; i < 8; i++) make('$prefix$i', topic: topic, channel: channel)],
    nextPageToken: 'next',
  );

  @override
  Future<Page<Video>> searchVideos(SearchQuery query, {required String regionCode, required String language, String? pageToken, RequestCanceller? canceller}) async => _videos('search${pageToken ?? ''}');
  @override
  Future<Page<Channel>> searchChannels(SearchQuery query, {required String regionCode, required String language, String? pageToken, RequestCanceller? canceller}) async =>
      Page<Channel>(items: <Channel>[for (int i = 0; i < 4; i++) makeChannel('UC$i')], nextPageToken: 'next');
  @override
  Future<Page<Playlist>> searchPlaylists(SearchQuery query, {required String regionCode, required String language, String? pageToken, RequestCanceller? canceller}) async =>
      Page<Playlist>(items: <Playlist>[for (int i = 0; i < 4; i++) makePlaylist(i)], nextPageToken: 'next');
  @override
  Future<Video> video(String id, {RequestCanceller? canceller}) async {
    detailRequests.add(id);
    return make(id);
  }

  @override
  Future<List<Video>> videosByIds(List<String> ids, {RequestCanceller? canceller}) async => ids.map(make).toList();
  @override
  Future<Channel> channel(String id, {RequestCanceller? canceller}) async => makeChannel(id);
  @override
  Future<Page<Video>> channelUploads({required String channelId, String? uploadsPlaylistId, String? pageToken, RequestCanceller? canceller}) async => _videos('up$channelId', channel: channelId);
  @override
  Future<Page<Video>> channelPopular(String channelId, {String? pageToken, RequestCanceller? canceller}) async => _videos('pop', channel: channelId);
  @override
  Future<Page<Playlist>> channelPlaylists(String channelId, {String? pageToken, RequestCanceller? canceller}) async =>
      Page<Playlist>(items: <Playlist>[for (int i = 0; i < 4; i++) makePlaylist(i)]);
  @override
  Future<Page<Video>> popular({String? categoryId, String regionCode = 'US', String? pageToken, RequestCanceller? canceller}) async => _videos('pop${categoryId ?? ''}', topic: categoryId);
  @override
  Future<List<VideoCategory>> categories({String regionCode = 'US', RequestCanceller? canceller}) async =>
      <VideoCategory>[for (final String t in topics) VideoCategory(id: t, title: t)];
  @override
  Future<Playlist> playlist(String id, {RequestCanceller? canceller}) async => makePlaylist(1);
  @override
  Future<Page<Video>> playlistVideos(String playlistId, {String? pageToken, RequestCanceller? canceller}) async => _videos('list');
}

/// A player without an engine: nothing is loaded and nothing plays.
class FakePlayback extends ChangeNotifier implements PlaybackController {
  final List<String> loaded = <String>[];

  @override
  bool autoplay = true;

  @override
  String audioLanguage = originalAudio;

  @override
  String? get videoId => null;

  @override
  Future<void> load(String videoId, {bool live = false, bool force = false, Duration startAt = Duration.zero, bool? play}) async {
    loaded.add(videoId);
  }

  @override
  void markMetadataReceived() {}

  @override
  bool get wantsToPlay => false;

  @override
  Future<void> pause() async {}

  @override
  PlaybackSnapshot get snapshot => const PlaybackSnapshot(
    status: PlaybackStatus.idle,
    videoId: null,
    position: Duration.zero,
    duration: Duration.zero,
    buffered: Duration.zero,
    volume: 100,
    muted: false,
    rate: 1,
    isLive: false,
    qualities: <PlaybackQuality>[],
    selectedQualityId: null,
    audioTracks: <PlaybackAudioTrack>[],
    selectedSubtitleId: null,
    subtitles: <PlaybackSubtitle>[],
    fit: PlayerFit.contain,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

/// The whole app on an in-memory database and [FakeCatalog].
class AppHarness {
  AppHarness._(this.tester, this.database, this.catalog, this.boundary);

  final WidgetTester tester;
  final AppDatabase database;
  final FakeCatalog catalog;
  final GlobalKey boundary;

  static final List<Directory> _temporary = <Directory>[];

  /// A folder of this test file. Other files run at the same time and have
  /// their own, which must be left alone: Linux deletes even an open database.
  static String temporaryFolder(String name) {
    final Directory folder = Directory.systemTemp.createTempSync(name);
    _temporary.add(folder);
    return folder.path;
  }

  static Future<void> loadFonts() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // Called from setUpAll, so this runs after the last test of the file.
    addTearDown(() {
      for (final Directory folder in _temporary) {
        try {
          folder.deleteSync(recursive: true);
        } on FileSystemException {
          // Windows keeps files that are still open.
        }
      }
    });
    final List<dynamic> manifest =
        jsonDecode(await rootBundle.loadString('FontManifest.json')) as List<dynamic>;
    for (final Map<String, dynamic> family in manifest.cast<Map<String, dynamic>>()) {
      final FontLoader loader = FontLoader(family['family'] as String);
      for (final Map<String, dynamic> font in (family['fonts'] as List<dynamic>).cast<Map<String, dynamic>>()) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  }

  /// Each audio player opens a channel under a name of its own, which cannot be
  /// answered in advance. Call it in the body of the test, and the result last.
  static void Function() ignoreMissingPlugins() {
    final FlutterExceptionHandler? before = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails d) {
      if (!d.exceptionAsString().contains('MissingPlugin')) before?.call(d);
    };
    return () => FlutterError.onError = before;
  }

  static Future<AppDatabase> openDatabase() async {
    sqfliteFfiInit();
    return AppDatabase.open(
      // A file of its own: in-memory databases share one instance, and two
      // devices must not.
      path: '${temporaryFolder('zentro_app_test')}/zentro.db',
      // Widget tests run on a fake clock, which another isolate would not see.
      factory: databaseFactoryFfiNoIsolate,
    );
  }

  static Future<AppHarness> start(
    WidgetTester tester, {
    required AppDatabase database,
    AppSettings settings = const AppSettings(),
    Size size = const Size(1280, 800),
    double textScale = 1,
    List<Override> overrides = const <Override>[],
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final String channel in <String>[
      'com.llfbandit.app_links/messages',
      'dev.fluttercommunity.plus/connectivity',
      'com.llfbandit.app_links/events',
      'dev.fluttercommunity.plus/connectivity_status',
      'xyz.luan/audioplayers.global',
      'xyz.luan/audioplayers.global/events',
      'xyz.luan/audioplayers',
    ]) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        MethodChannel(channel),
        (MethodCall call) async => null,
      );
    }
    // Thumbnails keep their cache, a database, in a temporary folder. One of its
    // own: tests run at the same time, and one must not take it from another.
    final String temporary = temporaryFolder('zentro_app_cache');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall call) async => temporary,
    );
    await tester.runAsync(() => SettingsRepository(database.settings).save(settings));
    final FakeCatalog catalog = FakeCatalog();
    final GlobalKey boundary = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: ProviderScope(
          overrides: <Override>[
            databaseProvider.overrideWithValue(database),
            initialSettingsProvider.overrideWithValue(settings),
            dataSourceProvider.overrideWithValue(catalog),
            playbackControllerProvider.overrideWithValue(FakePlayback()),
            // Without one there is no offer after the welcome either.
            youTubeSessionProvider.overrideWithValue(FakeYouTube(available: false)),
            ...FakeVertical().overrides,
            phraseStoreProvider.overrideWithValue(
              () => PhraseStore.open(path: inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate),
            ),
            ...overrides,
          ],
          child: const ZentroApp(),
        ),
      ),
    );
    final AppHarness harness = AppHarness._(tester, database, catalog, boundary);
    await harness.settle();
    return harness;
  }

  ProviderContainer get container =>
      ProviderScope.containerOf(tester.element(find.byType(ZentroApp)), listen: false);

  /// Lets real file and database work finish, then draws the result.
  Future<void> settle([int rounds = 6]) async {
    for (int i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  /// Waits for work that really takes time, such as another isolate.
  Future<void> waitFor(Finder finder, {Duration timeout = const Duration(seconds: 15)}) async {
    final Stopwatch watch = Stopwatch()..start();
    while (finder.evaluate().isEmpty) {
      if (watch.elapsed > timeout) {
        await shot('failure');
        fail('Did not appear: $finder');
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 60));
    }
    await settle(3);
  }

  Future<void> go(String location) async {
    container.read(routerProvider).go(location);
    await settle();
  }

  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder.first);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(finder.first);
    await settle();
  }

  /// English words left on the page, for languages with another script: text
  /// written into the code instead of the dictionary shows up here. Names of
  /// products and the invented catalog do not count.
  final Set<String> untranslated = <String>{};

  static final RegExp _invented = RegExp(
    'A rather long video title.*|Channel with quite a long name.*|Channel \\d+|Description of .*|'
    'What this channel.*|A playlist with.*|Playlist description|My playlist with.*|cats|Minecraft gameplay.*|'
    'Official music video.*|/no/such/page|https?://\\S+|[\\w./\\\\:-]+\\.(zip|zentro|json|html|csv)',
    dotAll: true,
  );
  static final RegExp _names = RegExp(
    r'\b(Zentro|Vertical|Linux|Firefox|Chromium|ZENTRO|YouTube|Music|Google|Shorts|LIVE|Zetti|Ctrl|GitHub|QR|Wi-Fi|PiP|English|Enter|Invidious|Piped|PeerTube|Full HD)\b',
  );

  void checkLanguage(String place) {
    final Locale locale = Localizations.localeOf(tester.element(find.byType(Navigator).first));
    if (!const <String>['ru', 'uk', 'hi', 'ja', 'ko'].contains(locale.languageCode)) return;
    for (final Widget w in tester.allWidgets) {
      final String? text = switch (w) {
        RichText(:final InlineSpan text) => text.toPlainText(includePlaceholders: false),
        Tooltip(:final String? message) => message,
        Semantics(:final SemanticsProperties properties) => properties.label,
        _ => null,
      };
      if (text == null) continue;
      // Languages are called by their own names.
      if (supportedLanguages.containsValue(text) || audioLanguages.map(languageName).contains(text)) continue;
      final String rest = text.replaceAll(_invented, '').replaceAll(_names, '');
      if (RegExp('[A-Za-z]{3,}').hasMatch(rest)) untranslated.add('$place: $text');
    }
  }

  /// Writes a picture when ZENTRO_SHOTS names a folder; otherwise does nothing.
  Future<void> shot(String name) async {
    checkLanguage(name);
    final String? folder = Platform.environment['ZENTRO_SHOTS'];
    if (folder == null) return;
    await tester.runAsync(() async {
      final ui.Image image = await (boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
      final ByteData? png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$folder/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> stop() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 30));
  }
}
