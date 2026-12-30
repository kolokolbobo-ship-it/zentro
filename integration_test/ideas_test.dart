import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:zentro/app/app.dart';
import 'package:zentro/app/profile_controller.dart';
import 'package:zentro/app/providers.dart';
import 'package:zentro/data/downloads/download_manager.dart';
import 'package:zentro/data/local/daos/download_dao.dart';
import 'package:zentro/data/phrases/phrase_library.dart';
import 'package:zentro/data/phrases/phrase_store.dart';
import 'package:zentro/data/trip/trip.dart';
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/main.dart';
import 'package:zentro/playback/play_queue.dart';
import 'package:zentro/playback/player_controller.dart';

/// Trip, search by phrase and Tunnel with real videos.
///
/// flutter test integration_test/ideas_test.dart -d linux --dart-define=ZENTRO_DATA_DIR=/some/empty/folder
///
/// With `--dart-define=ZENTRO_AIRPLANE=true` it waits, after `MARK airplane`,
/// for the connection of the device to be cut for real.
const String _dataDir = String.fromEnvironment('ZENTRO_DATA_DIR');
const bool _airplane = bool.fromEnvironment('ZENTRO_AIRPLANE');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('trip, phrases and tunnel', (WidgetTester tester) async {
    expect(_dataDir, isNotEmpty, reason: 'never run against a real profile');
    final StreamController<List<ConnectivityResult>> network = StreamController<List<ConnectivityResult>>();
    await runZentro(
      overrides: <Override>[if (!_airplane) connectivityProvider.overrideWith((Ref ref) => network.stream)],
    );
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

    expect(await until(() => find.byType(ZentroApp).evaluate().isNotEmpty), isTrue);
    final ProviderContainer app = ProviderScope.containerOf(tester.element(find.byType(ZentroApp)), listen: false);
    await app.read(profileProvider.notifier).leaveWelcome();
    final PlaybackController player = app.read(playbackControllerProvider);
    final PlayQueue queue = app.read(playQueueProvider);
    final DownloadManager downloads = app.read(downloadManagerProvider);
    final PhraseLibrary phrases = app.read(phraseLibraryProvider);

    // The words of a song that everybody knows.
    final Video song = await app.read(catalogRepositoryProvider).video('dQw4w9WgXcQ');
    await app.read(libraryRepositoryProvider).toggleLike(song);
    final PhraseStore store = await phrases.store;
    check('search engine', store.engine.startsWith('fts'), store.engine);
    await phrases.fill();
    final List<PhraseResult> found = await phrases.search('never gonna give');
    check('phrase in a saved video', found.isNotEmpty, found.firstOrNull?.hits.firstOrNull?.start);
    check('size of the subtitles', await store.sizeBytes() > 0, await store.sizeBytes());

    final Stopwatch gathering = Stopwatch()..start();
    final TripPool pool = await gatherTrip(
      catalog: app.read(catalogRepositoryProvider),
      library: app.read(libraryRepositoryProvider),
      speeds: app.read(databaseProvider).speeds,
      settings: app.read(settingsControllerProvider),
    );
    check('trip pool', pool.items.isNotEmpty, '${pool.items.length} videos in ${gathering.elapsedMilliseconds} ms');
    for (final int minutes in <int>[20, 45, 90]) {
      final Duration wanted = Duration(minutes: minutes);
      final List<TripItem> trip = pool.pick(wanted);
      check('trip of $minutes', tripFits(trip, wanted), '${trip.length} videos, ${tripTime(trip)}');
    }

    // Short films under a free licence, and one that is not downloaded.
    await app.read(settingsControllerProvider.notifier).setTunnel(true);
    await app.read(settingsControllerProvider.notifier).setTunnelOnMobile(true);
    const List<String> films = <String>['aqz-KE-bpKQ', 'WhWc3b3KhnY', 'Y-rmzh0PI3c'];
    await queue.addAll(<Video>[
      for (final String id in films) Video(id: id, title: id, channelId: '', channelTitle: '', duration: const Duration(minutes: 10)),
    ]);
    bool here(String id) => downloads.records.any((DownloadRecord r) => r.videoId == id && r.isCompleted);
    await queue.next();
    check('streams while loading ahead', await until(() => player.videoId == films[0] && player.snapshot.isPlaying));
    check('the next one comes to the device', await until(() => here(films[1]), seconds: 150), downloads.records.map((DownloadRecord r) => '${r.videoId} ${r.status} ${r.error ?? ''}'));
    check('marked as downloaded ahead', downloads.early.contains(films[1]));
    check('still plays', player.videoId == films[0] && player.snapshot.isPlaying);
    // What is not here must be passed over.
    await queue.playNext(const Video(id: 'M7lc1UVf-VE', title: 'not here', channelId: '', channelTitle: '', duration: Duration(minutes: 4)));

    if (_airplane) {
      // ignore: avoid_print
      print('MARK airplane');
      check('no connection', await until(() => !app.read(isOnlineProvider), seconds: 60));
      final Stopwatch cut = Stopwatch()..start();
      check('goes on with what is here', await until(() => player.videoId == films[1] && player.snapshot.isPlaying, seconds: 240), '${cut.elapsed}');
    } else {
      network.add(const <ConnectivityResult>[ConnectivityResult.none]);
      await until(() => !app.read(isOnlineProvider));
      await player.seek(player.snapshot.duration - const Duration(seconds: 2));
      check('goes on with what is here', await until(() => player.videoId == films[1] && player.snapshot.isPlaying), player.videoId);
    }
    check('from the device', player.snapshot.sourceId == 'local', player.snapshot.sourceId);
    check('the others wait', queue.items.isNotEmpty, queue.items.map((Video v) => v.id));
    final String file = downloads.records.firstWhere((DownloadRecord r) => r.videoId == films[1]).videoPath;
    if (here(films[2])) {
      await player.seek(player.snapshot.duration - const Duration(seconds: 2));
      check('and on again', await until(() => player.videoId == films[2] && player.snapshot.isPlaying));
      check('what was watched is deleted', await until(() => !File(file).existsSync()));
    }
    await player.stopAndClear();
    expect(failures, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 10)));
}
