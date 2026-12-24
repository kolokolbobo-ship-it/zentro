import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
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
}
