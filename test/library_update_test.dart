import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/recommendations/feed_builder.dart';
import 'package:zentro/data/recommendations/interest_profile.dart';
import 'package:zentro/data/repositories/catalog_repository.dart';
import 'package:zentro/data/repositories/library_repository.dart';
import 'package:zentro/data/repositories/video_details_loader.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/data/youtube/models.dart';

import 'support/app_harness.dart';

void main() {
  late Directory folder;
  late String path;

  setUp(() {
    sqfliteFfiInit();
    folder = Directory.systemTemp.createTempSync('zentro_library_test');
    path = '${folder.path}/zentro.db';
  });
  tearDown(() => folder.deleteSync(recursive: true));

  CatalogRepository catalogOf(AppDatabase db, FakeCatalog source) => CatalogRepository(
    source: source,
    videos: db.videos,
    channels: db.channels,
    cache: db.cache,
  );

  test('a database from version 1.1.0 opens with everything in place', () async {
    AppDatabase db = await AppDatabase.open(path: path, factory: databaseFactoryFfi);
    await db.videos.recordWatchStart(FakeCatalog.make('old'));
    await db.library.toggleLike(FakeCatalog.make('old'));
    // What 1.1.0 left on disk: the same tables without imported interests.
    await db.db.execute('DROP TABLE interest_seeds');
    await db.db.execute('PRAGMA user_version = 2');
    await db.close();

    db = await AppDatabase.open(path: path, factory: databaseFactoryFfi);
    expect(await db.videos.historyCount(), 1);
    expect(await db.library.likedVideoIds(), <String>{'old'});
    expect(await db.interests.seeds(), isEmpty);
    await db.close();
  });

  test('imported channels reach the home feed', () async {
    final AppDatabase db = await AppDatabase.open(path: path, factory: databaseFactoryFfi);
    await db.db.insert(
      'interest_seeds',
      InterestSeed(
        source: InterestSeed.sourceYouTube,
        kind: InterestKind.channel,
        key: 'UCfav',
        title: 'Favourite',
        weight: 5,
        signals: 20,
        createdAt: DateTime.now(),
      ).toDb(),
    );
    final LibraryRepository library = LibraryRepository(
      library: db.library,
      videos: db.videos,
      interests: db.interests,
      settings: () async => const AppSettings(),
    );
    final List<Video>? feed = await buildPersonalizedFeed(
      catalog: catalogOf(db, FakeCatalog()),
      library: library,
      settings: const AppSettings(),
      region: 'US',
    );
    expect(feed!.map((Video v) => v.channelId), contains('UCfav'));
    await db.close();
  });

  test('missing titles are loaded once each and announced together', () async {
    final AppDatabase db = await AppDatabase.open(path: path, factory: databaseFactoryFfi);
    final FakeCatalog source = FakeCatalog();
    int announced = 0;
    final VideoDetailsLoader loader = VideoDetailsLoader(
      catalogOf(db, source),
      onLoaded: () => announced++,
    );
    for (int round = 0; round < 2; round++) {
      for (int i = 0; i < 7; i++) {
        loader.request('m$i');
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 900));
    expect(source.detailRequests, hasLength(7));
    expect(announced, inInclusiveRange(1, 2));
    loader.dispose();
    await db.close();
  });
}
