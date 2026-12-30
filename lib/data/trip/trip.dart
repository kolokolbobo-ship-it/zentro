import 'dart:math' as math;

import '../local/daos/speed_dao.dart';
import '../recommendations/feed_builder.dart';
import '../repositories/catalog_repository.dart';
import '../repositories/library_repository.dart';
import '../settings/app_settings.dart';
import '../youtube/models.dart';

/// Where a video of the trip came from.
enum TripSource { collection, subscription, recommended }

class TripItem {
  const TripItem({required this.video, required this.source, required this.rate, this.liking = 1});

  final Video video;
  final TripSource source;

  /// The speed at which this channel is watched.
  final double rate;

  /// How gladly it is taken.
  final double liking;

  /// How long it really takes to watch.
  Duration get time => video.duration * (1 / rate);
}

/// How far a trip may be from the time that was asked for.
const Duration tripTolerance = Duration(minutes: 1);

/// Every video that could come along.
class TripPool {
  const TripPool(this.items);

  final List<TripItem> items;

  /// The best set that takes [wanted], give or take [tripTolerance]. When there
  /// is none, the longest one that is shorter.
  List<TripItem> pick(Duration wanted, {math.Random? random}) {
    final math.Random dice = random ?? math.Random();
    final int most = (wanted + tripTolerance).inSeconds;
    // Every video may be up to a second shorter than it is counted.
    final int least = math.max(1, (wanted - tripTolerance).inSeconds + 20);
    final List<TripItem> candidates = <TripItem>[
      for (final TripItem i in items)
        if (_seconds(i) > 0 && _seconds(i) <= most) i,
    ]..shuffle(dice);
    if (candidates.isEmpty) return const <TripItem>[];

    // For every length in seconds the best set of exactly that length. What
    // counts is the time spent on good videos, so that many short ones are not
    // better than one long one.
    final List<double> worth = List<double>.filled(most + 1, -1)..[0] = 0;
    final List<List<bool>> taken = <List<bool>>[];
    for (final TripItem item in candidates) {
      final int length = _seconds(item);
      final double value = item.liking * (0.75 + dice.nextDouble() / 2) * length;
      final List<bool> row = List<bool>.filled(most + 1, false);
      for (int t = most; t >= length; t--) {
        final double before = worth[t - length];
        if (before >= 0 && before + value > worth[t]) {
          worth[t] = before + value;
          row[t] = true;
        }
      }
      taken.add(row);
    }
    int? best;
    for (int t = least; t <= most; t++) {
      if (worth[t] >= 0 && (best == null || worth[t] > worth[best])) best = t;
    }
    for (int t = least - 1; best == null && t > 0; t--) {
      if (worth[t] >= 0) best = t;
    }
    if (best == null) return const <TripItem>[];
    final List<TripItem> result = <TripItem>[];
    for (int i = candidates.length - 1, t = best; i >= 0; i--) {
      if (!taken[i][t]) continue;
      result.add(candidates[i]);
      t -= _seconds(candidates[i]);
    }
    return result;
  }

  /// Another video in the place of [old], so that the whole still takes
  /// [wanted]. Null when nothing else fits. [turned] were there before.
  TripItem? replace(List<TripItem> trip, TripItem old, Duration wanted, {Set<String> turned = const <String>{}}) {
    final Set<String> used = <String>{for (final TripItem i in trip) i.video.id};
    final Duration rest = tripTime(trip) - old.time;
    // A trip that never was long enough may also stay short.
    final Duration least = tripTime(trip) < wanted - tripTolerance ? tripTime(trip) : wanted - tripTolerance;
    TripItem? best;
    for (final bool again in <bool>[false, true]) {
      for (final TripItem i in items) {
        if (used.contains(i.video.id) || turned.contains(i.video.id) != again) continue;
        final Duration total = rest + i.time;
        if (total < least || total > wanted + tripTolerance) continue;
        if (best == null || i.liking > best.liking) best = i;
      }
      if (best != null) return best;
    }
    return null;
  }

  /// Never less than it is, so that a sum of them is not too long.
  static int _seconds(TripItem item) => (item.time.inMilliseconds / 1000).ceil();
}

Duration tripTime(Iterable<TripItem> trip) =>
    trip.fold(Duration.zero, (Duration sum, TripItem i) => sum + i.time);

bool tripFits(Iterable<TripItem> trip, Duration wanted) => (tripTime(trip) - wanted).abs() <= tripTolerance;

/// Gathers what may come along: the collections, new videos of the
/// subscriptions and recommendations. Watched videos stay at home.
Future<TripPool> gatherTrip({
  required CatalogRepository catalog,
  required LibraryRepository library,
  required SpeedDao speeds,
  required AppSettings settings,
}) async {
  final Set<String> hidden = <String>{...await library.watchedVideoIds(), ...await library.dismissedVideoIds()};
  final Set<String> blocked = await library.blockedCategoryIds();
  Object? failure;
  Future<List<Video>> load(Future<List<Video>> source) async {
    try {
      return await source.timeout(const Duration(seconds: 8));
    } catch (error) {
      failure ??= error;
      return const <Video>[];
    }
  }

  final List<Video> kept = <Video>[
    for (final LocalPlaylist p in await library.playlists()) ...await library.playlistItems(p.id),
  ];
  final List<Channel> channels = await library.subscriptions()..shuffle();
  final (List<List<Video>> fresh, List<Video> personal, List<Video> popular) = await (
    Future.wait(<Future<List<Video>>>[for (final Channel c in channels.take(12)) load(catalog.recentUploads(c.id))]),
    load(
      buildPersonalizedFeed(
        catalog: catalog,
        library: library,
        settings: settings,
        region: settings.regionCode,
        limit: 40,
      ).then((List<Video>? feed) => feed ?? const <Video>[]),
    ),
    load(catalog.popular(regionCode: settings.regionCode).then((Page<Video> p) => p.items)),
  ).wait;

  final Map<String, TripItem> found = <String, TripItem>{};
  final Map<String, double> rates = <String, double>{};
  Future<void> take(Iterable<Video> videos, TripSource source, double liking) async {
    for (final Video v in videos) {
      if (found.containsKey(v.id) || hidden.contains(v.id) || blocked.contains(v.categoryId)) continue;
      // Without a length nobody knows whether it fits.
      if (v.isLive || v.isUpcoming || v.duration < const Duration(minutes: 1)) continue;
      final double rate = rates[v.channelId] ??= await speeds.of(v.channelId) ?? settings.defaultSpeed;
      found[v.id] = TripItem(video: v, source: source, rate: rate, liking: liking);
    }
  }

  await take(kept, TripSource.collection, 1.5);
  await take(fresh.expand((List<Video> v) => v), TripSource.subscription, 1.25);
  await take(personal, TripSource.recommended, 1.1);
  await take(popular, TripSource.recommended, 0.8);
  if (found.isEmpty && failure != null) throw failure!;
  // More would only take time: a trip needs a handful.
  return TripPool(found.values.take(160).toList());
}
