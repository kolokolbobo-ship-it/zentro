import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/data/recommendations/interest_profile.dart';
import 'package:zentro/data/recommendations/overview.dart';
import 'package:zentro/data/repositories/catalog_repository.dart';
import 'package:zentro/data/repositories/library_repository.dart';
import 'package:zentro/data/recommendations/feed_builder.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/core/cancellation.dart';

import 'support/app_harness.dart';

/// Every topic has channels of its own.
class _Catalog extends FakeCatalog {
  bool down = false;

  @override
  Future<Page<Video>> popular({String? categoryId, String regionCode = 'US', String? pageToken, RequestCanceller? canceller}) async {
    if (down) throw StateError('no connection');
    return Page<Video>(
      items: <Video>[
        for (int i = 0; i < 12; i++) FakeCatalog.make('$categoryId$i', channel: 'UC-$categoryId-${i ~/ 3}', topic: categoryId),
      ],
    );
  }
}

void main() {
  late AppDatabase db;
  late _Catalog source;
  late LibraryRepository library;
  late CatalogRepository catalog;
  const AppSettings settings = AppSettings(regionCode: 'US');
  final DateTime now = DateTime(2026, 12, 31);

  setUp(() async {
    db = await AppHarness.openDatabase();
    source = _Catalog();
    catalog = CatalogRepository(source: source, videos: db.videos, channels: db.channels, cache: db.cache);
    library = LibraryRepository(videos: db.videos, library: db.library, interests: db.interests, settings: () async => settings);
  });
  tearDown(() => db.close());

  Future<List<OverviewItem>> build([AppSettings s = settings]) =>
      buildOverview(catalog: catalog, library: library, settings: s, now: now);
  Set<String?> topicsOf(Iterable<OverviewItem> items) => <String?>{for (final OverviewItem i in items) i.topic};
  Future<void> watch(Video v) async {
    await db.videos.recordWatchStart(v);
    await db.videos.updateProgress(v.id, v.duration, v.duration);
  }

  test('a new person gets every topic, and is not told what they never did', () async {
    final List<OverviewItem> items = await build();
    expect(items, hasLength(40));
    expect(topicsOf(items), hasLength(8));
    expect(items.every((OverviewItem i) => i.reason == OverviewReason.start), isTrue);
    final Map<String, int> channels = <String, int>{};
    for (final OverviewItem i in items) {
      channels.update(i.video.channelId, (int n) => n + 1, ifAbsent: () => 1);
    }
    expect(channels.values.every((int n) => n <= 2), isTrue);
  });

  test('topics that are watched come rarely, their known channels never', () async {
    await watch(FakeCatalog.make('music0', channel: 'UC-music-0', topic: 'music'));
    final List<OverviewItem> items = await build();
    final Iterable<OverviewItem> music = items.where((OverviewItem i) => i.topic == 'music');
    final Iterable<OverviewItem> science = items.where((OverviewItem i) => i.topic == 'science');
    expect(music, isNotEmpty);
    expect(music.length, lessThan(science.length));
    expect(music.every((OverviewItem i) => i.reason == OverviewReason.newChannel), isTrue);
    expect(music.any((OverviewItem i) => i.video.channelId == 'UC-music-0'), isFalse);
    expect(science.every((OverviewItem i) => i.reason == OverviewReason.newTopic), isTrue);
  });

  test('watched, dismissed and blocked never come, even when nothing else is left', () async {
    await library.blockCategory('news', '');
    await library.dismissVideo('gaming0');
    await watch(FakeCatalog.make('tech0', channel: 'UC-tech-0', topic: 'tech'));
    final List<OverviewItem> items = await build();
    expect(topicsOf(items), isNot(contains('news')));
    expect(items.map((OverviewItem i) => i.video.id), isNot(anyOf(contains('gaming0'), contains('tech0'))));

    for (final String topic in FakeCatalog.topics) {
      await library.blockCategory(topic, '');
    }
    // What is left has no topic that anybody knows.
    expect((await build()).map((OverviewItem i) => i.reason).toSet(), <OverviewReason>{OverviewReason.popular});
  });

  test('"more like this" and "not interested" act at once and can be taken back', () async {
    final List<OverviewItem> before = await build();
    int count(List<OverviewItem> items, String topic) => items.where((OverviewItem i) => i.topic == topic).length;
    final OverviewItem science = before.firstWhere((OverviewItem i) => i.topic == 'science');
    final Future<void> Function() undo = await library.answerOverview(science.video, 'science', more: true);
    final List<OverviewItem> more = await build();
    expect(more.where((OverviewItem i) => i.reason == OverviewReason.asked).length, greaterThan(count(before, 'science')));
    await undo();
    expect(count(await build(), 'science'), count(before, 'science'));

    final Future<void> Function() undoLess = await library.answerOverview(science.video, 'science', more: false);
    final List<OverviewItem> less = await build();
    expect(less.any((OverviewItem i) => i.video.channelId == science.video.channelId), isFalse);
    expect(count(less, 'science'), lessThan(count(before, 'science')));
    await undoLess();
    expect((await build()).any((OverviewItem i) => i.video.id == science.video.id), isTrue);

    for (int i = 0; i < 3; i++) {
      await library.answerOverview(FakeCatalog.make('x$i', channel: 'UCx$i'), 'science', more: false);
    }
    expect(count(await build(), 'science'), 0, reason: 'three times is enough');
  });

  test('"less" does not count as an interest, and imports can be removed alone', () async {
    final Video v = FakeCatalog.make('a', channel: 'UCa', topic: 'tech');
    await library.answerOverview(v, 'tech', more: false);
    expect((await loadInterestProfile(library, settings)).hasSignals, isFalse);
    await library.clearInterestSeeds();
    expect((await library.interestSeeds()).map((InterestSeed s) => s.source).toSet(), <String>{InterestSeed.sourceOverview});
    await library.clearRecommendationControls();
    expect(await library.interestSeeds(), isEmpty);
  });

  test('without a connection it says so', () async {
    source.down = true;
    await expectLater(build(), throwsStateError);
  });

  test('what is above the answer stays in place', () {
    OverviewItem item(String id) => OverviewItem(FakeCatalog.make(id), OverviewReason.start);
    final List<OverviewItem> result = keepPlace(
      <OverviewItem>[item('a'), item('b')],
      <OverviewItem>[item('c'), item('b'), item('d')],
    );
    expect(result.map((OverviewItem i) => i.video.id), <String>['a', 'b', 'c', 'd']);
  });
}
