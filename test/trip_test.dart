import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/data/trip/trip.dart';
import 'package:zentro/data/youtube/models.dart';

TripItem item(String id, int seconds, {double rate = 1, double liking = 1}) => TripItem(
  video: Video(id: id, title: id, channelId: 'c', channelTitle: 'c', duration: Duration(seconds: seconds)),
  source: TripSource.recommended,
  rate: rate,
  liking: liking,
);

void main() {
  test('hits the time within a minute for every length of trip', () {
    final math.Random dice = math.Random(7);
    final TripPool pool = TripPool(<TripItem>[for (int i = 0; i < 120; i++) item('$i', 70 + dice.nextInt(1500), rate: <double>[1, 1.25, 1.5, 2][i % 4])]);
    for (final int minutes in <int>[5, 10, 20, 45, 60, 120, 180]) {
      final Duration wanted = Duration(minutes: minutes);
      for (int again = 0; again < 5; again++) {
        final List<TripItem> trip = pool.pick(wanted, random: math.Random(again));
        expect(tripFits(trip, wanted), isTrue, reason: '$minutes: ${tripTime(trip)}');
        expect(trip.map((TripItem i) => i.video.id).toSet(), hasLength(trip.length));
      }
    }
  });

  test('counts with the speed of watching', () {
    final TripPool pool = TripPool(<TripItem>[item('a', 1200, rate: 2), item('b', 1200)]);
    expect(pool.pick(const Duration(minutes: 10)).single.video.id, 'a');
    expect(pool.pick(const Duration(minutes: 20)).single.video.id, 'b');
    expect(pool.pick(const Duration(minutes: 30)), hasLength(2));
  });

  test('prefers what is liked', () {
    final TripPool pool = TripPool(<TripItem>[
      for (int i = 0; i < 20; i++) item('dull$i', 600, liking: 0.5),
      item('mine', 600, liking: 1.5),
    ]);
    for (int i = 0; i < 10; i++) {
      expect(pool.pick(const Duration(minutes: 20), random: math.Random(i)).map((TripItem t) => t.video.id), contains('mine'));
    }
  });

  test('takes what there is when it is too little, and nothing from nothing', () {
    final TripPool pool = TripPool(<TripItem>[item('a', 300), item('b', 240), item('long', 9000)]);
    final List<TripItem> trip = pool.pick(const Duration(minutes: 60));
    expect(trip, hasLength(2));
    expect(tripFits(trip, const Duration(minutes: 60)), isFalse);
    expect(const TripPool(<TripItem>[]).pick(const Duration(minutes: 20)), isEmpty);
  });

  test('another video keeps the time, and says when there is none', () {
    const Duration wanted = Duration(minutes: 20);
    final TripPool pool = TripPool(<TripItem>[item('a', 600), item('b', 600), item('c', 640), item('d', 560), item('e', 60)]);
    final List<TripItem> trip = <TripItem>[pool.items[0], pool.items[1]];
    final TripItem first = pool.replace(trip, trip.first, wanted)!;
    expect(first.video.id, anyOf('c', 'd'));
    final List<TripItem> next = <TripItem>[first, trip[1]];
    expect(tripFits(next, wanted), isTrue);
    final TripItem second = pool.replace(next, first, wanted, turned: <String>{'a', first.video.id})!;
    expect(<String>{'a', first.video.id}, isNot(contains(second.video.id)), reason: 'not back and forth');
    expect(TripPool(trip).replace(trip, trip.first, wanted), isNull);
  });
}
