import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/data/downloads/download_manager.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/local/daos/download_dao.dart';
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/source_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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

    final AppDatabase db = await AppDatabase.open(path: '${tmp.path}/test.db');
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
  }, timeout: const Timeout(Duration(minutes: 2)));
}
