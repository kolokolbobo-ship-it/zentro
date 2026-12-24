import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zentro/data/library_import/import_analysis.dart';
import 'package:zentro/data/library_import/import_control.dart';
import 'package:zentro/data/library_import/imported_library.dart';
import 'package:zentro/data/library_import/library_importer.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/recommendations/interest_profile.dart';
import 'package:zentro/data/recommendations/topic_classifier.dart';
import 'package:zentro/data/youtube/models.dart';

final DateTime now = DateTime.utc(2026, 12, 20, 12);

/// Stops the import in the middle of its work, always at the same place.
class _StopsAfter extends ImportCancelToken {
  _StopsAfter(this.left);

  int left;

  @override
  void throwIfCancelled() {
    if (left-- == 0) cancel();
    super.throwIfCancelled();
  }
}

ImportedVideo watched(int i, {required int channel, required String title, String id = 'v'}) => ImportedVideo(
  id: '$id$i',
  title: title,
  channelId: 'UC$channel',
  channelTitle: 'Channel $channel',
  lastWatched: now.subtract(Duration(hours: i + 1)),
  count: 1,
);

ImportedLibrary analysed(ImportedLibrary data) => data..analysis = analyzeImport(data, now: now);

void main() {
  sqfliteFfiInit();

  test('topics: no known word means no topic', () {
    expect(TopicClassifier.classify('Minecraft gameplay part 3'), 'gaming');
    expect(TopicClassifier.classify('Новости дня'), 'news');
    expect(TopicClassifier.classify('Something entirely unrelated'), isNull);
  });

  test('interests: ranked by repeated recent watching, scaled with the evidence', () {
    ImportAnalysis analyse(int scale) {
      final ImportedLibrary data = ImportedLibrary();
      for (final ImportedVideo v in <ImportedVideo>[
        for (int i = 0; i < 8 * scale; i++) watched(i, channel: 1, title: 'Minecraft build $i'),
        for (int i = 0; i < 2 * scale; i++) watched(i, channel: 2, title: 'Plain talk $i', id: 'w'),
        watched(0, channel: 3, title: 'One accident', id: 'x'),
      ]) {
        data.videos[v.id] = v;
      }
      return analysed(data).analysis;
    }

    final ImportAnalysis small = analyse(1);
    final ImportAnalysis big = analyse(60);
    expect(small.channels.map((ImportedInterest i) => i.key), <String>['UC1', 'UC2']);
    expect(small.topics.single.key, 'gaming');
    expect(small.confidence, ImportConfidence.low);
    expect(big.confidence, ImportConfidence.good);
    expect(small.channels.first.weight, lessThan(big.channels.first.weight));
  });

  group('import', () {
    late AppDatabase database;
    setUp(() async {
      database = await AppDatabase.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi);
    });
    tearDown(() => database.close());

    ImportedLibrary library({int videos = 30}) {
      final ImportedLibrary data = ImportedLibrary();
      for (int i = 0; i < videos; i++) {
        data.videos['v$i'] = watched(i, channel: i % 4, title: 'Football match $i');
      }
      data.subscriptions.addAll(<String, String>{'UC1': 'One', 'UC9': 'Nine'});
      data.playlists.addAll(const <ImportedPlaylist>[
        ImportedPlaylist(
          name: 'Trip',
          youtubeId: 'PL1',
          items: <ImportedPlaylistItem>[ImportedPlaylistItem('v1'), ImportedPlaylistItem('v500')],
        ),
        ImportedPlaylist(
          name: '',
          youtubeId: 'WL',
          role: ImportedPlaylistRole.watchLater,
          items: <ImportedPlaylistItem>[ImportedPlaylistItem('v2')],
        ),
        ImportedPlaylist(
          name: '',
          youtubeId: 'LL',
          role: ImportedPlaylistRole.liked,
          items: <ImportedPlaylistItem>[ImportedPlaylistItem('v3')],
        ),
      ]);
      return analysed(data);
    }

    Future<ImportResult> apply(ImportedLibrary data, {ImportCancelToken? cancel, bool history = true}) =>
        LibraryImporter(database).apply(data, cancel: cancel ?? ImportCancelToken(), history: history, now: now);

    test('fills the library and the interests', () async {
      final ImportResult result = await apply(library());
      expect(<int>[result.history, result.subscriptions, result.likes, result.playlists, result.playlistItems], <int>[
        30, 2, 1, 1, 3, //
      ]);
      expect((await database.library.subscriptions()).map((Channel c) => c.title), <String>['One', 'Nine']);
      expect(await database.library.isInPlaylist('system_watch_later', 'v2'), isTrue);
      expect(await database.library.isLiked('v3'), isTrue);

      final InterestProfile profile = computeInterestProfile(
        history: const <HistoryEntry>[],
        likes: const <(Video, DateTime)>[],
        seeds: await database.interests.seeds(),
        now: now,
      );
      expect(profile.topCategories(), contains('sports'));
      expect(profile.topChannels().first, 'UC1');
    });

    test('a second import adds nothing and keeps what the user changed', () async {
      await apply(library());
      final int seeds = (await database.interests.seeds()).length;
      final LocalPlaylist trip = (await database.library.playlists()).firstWhere((LocalPlaylist p) => !p.isSystem);
      await database.library.updatePlaylist(trip.id, name: 'My trip');
      await database.videos.updateProgress('v0', const Duration(seconds: 40), const Duration(minutes: 4));

      final ImportResult again = await apply(library());
      expect(again.history + again.subscriptions + again.likes + again.playlists + again.playlistItems, 0);
      expect(await database.interests.seeds(), hasLength(seeds));
      expect((await database.library.playlist(trip.id))!.name, 'My trip');
      expect(await database.videos.resumePosition('v0'), const Duration(seconds: 40));
    });

    test('stopped in the middle, the profile is as it was', () async {
      await database.library.subscribe(const Channel(id: 'UC50', title: 'Mine'));
      final _StopsAfter cancel = _StopsAfter(10);
      await expectLater(apply(library(videos: 3000), cancel: cancel), throwsA(isA<ImportCancelled>()));
      expect(cancel.left, lessThan(0), reason: 'rows had been written by then');
      expect(await database.videos.historyCount(), 0);
      expect(await database.interests.seeds(), isEmpty);
      expect((await database.library.subscriptions()).single.title, 'Mine');
    });

    test('with the history switched off only the interests know what was watched', () async {
      await apply(library(), history: false);
      expect(await database.videos.historyCount(), 0);
      expect(await database.interests.seeds(), isNotEmpty);
      expect(await database.library.subscriptionCount(), 2);
    });

    test('a large history arrives in seconds', () async {
      final ImportedLibrary data = library(videos: 40000);
      final Stopwatch watch = Stopwatch()..start();
      await apply(data);
      expect(await database.videos.historyCount(), 40000);
      expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
    });
  });
}
