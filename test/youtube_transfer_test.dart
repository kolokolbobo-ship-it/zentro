import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Page;
import 'package:zentro/app/youtube_transfer_controller.dart';
import 'package:zentro/core/l10n/app_strings.dart';
import 'package:zentro/data/library_import/import_control.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/recommendations/feed_builder.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/data/library_import/library_importer.dart';
import 'package:zentro/data/library_import/imported_library.dart';
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/data/youtube_account/youtube_pages.dart';
import 'package:zentro/data/youtube_account/youtube_session.dart';
import 'package:zentro/data/youtube_account/youtube_transfer.dart';
import 'package:zentro/features/home/home_screen.dart';

import 'support/app_harness.dart';
import 'support/fake_youtube.dart';

/// The way from YouTube's answers into Zentro. The session is pretended here;
/// integration_test/youtube_session_test.dart asks the real youtube.com.
void main() {
  setUpAll(AppHarness.loadFonts);

  Object? fixture(String name) => jsonDecode(File('test/fixtures/$name.json').readAsStringSync());

  group('pages', () {
    test('a real playlist answer is read, without the suggestions after it', () {
      final YouTubePage page = YouTubePage.read(fixture('youtube_playlist'), list: true);
      expect(page.videos, hasLength(3));
      final Video first = page.videos.first.video;
      expect(first.title, 'BELLAKEO (Video Oficial) - Peso Pluma, Anitta');
      expect(first.channelId, 'UCzrM_068Odho89mTRrrxqbA');
      expect(first.channelTitle, isNotEmpty);
      expect(first.duration, const Duration(minutes: 3, seconds: 55));
      expect(page.next, isNotEmpty);
    });

    test('a real answer to somebody signed out says so', () {
      final YouTubePage page = YouTubePage.read(fixture('youtube_home_signed_out'));
      expect(page.signedOut, isTrue);
      expect(page.videos, isEmpty);
      expect(YouTubePage.read(<String, dynamic>{'error': <String, dynamic>{'code': 401}}).signedOut, isTrue);
    });

    test('the old and the new form mean the same, and advertisements are left out', () {
      final YouTubePage page = YouTubePage.read(<String, dynamic>{
        'contents': <dynamic>[
          videoItem(1),
          videoItem(1, old: true),
          <String, dynamic>{'adSlotRenderer': videoItem(9)},
          <String, dynamic>{'reelShelfRenderer': videoItem(8)},
        ],
      });
      expect(page.videos.map((YouTubeEntry e) => e.video.id), <String>[videoId(1), videoId(1)]);
      for (final YouTubeEntry e in page.videos) {
        expect(e.video.channelId, channelId(1));
        expect(e.video.channelTitle, 'Channel 1');
        expect(e.video.duration, const Duration(minutes: 12, seconds: 34));
      }
    });

    test('nonsense is skipped, not fatal', () {
      for (final Object? json in <Object?>[
        null,
        <dynamic>[],
        'text',
        <String, dynamic>{'lockupViewModel': <String, dynamic>{}},
        <String, dynamic>{
          'lockupViewModel': <String, dynamic>{'contentType': 'LOCKUP_CONTENT_TYPE_VIDEO', 'contentId': 5, 'metadata': <dynamic>[]},
        },
        <String, dynamic>{
          'videoRenderer': <String, dynamic>{'videoId': 'short', 'title': 'x'},
        },
        <String, dynamic>{'videoRenderer': <dynamic>[1]},
        <String, dynamic>{'channelRenderer': 7},
        <String, dynamic>{'error': 'text'},
      ]) {
        final YouTubePage page = YouTubePage.read(json);
        expect(page.videos, isEmpty, reason: '$json');
      }
    });

    test('headings of the history become days', () {
      final DateTime now = DateTime(2026, 12, 21, 10); // A Monday.
      DateTime? day(String s) => YouTubePage.historyDay(s, now);
      expect(day('Today'), DateTime(2026, 12, 21));
      expect(day('Yesterday'), DateTime(2026, 12, 20));
      expect(day('Friday'), DateTime(2026, 12, 18));
      expect(day('Monday'), DateTime(2026, 12, 14));
      expect(day('Dec 2'), DateTime(2026, 12, 2));
      expect(day('Dec 30'), DateTime(2025, 12, 30));
      expect(day('Mar 5, 2024'), DateTime(2024, 3, 5));
      for (final String s in <String>['', 'Shorts', 'Сегодня', 'Payday', 'Foo 12']) {
        expect(day(s), isNull, reason: s);
      }
    });
  });

  group('transfer', () {
    late AppDatabase db;
    late FakeYouTube youtube;
    setUp(() async {
      db = await AppHarness.openDatabase();
      youtube = FakeYouTube()..signedIn = true;
      fillYouTube(youtube);
    });
    tearDown(() => db.close());

    test('the home page keeps its order, without repeats', () async {
      expect(await YouTubeTransfer(db, youtube).refreshFeed(language: 'en'), 30);
      final List<Video> feed = await YouTubeTransfer.feed(db);
      expect(feed.map((Video v) => v.id), <String>[for (int i = 100; i < 130; i++) videoId(i)]);
      expect(feed.first.title, 'Recommended 100');
    });

    test('an empty home page leaves the last good one', () async {
      final YouTubeTransfer transfer = YouTubeTransfer(db, youtube);
      await transfer.refreshFeed(language: 'en');
      youtube.pages.remove('FEwhat_to_watch');
      expect(await transfer.refreshFeed(language: 'en'), 0);
      expect(await YouTubeTransfer.feed(db), hasLength(30));
    });

    test('the library arrives once, however often it is brought', () async {
      final DateTime now = DateTime(2026, 12, 21, 10);
      Future<ImportResult> bring() async => LibraryImporter(db).apply(
        await YouTubeTransfer(db, youtube).library(language: 'en', cancel: ImportCancelToken(), now: now),
        cancel: ImportCancelToken(),
      );
      final ImportResult first = await bring();
      expect(first.subscriptions, 3);
      expect(first.history, 4);
      expect(first.likes, 3);
      expect(first.playlists, 1);
      expect(first.interests, greaterThan(0));
      // Never asked for: a mix is made up anew each time.
      expect(youtube.asked, isNot(contains('VLRDmix')));
      final ImportResult again = await bring();
      expect(
        <int>[again.subscriptions, again.history, again.likes, again.playlists, again.playlistItems],
        <int>[0, 0, 0, 0, 0],
      );
    });

    test('history has the days YouTube names, and keeps the newest', () async {
      final DateTime now = DateTime(2026, 12, 21, 10);
      final ImportedLibrary data = await YouTubeTransfer(
        db,
        youtube,
      ).library(language: 'en', cancel: ImportCancelToken(), now: now);
      DateTime day(int i) {
        final DateTime t = data.videos[videoId(i)]!.lastWatched!;
        return DateTime(t.year, t.month, t.day);
      }

      expect(day(1), DateTime(2026, 12, 21));
      expect(data.videos[videoId(1)]!.count, 2);
      expect(day(3), DateTime(2026, 12, 20));
      expect(day(4), DateTime(2026, 12, 20), reason: 'the heading was on the page before');
      expect(data.videos[videoId(1)]!.lastWatched!.isAfter(now), isFalse);
      expect(data.videos[videoId(10)]!.lastWatched, isNull, reason: 'liked is not watched');
    });

    test('one broken list does not hold up the others, a lost session stops all', () async {
      youtube.pages['FEhistory'] = const YouTubeSessionException(YouTubeSessionError.unreachable);
      final ImportedLibrary data = await YouTubeTransfer(db, youtube).library(language: 'en', cancel: ImportCancelToken());
      expect(data.partial, isTrue);
      expect(data.subscriptions, hasLength(3));
      youtube.signedIn = false;
      await expectLater(
        YouTubeTransfer(db, youtube).library(language: 'en', cancel: ImportCancelToken()),
        throwsA(isA<YouTubeSessionException>()),
      );
    });

    test('stopped in the middle, nothing is written', () async {
      final ImportCancelToken cancel = ImportCancelToken();
      youtube.onBrowse = (String id) {
        if (id == 'VLLL') cancel.cancel();
      };
      await expectLater(
        YouTubeTransfer(db, youtube).library(language: 'en', cancel: cancel),
        throwsA(isA<ImportCancelled>()),
      );
      expect(await db.videos.historyCount(), 0);
    });
  });

  test('two of YouTube, one of Zentro, no repeats', () {
    Video v(String id) => FakeCatalog.make(id);
    expect(
      blendFeeds(<Video>[v('a'), v('b'), v('c'), v('d'), v('e')], <Video>[v('1'), v('a'), v('2'), v('3')])
          .map((Video v) => v.id),
      <String>['a', 'b', '1', 'c', 'd', 'e', '2', '3'],
    );
  });

  group('in the app', () {
    final AppStrings strings = stringsForLocale('en');
    late AppDatabase db;
    late FakeYouTube youtube;

    Future<AppHarness> launch(WidgetTester tester, {bool first = true, AppSettings? settings}) async {
      if (first) {
        db = (await tester.runAsync(AppHarness.openDatabase))!;
        youtube = FakeYouTube();
        fillYouTube(youtube);
      }
      return AppHarness.start(
        tester,
        database: db,
        settings: settings ?? const AppSettings(languageCode: 'en', zettiSound: false),
        overrides: <Override>[youTubeSessionProvider.overrideWithValue(youtube)],
      );
    }

    Future<void> finish(WidgetTester tester, AppHarness app) async {
      await app.stop();
      await tester.runAsync(db.close);
    }

    /// Starts [work] on the clock of the test and lets it finish.
    Future<void> finishing(AppHarness app, Future<void> Function() work) async {
      bool done = false;
      work().whenComplete(() => done = true).ignore();
      for (int i = 0; i < 100 && !done; i++) {
        await app.settle(1);
      }
      expect(done, isTrue);
      await app.settle();
    }

    Finder key(String name) => find.byKey(ValueKey<String>(name));
    Future<List<String>> home(WidgetTester tester, AppHarness app) async => (await tester.runAsync(
      () => app.container.read(homeFeedProvider.future),
    ))!.items.map((Video v) => v.id).toList();

    testWidgets('connect, transfer, see it at home, disconnect', (WidgetTester tester) async {
      final AppHarness app = await launch(tester);
      await app.go('/youtube-transfer');
      await app.shot('youtube-transfer');
      await app.tap(key('transfer-connect'));
      await app.waitFor(find.text(strings.ytrDone));
      expect(find.text('30'), findsOneWidget);
      await app.shot('youtube-transfer-done');
      await app.go('/home');
      final List<String> feed = await home(tester, app);
      expect(feed.take(2), <String>[videoId(100), videoId(101)]);
      expect(feed.where((String id) => !id.startsWith('vid')), isNotEmpty, reason: 'Zentro has its say too');
      expect(find.text(strings.recommendations), findsOneWidget);

      await app.go('/youtube-transfer');
      await app.tap(key('transfer-disconnect'));
      await app.tap(find.widgetWithText(FilledButton, strings.accDisconnect));
      await app.waitFor(key('transfer-connect'));
      expect(youtube.signOuts, 1);
      expect(await tester.runAsync(() => YouTubeTransfer.feed(db)), isEmpty);
      expect(await tester.runAsync(db.videos.historyCount), 4, reason: 'the library stays');
      expect(app.untranslated, isEmpty);
      await finish(tester, app);
    });

    testWidgets('closing the window changes nothing, and errors are said plainly', (WidgetTester tester) async {
      final AppHarness app = await launch(tester);
      await app.go('/youtube-transfer');
      youtube.signsIn = false;
      await app.tap(key('transfer-connect'));
      await app.settle();
      expect(key('transfer-connect'), findsOneWidget);
      expect(app.container.read(youTubeTransferProvider).connected, isFalse);
      for (final (YouTubeSessionError error, String text) in <(YouTubeSessionError, String)>[
        (YouTubeSessionError.noBrowser, strings.ytrErrBrowser),
        (YouTubeSessionError.unreachable, strings.ytrErrNet),
        (YouTubeSessionError.signedOut, strings.ytrErrSignIn),
      ]) {
        youtube.failure = YouTubeSessionException(error);
        await app.tap(key('transfer-connect'));
        await app.waitFor(find.text(text));
      }
      await finish(tester, app);
    });

    testWidgets('the connection and the feed survive a restart; offline and expiry keep the feed', (
      WidgetTester tester,
    ) async {
      AppHarness app = await launch(tester);
      await app.go('/youtube-transfer');
      await app.tap(key('transfer-connect'));
      await app.waitFor(find.text(strings.ytrDone));
      await app.stop();

      app = await launch(tester, first: false);
      final YouTubeTransferController transfer = app.container.read(youTubeTransferProvider.notifier);
      await finishing(app, () => transfer.ready);
      expect(app.container.read(youTubeTransferProvider).connected, isTrue);
      expect(transfer.offer, isFalse);

      youtube.asked.clear();
      await finishing(app, transfer.refreshFeed);
      expect(youtube.asked, isEmpty, reason: 'it is fresh');
      youtube.failure = const YouTubeSessionException(YouTubeSessionError.unreachable);
      await finishing(app, () => transfer.refreshFeed(age: Duration.zero));
      expect(app.container.read(youTubeTransferProvider).expired, isFalse);
      expect(await home(tester, app), contains(videoId(100)));

      youtube
        ..failure = null
        ..signedIn = false;
      await finishing(app, () => transfer.refreshFeed(age: Duration.zero));
      expect(app.container.read(youTubeTransferProvider).expired, isTrue);
      expect(await home(tester, app), contains(videoId(100)));
      await app.go('/youtube-transfer');
      expect(find.text(strings.ytrExpired), findsOneWidget);
      await finish(tester, app);
    });

    testWidgets('a feed that arrives after disconnecting is thrown away', (WidgetTester tester) async {
      final AppHarness app = await launch(tester);
      final YouTubeTransferController transfer = app.container.read(youTubeTransferProvider.notifier);
      await finishing(app, () => transfer.connect(title: ''));
      await finishing(app, () async {
        Future<void>? disconnecting;
        youtube.onBrowse = (String id) {
          if (id == 'home-2') disconnecting = transfer.disconnect();
        };
        await transfer.refreshFeed(age: Duration.zero);
        await disconnecting;
      });
      expect(youtube.asked, contains('home-2'));
      expect(await tester.runAsync(() => YouTubeTransfer.feed(db)), isEmpty);
      await finish(tester, app);
    });

    testWidgets('history stays out when Zentro keeps none, and the switch turns the feed off', (
      WidgetTester tester,
    ) async {
      final AppHarness app = await launch(
        tester,
        settings: const AppSettings(
          languageCode: 'en',
          zettiSound: false,
          recordHistory: false,
          personalization: false,
        ),
      );
      final YouTubeTransferController transfer = app.container.read(youTubeTransferProvider.notifier);
      await finishing(app, () => transfer.connect(title: ''));
      await finishing(app, transfer.bring);
      expect(await tester.runAsync(db.videos.historyCount), 0);
      expect(await tester.runAsync(() => YouTubeTransfer.feed(db)), isNotEmpty);
      expect(await home(tester, app), isNot(contains(videoId(100))));
      await finish(tester, app);
    });
  });
}
