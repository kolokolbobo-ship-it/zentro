import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:zentro/app/app.dart';
import 'package:zentro/app/profile_controller.dart';
import 'package:zentro/app/providers.dart';
import 'package:zentro/app/router.dart';
import 'package:zentro/engine/zentro_engine.dart';
import 'package:zentro/features/home/home_screen.dart';
import 'package:zentro/main.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/player_controller.dart';
import 'package:zentro/playback/source_manager.dart';
import 'package:zentro/playback/sources/engine_source.dart';
import 'package:zentro/playback/sources/video_source.dart';

/// Hears a video that its author really dubbed, in the real app: the welcome,
/// the setting, the button of the player, and every source that has dubs.
///
/// flutter drive --profile -d windows --driver=test_driver/integration_test.dart
///   --target=integration_test/voice_over_test.dart --dart-define=ZENTRO_DATA_DIR=C:/some/empty/folder
const String _dataDir = String.fromEnvironment('ZENTRO_DATA_DIR');
const String _shots = String.fromEnvironment('ZENTRO_SHOTS');
const String _dubbed = '0e3GPea1Tyg';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('voice-overs', (WidgetTester tester) async {
    expect(_dataDir, isNotEmpty, reason: 'never run against a real profile');
    await runZentro();
    // The window may be behind others, where the system sends it no keys.
    tester.testTextInput.register();
    final List<String> failures = <String>[];

    Future<bool> until(bool Function() done, {int seconds = 25}) async {
      final Stopwatch w = Stopwatch()..start();
      while (!done()) {
        if (w.elapsed.inSeconds >= seconds) return false;
        await tester.pump(const Duration(milliseconds: 100));
      }
      return true;
    }

    Future<void> wait(int ms) async {
      final Stopwatch w = Stopwatch()..start();
      while (w.elapsedMilliseconds < ms) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> shot(String name) async {
      if (_shots.isEmpty) return;
      RenderObject? node = tester.renderObject(find.byType(ZentroApp));
      while (node != null && !node.isRepaintBoundary) {
        node = node.parent;
      }
      // ignore: invalid_use_of_protected_member
      final OffsetLayer layer = node!.layer! as OffsetLayer;
      final ui.Image image = await layer.toImage(node.paintBounds);
      final ByteData? png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    }

    /// Whether the engine itself plays [language], and goes on doing so.
    Future<void> hears(String step, PlaybackController c, String language) async {
      final NativePlayer engine = c.videoController.player.platform! as NativePlayer;
      String heard = '';
      final Duration from = c.snapshot.position;
      final Stopwatch w = Stopwatch()..start();
      bool ok = false;
      while (!ok && w.elapsed.inSeconds < 15) {
        await wait(200);
        final String file = await engine.getProperty('current-tracks/audio/external-filename');
        heard = file.isEmpty ? 'inside' : 'unknown';
        // The engine's address of a file stays the same.
        for (final PlaybackAudioTrack t in c.snapshot.audioTracks) {
          final EngineFile? own = t.file;
          if (own != null && await ZentroEngine.addressOf(own) == file) heard = t.language;
        }
        // Where the sound is, not only the picture.
        final double sound = double.tryParse(await engine.getProperty('audio-pts')) ?? 0;
        ok = heard.toLowerCase() == language && (sound * 1000 - c.snapshot.position.inMilliseconds).abs() < 1000 && c.snapshot.position - from > const Duration(milliseconds: 1500);
      }
      final String line =
          '$step: heard=$heard wanted=$language codec=${await engine.getProperty('audio-codec-name')} '
          'at ${from.inMilliseconds}->${c.snapshot.position.inMilliseconds} ms, ${w.elapsedMilliseconds} ms, '
          'tracks=${c.snapshot.audioTracks.length} ${c.snapshot.error ?? ''}';
      // ignore: avoid_print
      print('CHECK $line');
      if (!ok) failures.add(line);
    }

    // The welcome.
    expect(await until(() => find.byKey(const ValueKey<String>('welcome-start')).evaluate().isNotEmpty), isTrue);
    await wait(3500);
    await tester.enterText(find.byKey(const ValueKey<String>('profile-name')), 'Kim');
    await tester.tap(find.byKey(const ValueKey<String>('avatar-preset:2')));
    await wait(300);
    await shot('live-welcome');
    final ProviderContainer app = ProviderScope.containerOf(tester.element(find.byType(ZentroApp)), listen: false);
    await app.read(settingsControllerProvider.notifier).setZettiSound(false);
    await tester.ensureVisible(find.byKey(const ValueKey<String>('welcome-start')));
    await tester.tap(find.byKey(const ValueKey<String>('welcome-start')));
    // YouTube is offered once, over the home page.
    final Finder skip = find.byKey(const ValueKey<String>('transfer-skip'));
    expect(await until(() => skip.evaluate().isNotEmpty || find.byType(HomeScreen).evaluate().isNotEmpty), isTrue);
    await wait(500);
    if (skip.evaluate().isNotEmpty) {
      await tester.ensureVisible(skip);
      await tester.tap(skip);
    }
    expect(await until(() => find.byType(HomeScreen).evaluate().isNotEmpty), isTrue);
    expect(app.read(profileProvider).profile.avatar, 'preset:2');
    if (app.read(profileProvider).profile.name != 'Kim') failures.add('the nickname was not saved');
    await wait(500);

    // The setting, then the button.
    await app.read(settingsControllerProvider.notifier).setAudioLanguage('ru');
    final PlaybackController player = app.read(playbackControllerProvider);
    await player.setVolume(0);
    unawaited(app.read(routerProvider).push('/watch/$_dubbed'));
    await until(() => player.snapshot.audioTracks.isNotEmpty || player.snapshot.error != null);
    await hears('app, setting', player, 'ru');
    final Finder button = find.byKey(const ValueKey<String>('player-audio'));
    if (button.evaluate().isEmpty) await tester.tapAt(tester.getCenter(find.byType(ZentroApp)));
    await wait(300);
    await shot('live-player');
    await tester.tap(button);
    await wait(700);
    await shot('live-voice-overs');
    await tester.ensureVisible(find.text('Deutsch'));
    await tester.tap(find.text('Deutsch'));
    await hears('app, button', player, 'de');
    await player.selectQuality(
      player.snapshot.qualities.firstWhere((PlaybackQuality q) => q.id != player.snapshot.selectedQualityId).id,
    );
    await hears('app, other quality', player, 'de');
    // From the middle, as when somebody comes back to a video. Not simply
    // awaited: the engine needs frames to be drawn.
    unawaited(player.load(_dubbed, force: true, startAt: const Duration(seconds: 600)));
    await until(() => player.snapshot.isPlaying && player.snapshot.position.inSeconds >= 600);
    await hears('app, resumed at 10 min', player, 'ru');
    await app.read(settingsControllerProvider.notifier).setAudioLanguage(originalAudio);
    await hears('app, setting changed while playing', player, 'en-us');

    // Public servers come and go, so this one only reports.
    try {
      final PlaybackSourceResult r = await SourceManager(
        sources: <VideoSource>[const EngineSource.invidious()],
      ).resolve(_dubbed);
      // ignore: avoid_print
      print('CHECK invidious: ${r.audioTracks.length} tracks, ru=${r.audioTrackFor('ru')?.language}');
    } catch (error) {
      // ignore: avoid_print
      print('CHECK invidious: ${'$error'.replaceAll('\n', ' ')}');
    }
    expect(failures, isEmpty);
  });
}
