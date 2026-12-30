import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zentro/data/backup/backup_service.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/playback/audio_handler.dart';
import 'package:zentro/playback/play_queue.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/sleep_timer.dart';

import 'support/scripted_player.dart';

Video _v(String id) => Video(id: id, title: 'Title $id', channelId: 'c', channelTitle: 'C');

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late ScriptedPlayer player;
  late SleepTimer sleep;
  late PlayQueue queue;
  late List<String> finished;
  late List<String> skipped;
  bool online = true;

  PlayQueue make() => PlayQueue(
    player: player,
    store: database.queue,
    sleep: sleep,
    open: (String id) => player.load(id, play: true),
    onFinished: (String id, Duration _) async => finished.add(id),
    isOnline: () => online,
  )..skipped.listen((Video v) => skipped.add(v.id));

  List<String> ids() => <String>[for (final Video v in queue.items) v.id];
  Future<void> rest() => Future<void>.delayed(const Duration(milliseconds: 40));

  setUp(() async {
    online = true;
    finished = <String>[];
    skipped = <String>[];
    database = await AppDatabase.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi);
    player = ScriptedPlayer();
    sleep = SleepTimer()..attach(player);
    queue = make();
    await queue.restored;
  });

  tearDown(() async {
    queue.dispose();
    sleep.dispose();
    await database.close();
  });

  test('next goes first, a repeated video moves, order can be changed', () async {
    await queue.addAll(<Video>[_v('a'), _v('b'), _v('c')]);
    await queue.playNext(_v('d'));
    expect(ids(), <String>['d', 'a', 'b', 'c']);
    await queue.add(_v('d'));
    expect(ids(), <String>['a', 'b', 'c', 'd']);
    await queue.move(3, 1);
    expect(ids(), <String>['a', 'd', 'b', 'c']);
    await queue.remove('b');
    expect(ids(), <String>['a', 'd', 'c']);
    final List<Video> before = queue.clear();
    expect(queue.isEmpty, isTrue);
    await queue.addAll(before, next: true);
    expect(ids(), <String>['a', 'd', 'c']);
  });

  test('survives a restart, and is in the backup', () async {
    await queue.addAll(<Video>[_v('a'), _v('b'), _v('c')]);
    await queue.move(2, 0);
    queue.dispose();
    queue = make();
    await queue.restored;
    expect(ids(), <String>['c', 'a', 'b']);
    expect(queue.items.first.title, 'Title c');

    final String backup = await BackupService(database).exportJson();
    queue.clear();
    await rest();
    await BackupService(database).importJson(backup);
    await queue.reload();
    expect(ids(), <String>['c', 'a', 'b']);
  });

  test('plays one after another without any page, and stops when it is empty', () async {
    player.open('first');
    await queue.addAll(<Video>[_v('a'), _v('b')]);
    player.end();
    await rest();
    expect((player.videoId, ids().join()), ('a', 'b'));
    player.end();
    await rest();
    expect((player.videoId, ids().join()), ('b', ''));
    player.end();
    await rest();
    expect(player.videoId, 'b');
    expect(player.loads, hasLength(2));
    expect(finished, <String>['first', 'a', 'b']);
  });

  test('previous: the start of this video first, then the one before', () async {
    player.open('first');
    await queue.addAll(<Video>[_v('a'), _v('b')]);
    await queue.next();
    player.at(const Duration(minutes: 2));
    await queue.previous();
    expect((player.videoId, player.position), ('a', Duration.zero));
    await queue.previous();
    expect((player.videoId, ids().join()), ('first', 'ab'));
  });

  test('an unavailable video is passed over and named', () async {
    player
      ..open('first')
      ..broken.add('a');
    await queue.addAll(<Video>[_v('a'), _v('b')]);
    player.end();
    await rest();
    expect((player.videoId, skipped.join()), ('b', 'a'));
  });

  test('without a connection the queue waits instead of throwing everything out', () async {
    online = false;
    player
      ..open('first')
      ..broken.addAll(<String>['a', 'b']);
    await queue.addAll(<Video>[_v('a'), _v('b')]);
    player.end();
    await rest();
    expect((player.videoId, ids().join(), skipped.join()), ('a', 'b', ''));
    expect(queue.isAdvancing, isFalse);
  });

  test('when nothing plays any more, it stops after three', () async {
    player.open('first');
    final List<Video> many = <Video>[for (int i = 0; i < 10; i++) _v('x$i')];
    player.broken.addAll(<String>[for (final Video v in many) v.id]);
    await queue.addAll(many);
    player.end();
    await rest();
    expect(skipped, hasLength(3));
    expect(ids(), hasLength(6));
  });

  test('a video that failed when opened by hand is left to the viewer', () async {
    player.broken.add('mine');
    await queue.add(_v('a'));
    await player.load('mine');
    await rest();
    expect((player.videoId, ids().join()), ('mine', 'a'));
  });

  test('the sleep timer wins over the queue', () async {
    player.open('first');
    await queue.add(_v('a'));
    sleep.startUntilEnd();
    player.end();
    await rest();
    expect((player.videoId, ids().join()), ('first', 'a'));
  });

  test('a waiting video opened from elsewhere leaves the queue', () async {
    await queue.addAll(<Video>[_v('a'), _v('b')]);
    player.open('b');
    await rest();
    expect(ids(), <String>['a']);
  });

  group('notification', () {
    late PlaybackAudioHandler handler;
    setUp(() => handler = PlaybackAudioHandler(player)..queue = queue);
    tearDown(() => handler.dispose());

    test('moves ten seconds without a queue, changes the video with one', () async {
      player
        ..open('first')
        ..at(const Duration(minutes: 1));
      await handler.skipToNext();
      expect(player.position, const Duration(minutes: 1, seconds: 10));
      await handler.skipToPrevious();
      expect(player.position, const Duration(minutes: 1));
      await queue.add(_v('a'));
      await handler.skipToNext();
      expect(player.videoId, 'a');
      await handler.skipToPrevious();
      expect(player.videoId, 'first');
    });

    test('never says "stopped" between two videos', () async {
      final List<bool> playing = <bool>[];
      player
        ..open('first')
        ..holdLoads = true;
      await queue.add(_v('a'));
      handler.playbackState.listen((PlaybackState s) => playing.add(s.playing));
      await rest();
      playing.clear();
      player.end();
      await rest();
      expect(player.status, PlaybackStatus.loading);
      player.open('a');
      await rest();
      expect(playing, isNotEmpty);
      expect(playing, everyElement(isTrue));
      player.end();
      await rest();
      expect(playing.last, isFalse, reason: 'nothing follows the last one');
    });

    test('the picture goes on in the background only when the settings allow it', () {
      expect(pausesInBackground(onPhone: true), isFalse);
      handler.setEnabled(false);
      expect(pausesInBackground(onPhone: true), isTrue);
      expect(pausesInBackground(onPhone: false), isFalse, reason: 'a minimised window plays on');
    });

    test('a pause while the next video loads is told', () async {
      player
        ..open('first')
        ..holdLoads = true;
      await queue.add(_v('a'));
      player.end();
      await rest();
      expect(handler.playbackState.value.playing, isTrue);
      await player.pause();
      expect(handler.playbackState.value.playing, isFalse);
    });
  });
}
