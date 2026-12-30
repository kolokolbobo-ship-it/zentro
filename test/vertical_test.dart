import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/repositories/library_repository.dart';
import 'package:zentro/data/repositories/settings_repository.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/data/vertical/vertical_feed.dart';
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/sleep_timer.dart';
import 'package:zentro/playback/vertical_players.dart';

import 'support/app_harness.dart';
import 'support/fake_vertical.dart';
import 'support/scripted_player.dart';

void main() {
  group('the feed', () {
    late AppDatabase db;
    late LibraryRepository library;
    late FakeVertical source;

    setUp(() async {
      db = await AppHarness.openDatabase();
      library = LibraryRepository(library: db.library, videos: db.videos, interests: db.interests, settings: () async => const AppSettings());
      source = FakeVertical();
    });
    tearDown(() => db.close());

    VerticalFeed feed([AppSettings settings = const AppSettings()]) => VerticalFeed(
      source: source,
      library: library,
      store: db.settings,
      settings: settings,
      topicNames: const <String, String>{'music': 'Music', 'news': 'News', 'gaming': 'Games'},
      random: math.Random(1),
    );

    test('takes topics and subscriptions in turn and repeats nothing', () async {
      await library.subscribe(FakeCatalog.makeChannel('UCmine'));
      final VerticalFeed f = feed();
      final List<Video> first = await f.more();
      expect(first, hasLength(8));
      expect(first.where((Video v) => v.id.startsWith('UCmine')), isNotEmpty);
      expect(first.map((Video v) => v.id.split('-').first).toSet().length, greaterThanOrEqualTo(3));
      final List<String> all = <String>[for (final Video v in first) v.id];
      while (true) {
        final List<Video> more = await f.more();
        if (more.isEmpty) break;
        all.addAll(more.map((Video v) => v.id));
      }
      expect(all.toSet(), hasLength(all.length));
      expect(all, hasLength(4 * 15), reason: 'every page of everything');
    });

    test('leaves out what was seen, dismissed or blocked', () async {
      await library.blockCategory('news', '');
      await library.dismissVideo('Music-0-0');
      final VerticalFeed before = feed();
      await before.more();
      await before.seen('Music-0-1');
      source.asked.clear();
      final VerticalFeed f = feed();
      final List<String> ids = <String>[for (int i = 0; i < 5; i++) ...(await f.more()).map((Video v) => v.id)];
      expect(ids, isNot(contains('Music-0-0')));
      expect(ids, isNot(contains('Music-0-1')));
      expect(ids, contains('Music-0-2'));
      expect(source.asked.where((String q) => q.startsWith('News')), isEmpty);
    });

    test('without personal recommendations no subscription is asked', () async {
      await library.subscribe(FakeCatalog.makeChannel('UCmine'));
      await feed(const AppSettings(personalization: false)).more();
      expect(source.asked.where((String q) => q.startsWith('UC')), isEmpty);
    });

    test('says so when nobody answers, and works again later', () async {
      source.offline = true;
      final VerticalFeed f = feed();
      await expectLater(f.more(), throwsException);
      source.offline = false;
      expect(await f.more(), isNotEmpty);
    });

    test('its settings are kept', () async {
      final SettingsRepository settings = SettingsRepository(db.settings);
      expect((await settings.load()).vertical, isTrue);
      await settings.save(const AppSettings(vertical: false, verticalAheadOnMobile: true, verticalReminderMinutes: 30));
      final AppSettings s = await settings.load();
      expect((s.vertical, s.verticalAheadOnMobile, s.verticalReminderMinutes), (false, true, 30));
    });
  });

  group('the players', () {
    late FakeVertical source;
    late ScriptedPlayer main;
    late SleepTimer sleep;
    late VerticalPlayers players;
    bool ahead = true;

    setUp(() {
      ahead = true;
      source = FakeVertical();
      main = ScriptedPlayer()..open('long');
      sleep = SleepTimer();
      players = VerticalPlayers(
        create: () => source.player(source.manager()),
        sources: source.manager(),
        main: main,
        sleep: sleep,
        mayLoadAhead: () => ahead,
      );
    });

    test('fifty videos need two players, and one is heard', () async {
      for (int i = 0; i < 50; i++) {
        await players.show('v$i');
        await players.prepare('v${i + 1}');
        final List<ScriptedPlayer> playing = source.players.where((ScriptedPlayer p) => p.status == PlaybackStatus.playing).toList();
        expect(playing.single.videoId, 'v$i');
        expect(players.holding('v${i + 1}'), isNotNull);
      }
      expect(source.players, hasLength(2));
      expect(source.players.expand((ScriptedPlayer p) => p.loads), hasLength(51), reason: 'nothing is loaded twice');
      players.dispose();
      expect(source.players.every((ScriptedPlayer p) => p.disposed), isTrue);
      expect(main.disposed, isFalse);
    });

    test('are never heard together with the main player', () async {
      expect(main.status, PlaybackStatus.paused);
      await players.show('a');
      await main.play();
      await pumpEventQueue();
      expect(players.current!.snapshot.isPlaying, isFalse);
      await players.toggle();
      expect(players.current!.snapshot.isPlaying, isTrue);
      expect(main.status, PlaybackStatus.paused);
    });

    test('load nothing ahead when they may not', () async {
      ahead = false;
      await players.show('a');
      await players.prepare('b');
      expect(source.players, hasLength(1));
      expect(players.holding('b'), isNull);
    });

    test('begin again at the end', () async {
      await players.show('a');
      source.players.single.end();
      await pumpEventQueue();
      expect(source.players.single.position, Duration.zero);
      expect(source.players.single.status, PlaybackStatus.playing);
    });

    test('obey the sleep timer, by the clock and at the end', () async {
      await players.show('a');
      sleep.startUntilEnd();
      source.players.single.end();
      await pumpEventQueue();
      expect(source.players.single.wantsToPlay, isFalse);
      players.dispose();

      DateTime now = DateTime(2026);
      final SleepTimer clock = SleepTimer(now: () => now);
      final FakeVertical other = FakeVertical();
      final VerticalPlayers late = VerticalPlayers(
        create: () => other.player(other.manager()),
        sources: other.manager(),
        main: main,
        sleep: clock,
        mayLoadAhead: () => true,
      );
      await late.show('b');
      clock.start(const Duration(minutes: 1));
      now = now.add(const Duration(seconds: 61));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(other.players.single.wantsToPlay, isFalse);
      expect(other.players.single.calls, contains('pause'));
      late.dispose();
      clock.dispose();
    });

    test('tell an upright picture from a wide one', () async {
      source.shapes.wide.add('w');
      expect(await players.isUpright('a'), isTrue);
      expect(await players.isUpright('w'), isFalse);
    });

    test('stay silent when muted, the next one too', () async {
      await players.show('a');
      await players.setMuted(true);
      await players.prepare('b');
      expect(source.players.map((ScriptedPlayer p) => p.muted), everyElement(isTrue));
    });
  });
}
