import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zentro/core/cancellation.dart';
import 'package:zentro/playback/sources/video_source.dart';
import 'package:zentro/data/downloads/download_manager.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/local/daos/download_dao.dart';
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/source_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  test('enqueue persists a record and worker runs', () async {
    final Directory tmp = await Directory.systemTemp.createTemp('zentro_dl_test');
    addTearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    const MethodChannel channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      return tmp.path;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final AppDatabase db = await AppDatabase.open(
      path: '${tmp.path}/test.db',
      factory: databaseFactoryFfi,
    );
    addTearDown(() async => db.close());

    final DownloadManager manager = DownloadManager(
      sourceManager: SourceManager(),
      dao: db.downloads,
    );
    addTearDown(manager.dispose);

    const Video video = Video(
      id: 'xzusELQ8lJU',
      title: 'Test trailer',
      channelId: 'ch1',
      channelTitle: 'WB',
      duration: Duration(minutes: 2),
    );
    const PlaybackQuality quality = PlaybackQuality(
      id: '360p-video',
      label: '360p',
      height: 360,
      container: 'mp4',
      codec: 'avc1',
      url: 'https://example.invalid/video.mp4',
      hasAudio: false,
    );
    const PlaybackAudioTrack audio = PlaybackAudioTrack(
      id: 'default',
      label: 'Audio',
      url: 'https://example.invalid/audio.m4a',
      isDefault: true,
    );

    final DownloadRecord record = await manager.enqueue(
      video: video,
      quality: quality,
      audioTrack: audio,
    );
    expect(record.status, 'queued');
    expect(record.audioPath, endsWith('audio.mp4'));
    // The worker attempts the (invalid) URL and lands on error, persisted.
    DownloadRecord? row;
    for (int i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      final List<DownloadRecord> rows = await db.downloads.all();
      if (rows.isNotEmpty) {
        row = rows.first;
        if (row.status == 'error') break;
      }
    }
    expect(row, isNotNull, reason: 'enqueue must persist a downloads row');
    expect(row!.status, 'error');

    // A server or an imported file may name a video anything.
    await expectLater(
      manager.enqueue(
        video: const Video(id: '../../../x', title: '', channelId: '', channelTitle: '', duration: Duration.zero),
        quality: quality,
        audioTrack: audio,
      ),
      throwsArgumentError,
    );
    expect(await db.downloads.all(), hasLength(1));

    // A voice-over is saved even beside a picture with sound of its own, and
    // its language is in the name.
    final DownloadRecord dubbed = await manager.enqueue(
      video: video,
      quality: const PlaybackQuality(
        id: '240p-muxed',
        label: '240p',
        height: 240,
        container: 'mp4',
        url: 'https://example.invalid/small.mp4',
        hasAudio: true,
      ),
      audioTrack: const PlaybackAudioTrack(
        id: 'pt-BR.3',
        label: '',
        languageCode: 'pt-BR.3',
        url: 'https://example.invalid/pt.m4a',
      ),
    );
    expect(dubbed.audioPath, endsWith('audio.pt-br.mp4'));
    // Its worker has to finish before the manager goes away.
    for (int i = 0; i < 40 && manager.recordFor(dubbed.id)?.status != 'error'; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('a file comes in pieces, goes on where it stopped, and survives a server without ranges', () async {
    // The test framework answers every request with 400 otherwise.
    HttpOverrides.global = null;
    final Directory tmp = await Directory.systemTemp.createTemp('zentro_pieces');
    addTearDown(() => tmp.delete(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (MethodCall _) async => tmp.path);
    final AppDatabase db = await AppDatabase.open(path: '${tmp.path}/test.db', factory: databaseFactoryFfi);
    addTearDown(db.close);

    final Uint8List file = Uint8List.fromList(List<int>.generate(20 * 1024 * 1024 + 5, (int i) => (i * 31 + (i >> 9)) & 255));
    final List<String?> asked = <String?>[];
    bool ranges = true;
    // Refuses the second piece the first time, as a broken connection would.
    bool breaks = true;
    final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((HttpRequest request) async {
      final String? range = request.headers.value('range');
      if (range != 'bytes=8388608-8388608') asked.add(range);
      if (!ranges || range == null) {
        request.response.add(file);
      } else {
        final List<int> ends = range.substring(6).split('-').map(int.parse).toList();
        if (ends[0] == 8388608 && breaks) {
          breaks = false;
          request.response.statusCode = 503;
        } else {
          final int end = ends[1] >= file.length ? file.length - 1 : ends[1];
          request.response
            ..statusCode = 206
            ..headers.set('content-range', 'bytes ${ends[0]}-$end/${file.length}')
            ..add(Uint8List.sublistView(file, ends[0], end + 1));
        }
      }
      await request.response.close();
    });

    final DownloadManager manager = DownloadManager(sourceManager: SourceManager(), dao: db.downloads);
    addTearDown(manager.dispose);
    Future<DownloadRecord> end(String id) async {
      for (int i = 0; i < 100; i++) {
        final DownloadRecord record = manager.recordFor(id)!;
        if (record.status == 'completed' || record.status == 'error') return record;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      fail('still running');
    }

    Future<DownloadRecord> start(String label) => manager.enqueue(
      video: const Video(id: 'xzusELQ8lJU', title: '', channelId: '', channelTitle: ''),
      quality: PlaybackQuality(id: label, label: label, height: 360, url: 'http://127.0.0.1:${server.port}/v.mp4', hasAudio: true),
    );

    final DownloadRecord first = await start('360p');
    expect((await end(first.id)).status, 'error');
    await manager.resume(first.id);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final DownloadRecord done = await end(first.id);
    expect(done.status, 'completed', reason: done.error);
    expect(await File(done.videoPath).readAsBytes(), file);
    expect(asked, <String>['bytes=0-8388607', 'bytes=8388608-16777215', 'bytes=8388608-16777215', 'bytes=16777216-25165823']);

    ranges = false;
    final DownloadRecord whole = await end((await start('480p')).id);
    expect(whole.status, 'completed', reason: whole.error);
    expect(await File(whole.videoPath).readAsBytes(), file);
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('many at once: in order, up to the quality asked for, and one that is gone holds nobody up', () async {
    HttpOverrides.global = null;
    final Directory tmp = await Directory.systemTemp.createTemp('zentro_many');
    addTearDown(() => tmp.delete(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (MethodCall _) async => tmp.path);
    final AppDatabase db = await AppDatabase.open(path: '${tmp.path}/test.db', factory: databaseFactoryFfi);
    addTearDown(db.close);
    final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((HttpRequest request) async {
      request.response.write('film');
      await request.response.close();
    });

    final _Shelf shelf = _Shelf('http://127.0.0.1:${server.port}/v.mp4');
    final DownloadManager manager = DownloadManager(
      sourceManager: SourceManager(sources: <VideoSource>[shelf], probeUrls: false),
      dao: db.downloads,
    );
    addTearDown(manager.dispose);
    Video video(String id, {bool live = false}) =>
        Video(id: id, title: id, channelId: '', channelTitle: '', liveBroadcastContent: live ? 'live' : 'none');
    Future<void> rest() async {
      for (int i = 0; i < 100 && manager.hasActive; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(manager.hasActive, isFalse);
    }

    const String gone = 'gonegonegon';
    final List<Video> all = <Video>[video('aaaaaaaaaaa'), video(gone), video('bbbbbbbbbbb'), video('lllllllllll', live: true)];
    expect(await manager.enqueueAll(all, maxLines: 720), 3);
    await rest();
    expect(shelf.asked.toSet().toList(), <String>['aaaaaaaaaaa', gone, 'bbbbbbbbbbb']);
    expect(manager.recordFor('aaaaaaaaaaa@720p')?.status, 'completed');
    expect(manager.recordFor('bbbbbbbbbbb@720p')?.status, 'completed');
    expect(manager.recordFor('$gone@≤720p')?.status, 'error');
    expect(manager.records, hasLength(3));
    expect(<String>{for (final DownloadRecord r in await db.downloads.all()) r.id}, <String>{
      for (final DownloadRecord r in manager.records) r.id,
    });

    expect(manager.missing(all).map((Video v) => v.id), <String>[gone], reason: 'the rest is here');
    // Everything is above what was asked for: then the smallest.
    await manager.enqueueAll(<Video>[video('ccccccccccc')], maxLines: 144);
    await rest();
    expect(manager.recordFor('ccccccccccc@360p')?.status, 'completed');

    // Deleted while the video is still being asked about.
    shelf.slow = true;
    await manager.enqueueAll(<Video>[video('ddddddddddd'), video('eeeeeeeeeee')], maxLines: 720);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await manager.delete('ddddddddddd@≤720p');
    await manager.pause('eeeeeeeeeee@≤720p');
    await rest();
    expect(manager.records.where((DownloadRecord r) => r.videoId == 'ddddddddddd'), isEmpty);
    expect(manager.recordFor('eeeeeeeeeee@≤720p')?.status, 'paused');
    await manager.resume('eeeeeeeeeee@≤720p');
    await rest();
    expect(manager.recordFor('eeeeeeeeeee@720p')?.status, 'completed');
  }, timeout: const Timeout(Duration(minutes: 1)));
}

/// Has every video but one, in three qualities.
class _Shelf implements VideoSource {
  _Shelf(this.url);

  final String url;
  final List<String> asked = <String>[];
  bool slow = false;

  @override
  String get id => 'shelf';
  @override
  String get label => 'shelf';
  @override
  bool get supportedOnCurrentPlatform => true;

  @override
  Future<PlaybackSourceResult> resolve(String videoId, {bool live = false, RequestCanceller? canceller}) async {
    asked.add(videoId);
    if (slow) await Future<void>.delayed(const Duration(milliseconds: 400));
    if (videoId.startsWith('gone')) throw PlaybackSourceException('gone');
    return PlaybackSourceResult(
      sourceId: id,
      sourceLabel: label,
      videoUrl: url,
      qualities: <PlaybackQuality>[
        for (final int h in <int>[1080, 360, 720])
          PlaybackQuality(id: '$h', label: '${h}p', height: h, url: url, hasAudio: true),
      ],
    );
  }
}
