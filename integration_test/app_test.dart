import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' hide Page;
import 'package:zentro/app/app.dart';
import 'package:zentro/app/providers.dart';
import 'package:zentro/app/router.dart';
import 'package:zentro/core/l10n/app_strings.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/design/components.dart';
import 'package:zentro/features/transfer/transfer_files.dart';
import 'package:zentro/main.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/player_controller.dart';

import '../test/support/takeout_fixture.dart';

/// Drives the real app: real window, database file, network and player.
///
/// flutter test integration_test -d windows --dart-define=ZENTRO_DATA_DIR=C:/some/empty/folder
class _Files extends TransferFiles {
  String? next;
  Uint8List? saved;

  @override
  Future<ChosenFile?> pick({required String title, required String extension}) async =>
      next == null ? null : ChosenFile(next!);

  @override
  Future<bool> save({required String title, required String name, required Uint8List bytes}) async {
    saved = bytes;
    return true;
  }
}

const String _dataDir = String.fromEnvironment('ZENTRO_DATA_DIR');
const String _shots = String.fromEnvironment('ZENTRO_SHOTS');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the real app', (WidgetTester tester) async {
    expect(_dataDir, isNotEmpty, reason: 'never run against a real profile');
    final _Files files = _Files();
    await runZentro(overrides: <Override>[transferFilesProvider.overrideWithValue(files)]);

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

    expect(await until(() => find.byType(ZentroApp).evaluate().isNotEmpty), isTrue);
    final ProviderContainer app = ProviderScope.containerOf(
      tester.element(find.byType(ZentroApp)),
      listen: false,
    );
    final AppDatabase db = app.read(databaseProvider);
    Future<void> go(String to, {int ms = 1500}) async {
      app.read(routerProvider).go(to);
      await wait(ms);
    }

    await app.read(settingsControllerProvider.notifier).setLanguage('ru');
    final AppStrings ru = stringsForLocale('ru');

    // Home, from the network.
    final bool home = await until(() => find.byType(ZVideoCard).evaluate().isNotEmpty);
    note('home feed loaded: $home');
    await wait(2500);
    await shot('real-home');

    // Search.
    await go('/search');
    await tester.enterText(find.byType(TextField).first, 'blender open movie');
    await tester.tap(find.widgetWithText(FilledButton, ru.search));
    final bool found = await until(() => find.byType(ZVideoCard).evaluate().isNotEmpty);
    note('search loaded: $found');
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
      note('video plays: $plays, ${player.snapshot.status}, ${player.snapshot.position}, '
          'quality ${player.snapshot.qualities.length}, error ${player.snapshot.error}');
      await shot('real-watch');
      if (plays) {
        await player.pause();
        await wait(600);
        note('pause: ${player.snapshot.status == PlaybackStatus.paused}');
        await player.seek(const Duration(seconds: 30));
        await player.play();
        final bool sought = await until(() => player.snapshot.position.inSeconds >= 31, seconds: 30);
        note('seek: $sought at ${player.snapshot.position}');
      }
      await go('/home');
      note('mini player keeps playing: ${player.snapshot.isPlaying}');
      await shot('real-mini');
      await player.stopAndClear();
      await wait(800);
      note('history rows after watching: ${await db.videos.historyCount()}');
    }

    // Takeout import of a synthetic archive.
    final DateTime now = DateTime.now().toUtc();
    files.next = tempFile('takeout.zip', takeoutZip(<String, Object>{
      'Takeout/YouTube и YouTube Music/история/история просмотров.json': jsonEncode(<Object?>[
        for (int i = 0; i < 20000; i++)
          watchJson(
            i,
            time: now.subtract(Duration(minutes: 20 * i)),
            channel: i % 40,
            title: i % 3 == 0 ? 'Minecraft gameplay part $i' : 'Physics documentary $i',
            wrapper: 'Просмотрено видео "%"',
          ),
      ]),
    }));
    await go('/import-youtube');
    await tester.tap(find.text(ru.chooseArchive));
    expect(await until(() => find.text(ru.foundInArchive).evaluate().isNotEmpty), isTrue);
    await wait(500);
    await shot('real-import-preview');
    final Finder start = find.widgetWithText(FilledButton, ru.importAction);
    await tester.ensureVisible(start);
    await wait(500);
    final int before = await db.videos.historyCount();
    await tester.tap(start);
    expect(await until(() => find.text(ru.importDone).evaluate().isNotEmpty), isTrue);
    await shot('real-import-done');
    final int after = await db.videos.historyCount();
    note('takeout import: $before -> $after history rows');
    expect(after - before, 20000);
    await go('/interests');
    await shot('real-interests');

    // Zentro Code, out and in again.
    await go('/zentro-code');
    await tester.enterText(find.byKey(const ValueKey<String>('code-password')), 'correct horse');
    await tester.enterText(find.byKey(const ValueKey<String>('code-password-repeat')), 'correct horse');
    await wait(300);
    await tester.ensureVisible(find.widgetWithText(FilledButton, ru.codeCreate));
    await wait(300);
    final Stopwatch seal = Stopwatch()..start();
    await tester.tap(find.widgetWithText(FilledButton, ru.codeCreate));
    expect(await until(() => find.text(ru.codeSaved).evaluate().isNotEmpty, seconds: 90), isTrue);
    note('zentro code made: ${files.saved!.length} bytes in ${seal.elapsedMilliseconds} ms');
    files.next = tempFile('profile.zentro', files.saved!);
    await tester.tap(find.text(ru.codeOpen));
    await wait(300);
    await tester.tap(find.widgetWithText(FilledButton, ru.codeOpen));
    expect(await until(() => find.text(ru.codeEnterPassword).evaluate().isNotEmpty), isTrue);
    await tester.enterText(find.byKey(const ValueKey<String>('open-password')), 'correct horse');
    await wait(300);
    await tester.tap(find.widgetWithText(FilledButton, ru.codeOpen));
    expect(await until(() => find.text(ru.codeContents).evaluate().isNotEmpty, seconds: 90), isTrue);
    await shot('real-code-contents');
    note('zentro code opened');

    for (final String page in <String>['library', 'settings']) {
      await go('/$page');
      await shot('real-$page');
    }
    note('done');
  }, timeout: const Timeout(Duration(minutes: 8)));
}
