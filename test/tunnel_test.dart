import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zentro/data/downloads/download_manager.dart';
import 'package:zentro/data/downloads/tunnel.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/local/daos/download_dao.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/playback/play_queue.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/sleep_timer.dart';

import 'support/scripted_player.dart';

Video _v(String id, [int minutes = 10]) =>
    Video(id: id, title: id, channelId: 'c', channelTitle: 'C', duration: Duration(minutes: minutes));

/// Keeps the books of downloads without a network or files.
class _Downloads extends ChangeNotifier implements DownloadManager {
  @override
  List<DownloadRecord> records = <DownloadRecord>[];
  @override
  Set<String> early = <String>{};

  DownloadRecord _record(Video v, String status, [int size = 0]) => DownloadRecord(
    id: '${v.id}@720p', videoId: v.id, title: v.title, channelId: '', channelTitle: '', thumbnailUrl: '', //
    durationSeconds: v.duration.inSeconds, qualityLabel: '720p', videoPath: '', status: status, sizeBytes: size, createdAt: DateTime(2026),
  );

  void add(Video v, {bool mine = false, int size = 50 << 20}) {
    records.insert(0, _record(v, 'completed', size));
    if (mine) early.add(v.id);
  }

  void _set(String id, String status) {
    records = <DownloadRecord>[
      for (final DownloadRecord r in records) r.id == id ? r.copyWith(status: status, sizeBytes: status == 'completed' ? 60 << 20 : null) : r,
    ];
    notifyListeners();
  }

  void finishAll() {
    for (final DownloadRecord r in records.toList()) {
      if (r.isActive) _set(r.id, 'completed');
    }
  }

  @override
  Future<void> init() async {}
  @override
  List<Video> missing(List<Video> videos) => <Video>[
    for (final Video v in videos)
      if (!records.any((DownloadRecord r) => r.videoId == v.id && (r.isCompleted || r.isActive))) v,
  ];
  @override
  Future<int> enqueueAll(List<Video> videos, {required int maxLines, bool early = false}) async {
    for (final Video v in videos) {
      records.insert(0, _record(v, 'queued'));
      if (early) this.early.add(v.id);
    }
    return videos.length;
  }

  @override
  Future<void> pause(String id) async => _set(id, 'paused');
  @override
  Future<void> resume(String id) async => _set(id, 'queued');
  @override
  Future<void> delete(String id) async {
    records.removeWhere((DownloadRecord r) => r.id == id);
    early.remove(id.split('@').first);
  }

  Map<String, String> get status => <String, String>{for (final DownloadRecord r in records.reversed) r.videoId: r.status};
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late ScriptedPlayer player;
  late SleepTimer sleep;
  late PlayQueue queue;
  late _Downloads downloads;
  late Tunnel tunnel;
  AppSettings settings = const AppSettings();
  Connection connection = Connection.free;

