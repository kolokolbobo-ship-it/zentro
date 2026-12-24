import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' hide Page;
import 'package:zentro/app/profile_controller.dart';
import 'package:zentro/app/app.dart';
import 'package:zentro/app/providers.dart';
import 'package:zentro/app/router.dart';
import 'package:zentro/core/l10n/app_strings.dart';
import 'package:zentro/data/backup/backup_service.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/design/components.dart';
import 'package:zentro/main.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/player_controller.dart';

/// Drives the real app: real window, database file, network and player.
///
/// flutter test integration_test/app_test.dart -d windows --dart-define=ZENTRO_DATA_DIR=C:/some/empty/folder
const String _dataDir = String.fromEnvironment('ZENTRO_DATA_DIR');
const String _shots = String.fromEnvironment('ZENTRO_SHOTS');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the real app', (WidgetTester tester) async {
    expect(_dataDir, isNotEmpty, reason: 'never run against a real profile');
    await runZentro();
    // The window may be behind others, where the system sends it no keys.
    tester.testTextInput.register();

    Future<void> wait(int ms) async {
      final Stopwatch w = Stopwatch()..start();
      while (w.elapsedMilliseconds < ms) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<bool> until(bool Function() done, {int seconds = 40}) async {
      final Stopwatch w = Stopwatch()..start();
      while (!done()) {
        if (w.elapsed.inSeconds >= seconds) return false;
        await tester.pump(const Duration(milliseconds: 100));
      }
      return true;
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

    final List<String> report = <String>[];
    void note(String line) {
      report.add(line);
      // ignore: avoid_print
      print('CHECK $line');
    }

    final List<String> failures = <String>[];
    // The rest still runs, so that one report shows everything that broke.
    void check(String what, bool ok) {
      note('$what: $ok');
      if (!ok) failures.add(what);
    }

    expect(await until(() => find.byType(ZentroApp).evaluate().isNotEmpty), isTrue);
    final ProviderContainer app = ProviderScope.containerOf(
      tester.element(find.byType(ZentroApp)),
      listen: false,
    );
    // test/profile_flow_test.dart looks at the welcome; this one is about the app behind it.
    await app.read(profileProvider.notifier).leaveWelcome();
    final AppDatabase db = app.read(databaseProvider);
    Future<void> go(String to, {int ms = 1500}) async {
      app.read(routerProvider).go(to);
      await wait(ms);
    }

    await app.read(settingsControllerProvider.notifier).setLanguage('ru');
    final AppStrings ru = stringsForLocale('ru');

    // Home, from the network.
    final bool home = await until(() => find.byType(ZVideoCard).evaluate().isNotEmpty);
    check('home feed loaded', home);
    await wait(2500);
    await shot('real-home');

    // Search.
    await go('/search');
    await tester.enterText(find.byType(TextField).first, 'blender open movie');
    await tester.tap(find.widgetWithText(FilledButton, ru.search));
    final bool found = await until(() => find.byType(ZVideoCard).evaluate().isNotEmpty);
    check('search loaded', found);
    await wait(2000);
    await shot('real-search');

    // Playback of the first result.
    if (found) {
      final PlaybackController player = app.read(playbackControllerProvider);
      await tester.tap(find.byType(ZVideoCard).first);
      final bool plays = await until(
        () => player.snapshot.status == PlaybackStatus.playing && player.snapshot.position.inSeconds >= 3,
        seconds: 60,
      );
      check('video plays', plays);
      note('player: ${player.snapshot.status}, ${player.snapshot.position}, '
          'quality ${player.snapshot.qualities.length}, error ${player.snapshot.error}');
      await shot('real-watch');
      if (plays) {
        await player.pause();
        await wait(600);
        check('pause', player.snapshot.status == PlaybackStatus.paused);
        await player.seek(const Duration(seconds: 30));
        await player.play();
        final bool sought = await until(() => player.snapshot.position.inSeconds >= 31, seconds: 30);
        check('seek', sought);
      }
      await go('/home');
      check('mini player keeps playing', player.snapshot.isPlaying);
      await shot('real-mini');
      await player.stopAndClear();
      await wait(800);
      note('history rows after watching: ${await db.videos.historyCount()}');
    }

    // A backup, out and in again: the way to another device.
    final BackupService backup = app.read(backupServiceProvider);
    final int rows = await db.videos.historyCount();
    final String file = await backup.exportJson();
    await db.library.toggleLike(const Video(id: 'later', title: 'Later', channelId: 'c', channelTitle: 'C'));
    await backup.importJson(file);
    check('backup restored', await db.videos.historyCount() == rows && !await db.library.isLiked('later'));

    for (final String page in <String>['library', 'interests', 'settings']) {
      await go('/$page');
      await shot('real-$page');
    }
    note('done');
    expect(failures, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 8)));
}
