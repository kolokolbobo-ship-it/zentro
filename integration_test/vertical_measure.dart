import 'dart:async';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zentro/app/app.dart';
import 'package:zentro/app/profile_controller.dart';
import 'package:zentro/app/router.dart';
import 'package:zentro/features/vertical/vertical_screen.dart';
import 'package:zentro/main.dart';
import 'package:zentro/playback/player_view.dart';

/// Turns fifty real videos of the vertical feed and says what it cost. Not a
/// test but a program, so that it can run optimised:
///
/// flutter build linux --profile -t integration_test/vertical_measure.dart --dart-define=ZENTRO_DATA_DIR=/some/empty/folder
const int _turns = 50;

Future<void> main() async {
  if (const String.fromEnvironment('ZENTRO_DATA_DIR').isEmpty) {
    stderr.writeln('never run against a real profile');
    exit(2);
  }
  await runZentro();
  await Future<void>.delayed(const Duration(seconds: 2));
  final ProviderContainer app = ProviderScope.containerOf(_first<ZentroApp>()!, listen: false);
  await app.read(profileProvider.notifier).leaveWelcome();
  await Future<void>.delayed(const Duration(seconds: 1));
  _say('before ${_rss()} MB');
  unawaited(app.read(routerProvider).push('/vertical'));

  final List<FrameTiming> frames = <FrameTiming>[];
  WidgetsBinding.instance.addTimingsCallback(frames.addAll);
  final List<int> waits = <int>[];
  final Set<String> played = <String>{};
  int failed = 0;
  int most = 0;
  int players = 0;
  for (int i = 0; i <= _turns; i++) {
    final Stopwatch wait = Stopwatch()..start();
    String? now;
    while (now == null && wait.elapsed < const Duration(seconds: 12)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      now = _playing(played);
    }
    if (now == null) {
      failed++;
      _say('$i did not start');
    } else {
      played.add(now);
      if (i > 0) waits.add(wait.elapsedMilliseconds);
    }
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    final int rss = _rss();
    if (rss > most) most = rss;
    if (i % 10 == 0) _say('$i: $rss MB, threads ${Directory('/proc/self/task').listSync().length}');
    players = _all<PlainPicture>().length > players ? _all<PlainPicture>().length : players;
    final PageController? pages = (_first<PageView>()?.widget as PageView?)?.controller;
    if (i < _turns) await pages?.nextPage(duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
  }
  waits.sort();
  final List<int> costs = <int>[
    for (final FrameTiming f in frames) f.buildDuration.inMicroseconds + f.rasterDuration.inMicroseconds,
  ]..sort();
  _say('played ${played.length}, failed $failed, most $most MB, pictures at once $players');
  _say('start after a turn: median ${waits[waits.length ~/ 2]} ms, 90% ${waits[waits.length * 9 ~/ 10]} ms, worst ${waits.last} ms');
  _say(
    'frames ${costs.length}: median ${costs[costs.length ~/ 2] / 1000} ms, 99% ${costs[costs.length * 99 ~/ 100] / 1000} ms, '
    'over 16.7 ms: ${costs.where((int c) => c > 16700).length}',
  );
  app.read(routerProvider).go('/home');
  await Future<void>.delayed(const Duration(seconds: 4));
  _say('closed: ${_rss()} MB, still open: ${_first<VerticalScreen>() != null}');
  exit(0);
}

void _say(String line) => stdout.writeln('MEASURE $line');

int _rss() => ProcessInfo.currentRss >> 20;

String? _playing(Set<String> before) {
  for (final Element e in _all<PlainPicture>()) {
    final (String? id, bool on) = ((e.widget as PlainPicture).player.videoId, (e.widget as PlainPicture).player.snapshot.isPlaying);
    if (on && id != null && !before.contains(id)) return id;
  }
  return null;
}

Element? _first<T extends Widget>() => _all<T>().firstOrNull;

List<Element> _all<T extends Widget>() {
  final List<Element> found = <Element>[];
  void look(Element e) {
    if (e.widget is T) found.add(e);
    e.visitChildren(look);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(look);
  return found;
}