  setUp(() async {
    settings = const AppSettings(tunnel: true);
    connection = Connection.free;
    database = await AppDatabase.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi);
    player = ScriptedPlayer();
    sleep = SleepTimer()..attach(player);
    downloads = _Downloads();
    queue = PlayQueue(
      player: player,
      store: database.queue,
      sleep: sleep,
      open: (String id) => player.load(id, play: true),
      isOnline: () => connection != Connection.none,
      isHere: (String id) async => downloads.records.any((DownloadRecord r) => r.videoId == id && r.isCompleted),
    );
    await queue.restored;
    tunnel = Tunnel(queue: queue, downloads: downloads, player: player, settings: () => settings, connection: () => connection);
  });
  tearDown(() async {
    tunnel.dispose();
    queue.dispose();
    sleep.dispose();
    await database.close();
  });

  Future<void> rest() => Future<void>.delayed(const Duration(milliseconds: 60));

  test('is off until somebody turns it on', () async {
    expect(const AppSettings().tunnel, isFalse);
    settings = const AppSettings();
    await queue.addAll(<Video>[_v('a')]);
    await tunnel.sync();
    expect(downloads.records, isEmpty);
  });

  test('brings the next videos of the queue in their order, by itself', () async {
    await queue.addAll(<Video>[for (int i = 0; i < 9; i++) _v('$i', 2)]);
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(downloads.status.keys, <String>['0', '1', '2', '3', '4', '5']);
    expect(downloads.early, hasLength(6));
  });

  test('waits for Wi-Fi unless mobile data is allowed', () async {
    connection = Connection.mobile;
    await queue.addAll(<Video>[_v('a')]);
    await tunnel.sync();
    expect(downloads.records, isEmpty);
    settings = const AppSettings(tunnel: true, tunnelOnMobile: true);
    await tunnel.sync();
    expect(downloads.status, <String, String>{'a': 'queued'});
    // Out of the house in the middle of it, and back.
    settings = const AppSettings(tunnel: true);
    await tunnel.sync();
    expect(downloads.status, <String, String>{'a': 'paused'});
    connection = Connection.free;
    await tunnel.sync();
    expect(downloads.status, <String, String>{'a': 'queued'});
  });

  test('stays within its room and gives up what is no longer wanted first', () async {
    // Ten minutes are counted as about 120 MB.
    settings = const AppSettings(tunnel: true, tunnelLimitMb: 300);
    downloads
      ..add(_v('old'), mine: true, size: 250 << 20)
      ..add(_v('own'), size: 5000 << 20);
    await queue.addAll(<Video>[_v('a'), _v('b'), _v('c'), _v('d')]);
    await tunnel.sync();
    expect(downloads.status.keys, <String>['own', 'a', 'b']);
  });

  test('takes away what was watched, never what the person downloaded', () async {
    downloads
      ..add(_v('mine'), mine: true)
      ..add(_v('theirs'));
    for (final String id in <String>['mine', 'theirs']) {
      player.open(id);
      player.end();
    }
    await tunnel.sync();
    expect(downloads.status.keys, <String>['theirs']);
    // The one on the screen stays until another takes its place.
    downloads.add(_v('now'), mine: true);
    player.open('now');
    player.end();
    await tunnel.sync();
    expect(downloads.status.keys, contains('now'));
  });

  test('turned off, it stops what is under way and keeps what is finished', () async {
    downloads.add(_v('here'), mine: true);
    await queue.addAll(<Video>[_v('here'), _v('a')]);
    await tunnel.sync();
    settings = const AppSettings();
    await tunnel.sync();
    expect(downloads.status, <String, String>{'here': 'completed'});
  });

  test('without a connection the queue passes over what is not here and keeps it', () async {
    downloads.add(_v('b'), mine: true);
    await queue.addAll(<Video>[_v('a'), _v('b'), _v('c')]);
    player.open('first');
    connection = Connection.none;
    player.end();
    await rest();
    expect(player.videoId, 'b');
    expect(queue.items.map((Video v) => v.id), <String>['a', 'c']);
    player.end();
    await rest();
    expect(player.videoId, 'b', reason: 'nothing else is here');
    expect(queue.isAdvancing, isFalse);
    expect(queue.items, hasLength(2));
    connection = Connection.free;
    await queue.next();
    expect(player.videoId, 'a');
  });

  test('a video cut off in the middle waits in the queue, and the next one here goes on', () async {
    downloads.add(_v('b'), mine: true);
    await queue.addAll(<Video>[_v('a'), _v('b')]);
    await queue.next();
    expect(player.videoId, 'a');
    connection = Connection.none;
    player
      ..status = PlaybackStatus.error
      ..at(const Duration(minutes: 3));
    await rest();
    expect(player.videoId, 'b');
    expect(player.snapshot.isPlaying, isTrue);
    expect(queue.items.map((Video v) => v.id), <String>['a']);
  });
}
