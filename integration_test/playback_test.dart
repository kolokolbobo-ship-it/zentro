import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:zentro/app/app.dart';
import 'package:zentro/app/profile_controller.dart';
import 'package:zentro/app/providers.dart';
import 'package:zentro/app/router.dart';
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/main.dart';
import 'package:zentro/playback/play_queue.dart';
import 'package:zentro/playback/player_controller.dart';
import 'package:zentro/playback/sleep_timer.dart';

/// Speed, sleep timer and queue with real videos and the real player.
///
/// flutter test integration_test/playback_test.dart -d linux --dart-define=ZENTRO_DATA_DIR=/some/empty/folder
const String _dataDir = String.fromEnvironment('ZENTRO_DATA_DIR');
const String _shots = String.fromEnvironment('ZENTRO_SHOTS');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('speed, sleep timer and queue', (WidgetTester tester) async {
    expect(_dataDir, isNotEmpty, reason: 'never run against a real profile');
    await runZentro();
    final List<String> failures = <String>[];
    void check(String what, bool ok, [Object? detail]) {
      // ignore: avoid_print
      print('CHECK $what: $ok${detail == null ? '' : ' ($detail)'}');
      if (!ok) failures.add(what);
    }

    Future<bool> until(bool Function() done, {int seconds = 40}) async {
      final Stopwatch w = Stopwatch()..start();
      while (!done()) {
        if (w.elapsed.inSeconds >= seconds) return false;
        await tester.pump(const Duration(milliseconds: 50));
      }
      return true;
    }

    Future<void> wait(int ms) async {
      final Stopwatch w = Stopwatch()..start();
      await until(() => w.elapsedMilliseconds >= ms);
    }

    Future<void> shot(String name) async {
      if (_shots.isEmpty) return;
      RenderObject? node = tester.renderObject(find.byType(ZentroApp));
      while (node != null && !node.isRepaintBoundary) {
        node = node.parent;
      }
      // ignore: invalid_use_of_protected_member
      final ui.Image image = await (node!.layer! as OffsetLayer).toImage(node.paintBounds);
      final ByteData? png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    }

    expect(await until(() => find.byType(ZentroApp).evaluate().isNotEmpty), isTrue);
    final ProviderContainer app = ProviderScope.containerOf(tester.element(find.byType(ZentroApp)), listen: false);
    await app.read(profileProvider.notifier).leaveWelcome();
    await app.read(settingsControllerProvider.notifier).setLanguage('ru');
    final PlaybackController player = app.read(playbackControllerProvider);
    final PlayQueue queue = app.read(playQueueProvider);
    final SleepTimer sleep = app.read(sleepTimerProvider);
    bool plays(String id, [int seconds = 2]) =>
        player.videoId == id && player.snapshot.isPlaying && player.snapshot.position.inSeconds >= seconds;

    /// Seconds of video for each second of the clock.
    Future<double> pace() async {
      final Duration from = player.snapshot.position;
      final Stopwatch w = Stopwatch()..start();
      await wait(4000);
      return (player.snapshot.position - from).inMilliseconds / w.elapsedMilliseconds;
    }

    // Nineteen seconds long, and then an open film.
    const String short = 'jNQXAC9IVRw';
    const String film = 'aqz-KE-bpKQ';
    app.read(routerProvider).go('/home');
    await wait(500);
    app.read(routerProvider).push('/watch/$film');
    check('a video plays', await until(() => plays(film), seconds: 60), '${player.snapshot.status} ${player.snapshot.errorDetail}');
    double measured = await pace();
    check('normal speed', (measured - 1).abs() < 0.15, measured.toStringAsFixed(2));
    await player.setBoost(true);
    measured = await pace();
    check('twice as fast while held', (measured - 2).abs() < 0.3, measured.toStringAsFixed(2));
    await player.setBoost(false);
    await player.setRate(1.5);
    measured = await pace();
    check('speed 1.5', (measured - 1.5).abs() < 0.25, measured.toStringAsFixed(2));
    await player.setRate(1);
    await shot('real-player');

    // ignore: avoid_print
    print('MARK fade starts');
    sleep.start(const Duration(seconds: 12));
    final double before = player.snapshot.volume;
    check('the sleep timer pauses', await until(() => !player.snapshot.isPlaying, seconds: 20), sleep.isActive);
    // ignore: avoid_print
    print('MARK paused');
    check('the chosen volume stays', player.snapshot.volume == before);

    await queue.addAll(<Video>[
      const Video(id: short, title: 'Me at the zoo', channelId: '', channelTitle: 'jawed'),
      const Video(id: 'xxxxxxxxxxx', title: 'No such video', channelId: '', channelTitle: ''),
      const Video(id: film, title: 'Big Buck Bunny', channelId: '', channelTitle: 'Blender'),
    ]);
    await wait(500);
    await shot('real-queue');
    final List<String> skipped = <String>[];
    queue.skipped.listen((Video v) => skipped.add(v.id));
    await queue.next();
    check('the queue plays its first', await until(() => plays(short), seconds: 40), player.snapshot.status);
    // With no page of the video open any more.
    app.read(routerProvider).go('/library');
    check(
      'the next one follows by itself, past the one that is gone',
      await until(() => plays(film), seconds: 100),
      '${player.videoId} ${player.snapshot.status} skipped=$skipped',
    );
    check('the missing video is named', skipped.join() == 'xxxxxxxxxxx');
    check('the queue is empty', queue.isEmpty);
    await shot('real-mini-player');
    await player.stopAndClear();
    expect(failures, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 6)));
}
