import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/sleep_timer.dart';

import 'support/scripted_player.dart';

void main() {
  late DateTime now;
  late ScriptedPlayer player;
  late SleepTimer timer;

  setUp(() {
    now = DateTime(2026);
    player = ScriptedPlayer()..open('v');
    timer = SleepTimer(now: () => now)..attach(player);
  });

  /// Moves both clocks, the timer's own ticks included.
  Future<void> pass(WidgetTester tester, Duration time) async {
    const Duration step = Duration(milliseconds: 200);
    for (Duration t = Duration.zero; t < time; t += step) {
      now = now.add(step);
      await tester.pump(step);
    }
  }

  testWidgets('goes quiet for ten seconds, pauses, then gives the volume back', (WidgetTester tester) async {
    timer.start(const Duration(minutes: 15));
    expect(timer.remaining, const Duration(minutes: 15));
    await pass(tester, const Duration(minutes: 14, seconds: 49));
    expect(player.fade, 1);
    await pass(tester, const Duration(seconds: 6));
    expect(player.fade, closeTo(0.5, 0.03));
    expect(player.calls, isNot(contains('pause')));
    await pass(tester, const Duration(seconds: 6));
    expect(timer.isActive, isFalse);
    expect(player.status, PlaybackStatus.paused);
    expect(player.calls.sublist(player.calls.indexOf('pause') - 1), <String>['fade 0.00', 'pause', 'fade 1.00']);
  });

  testWidgets('more time in the last seconds brings the sound back', (WidgetTester tester) async {
    timer.start(const Duration(seconds: 12));
    await pass(tester, const Duration(seconds: 8));
    expect(player.fade, lessThan(0.5));
    timer.extend(const Duration(minutes: 15));
    expect(player.fade, 1);
    expect(timer.remaining! > const Duration(minutes: 15), isTrue);
    timer.cancel();
  });

  testWidgets('a cancelled timer does nothing', (WidgetTester tester) async {
    timer.start(const Duration(seconds: 12));
    await pass(tester, const Duration(seconds: 8));
    timer.cancel();
    expect(player.fade, 1);
    await pass(tester, const Duration(seconds: 10));
    expect(player.calls, isNot(contains('pause')));
  });

  testWidgets('a computer that slept past the time pauses at once', (WidgetTester tester) async {
    timer.start(const Duration(minutes: 30));
    now = now.add(const Duration(hours: 5));
    await tester.pump(const Duration(milliseconds: 200));
    expect(player.status, PlaybackStatus.paused);
  });

  test('until the end: quiet by the real time left at 2x, and nothing follows', () async {
    await player.setRate(2);
    timer.startUntilEnd();
    player.at(const Duration(minutes: 9, seconds: 30));
    expect(player.fade, 1, reason: '30 seconds of video are 15 seconds of time');
    player.at(const Duration(minutes: 9, seconds: 50));
    expect(player.fade, closeTo(0.5, 0.01));
    player.end();
    expect(timer.isActive, isFalse);
    expect(timer.videoEnded('v'), isTrue, reason: 'the queue asks after the timer has stopped');
    await Future<void>.delayed(Duration.zero);
    expect(player.fade, 1);
    expect(SleepTimer().videoEnded('v'), isFalse);
  });

  testWidgets('every attached player is paused', (WidgetTester tester) async {
    final ScriptedPlayer vertical = ScriptedPlayer()..open('short');
    timer
      ..attach(vertical)
      ..start(const Duration(seconds: 5));
    await pass(tester, const Duration(seconds: 6));
    expect(vertical.status, PlaybackStatus.paused);
    timer.detach(vertical);
  });
}
