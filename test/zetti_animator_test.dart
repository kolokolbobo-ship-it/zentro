import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/design/zetti3d/zetti_3d_view.dart';
import 'package:zentro/design/zetti3d/zetti_animation.dart';
import 'package:zentro/design/zetti3d/zetti_animator.dart';
import 'package:zentro/design/zetti_mascot.dart';

class _FakeRig implements ZettiRig {
  final Map<ZettiAnimation, double> weights = <ZettiAnimation, double>{};
  final Map<ZettiAnimation, double> times = <ZettiAnimation, double>{};

  @override
  double durationOf(ZettiAnimation animation) => 1;

  @override
  void pose(ZettiAnimation animation, double time, double weight) {
    weights[animation] = weight;
    times[animation] = time;
  }

  double get total => weights.values.fold(0, (double a, double b) => a + b);
}

void main() {
  late _FakeRig rig;
  late ZettiAnimator zetti;

  void run(double seconds) {
    for (int i = 0; i < (seconds * 60).round(); i++) {
      zetti.advance(1 / 60);
      expect(rig.total, closeTo(1, 1e-9), reason: 'the bind pose must never leak in');
    }
  }

  setUp(() {
    rig = _FakeRig();
    zetti = ZettiAnimator(rig, ambient: false);
  });

  test('a one-shot plays once and returns to idle', () {
    expect(zetti.play(ZettiAnimation.wave), isTrue);
    run(0.5);
    expect(zetti.current, ZettiAnimation.wave);
    run(1);
    expect(zetti.current, ZettiAnimation.idle);
    expect(rig.weights[ZettiAnimation.wave], 0);
    expect(rig.weights[ZettiAnimation.idle], 1);
  });

  test('loops keep going until something replaces them', () {
    zetti.play(ZettiAnimation.dance);
    run(10);
    expect(zetti.current, ZettiAnimation.dance);
    zetti.rest();
    run(1);
    expect(zetti.current, ZettiAnimation.idle);
  });

  test('transitions are gradual', () {
    zetti.play(ZettiAnimation.happy);
    zetti.advance(0.05);
    expect(rig.weights[ZettiAnimation.happy], inExclusiveRange(0, 0.5));
    expect(rig.weights[ZettiAnimation.idle], inExclusiveRange(0.5, 1));
  });

  test('a background glance never interrupts a reaction, a drag interrupts both', () {
    zetti.play(ZettiAnimation.tapReaction);
    expect(zetti.play(ZettiAnimation.lookAround), isFalse);
    expect(zetti.play(ZettiAnimation.happy), isFalse);
    expect(zetti.current, ZettiAnimation.tapReaction);
    expect(zetti.play(ZettiAnimation.dragReaction), isTrue);
    expect(zetti.play(ZettiAnimation.tapReaction), isFalse);
    expect(zetti.play(ZettiAnimation.happy, force: true), isTrue);
  });

  test('tapping again replays from the end instead of jumping back', () {
    zetti.play(ZettiAnimation.tapReaction);
    run(0.5);
    zetti.play(ZettiAnimation.tapReaction);
    zetti.advance(1 / 60);
    expect(rig.times[ZettiAnimation.tapReaction], greaterThan(0.5));
    run(0.7);
    expect(zetti.current, ZettiAnimation.tapReaction);
    run(1);
    expect(zetti.current, ZettiAnimation.idle);
  });

  test('a clip caught while fading out carries on without a jump', () {
    zetti.play(ZettiAnimation.happy);
    run(0.5);
    zetti.play(ZettiAnimation.sad);
    zetti.advance(0.05);
    final double before = rig.times[ZettiAnimation.happy]!;
    zetti.play(ZettiAnimation.happy);
    zetti.advance(1 / 60);
    expect(rig.times[ZettiAnimation.happy], closeTo(before + 1 / 60, 1e-9));
  });

  test('he falls, gets up and carries on', () {
    zetti.play(ZettiAnimation.fall);
    run(1.1);
    expect(zetti.current, ZettiAnimation.getUp);
    expect(rig.weights[ZettiAnimation.getUp], 1);
    run(1.1);
    expect(zetti.current, ZettiAnimation.idle);
  });

  test('he dozes off when left alone and wakes up before reacting', () {
    zetti = ZettiAnimator(rig, ambient: false, sleepAfter: const Duration(seconds: 3));
    run(3.2);
    expect(zetti.current, ZettiAnimation.sleep);
    run(5);
    expect(zetti.current, ZettiAnimation.sleepLoop);
    expect(zetti.play(ZettiAnimation.wave), isTrue);
    expect(zetti.current, ZettiAnimation.wakeUp);
    run(1.1);
    expect(zetti.current, ZettiAnimation.wave);
  });

  test('idle is broken up by small glances', () {
    zetti = ZettiAnimator(rig, random: math.Random(1));
    final Set<ZettiAnimation> seen = <ZettiAnimation>{};
    for (int i = 0; i < 60 * 60; i++) {
      zetti.advance(1 / 60);
      seen.add(zetti.current);
    }
    expect(seen, <ZettiAnimation>{ZettiAnimation.idle, ZettiAnimation.lookAround, ZettiAnimation.blink});
  });

  test('random requests always leave a complete pose', () {
    final math.Random random = math.Random(7);
    for (int i = 0; i < 2000; i++) {
      zetti.play(
        ZettiAnimation.values[random.nextInt(ZettiAnimation.values.length)],
        force: random.nextBool(),
      );
      run(random.nextDouble() * 0.4);
    }
  });

  test('the bundled model contains every clip, with bones, face and glow', () {
    final Uint8List bytes = File('assets/zetti3d/zetti.glb').readAsBytesSync();
    final int length = ByteData.sublistView(bytes).getUint32(12, Endian.little);
    final Map<String, dynamic> gltf =
        jsonDecode(utf8.decode(bytes.sublist(20, 20 + length))) as Map<String, dynamic>;
    final Map<String, Set<String>> clips = <String, Set<String>>{
      for (final dynamic animation in gltf['animations'] as List<dynamic>)
        animation['name'] as String: <String>{
          for (final dynamic channel in animation['channels'] as List<dynamic>)
            channel['target']['path'] as String,
        },
    };
    expect(clips.keys.toSet(), ZettiAnimation.values.map((ZettiAnimation a) => a.clip).toSet());
    for (final MapEntry<String, Set<String>> clip in clips.entries) {
      expect(clip.value, <String>{'translation', 'rotation', 'scale', 'weights', 'pointer'}, reason: clip.key);
    }
  });

  test('sound cues fit inside the clips they belong to', () {
    for (final ZettiMode mode in ZettiMode.values) {
      final cues = Zetti3dView.hitsFor(mode);
      if (cues == null) continue;
      expect(cues.hits.every((Duration hit) => hit < cues.period), isTrue);
    }
  });

  test('both welcome clips play and their lines are bundled in both languages', () {
    for (final String line in <String>['zetti_welcome', 'zetti_welcome_choice']) {
      for (final String language in <String>['ru', 'en']) {
        expect(File('assets/audio/${line}_$language.wav').existsSync(), isTrue);
      }
    }
    for (final ZettiAnimation clip in <ZettiAnimation>[ZettiAnimation.welcome, ZettiAnimation.welcomeChoice]) {
      expect(zetti.play(clip), isTrue);
      run(0.5);
      expect(zetti.current, clip);
      run(1.5);
      expect(zetti.current, ZettiAnimation.idle);
    }
  });
}
