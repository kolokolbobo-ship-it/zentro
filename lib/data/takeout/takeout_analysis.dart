import 'dart:math' as math;

import 'takeout_models.dart';
import 'topic_classifier.dart';

/// Strongest weight an imported interest can have: about three liked videos,
/// so watching inside Zentro overtakes it naturally.
const double kMaxImportedWeight = 6;

/// Turns raw records into interests. The scores only order things relative to
/// each other; [TakeoutConfidence] says how much there was to go on, and a
/// thin history gets proportionally less influence on the feed.
TakeoutAnalysis analyzeTakeout(TakeoutData data, {required DateTime now}) {
  const double halfLifeDays = 120;
  double decay(DateTime? at) {
    if (at == null) return 0.25;
    final double days = now.difference(at).inHours / 24;
    return days <= 0 ? 1 : math.pow(0.5, days / halfLifeDays).toDouble();
  }

  final Map<String, double> channelRaw = <String, double>{};
  final Map<String, int> channelSignals = <String, int>{};
  final Map<String, String> channelTitles = <String, String>{...data.subscriptions};
  final Map<String, double> topicRaw = <String, double>{};
  final Map<String, int> topicSignals = <String, int>{};
  int withChannel = 0;
  int classified = 0;
  int shorts = 0;
  int music = 0;
  DateTime? first;
  DateTime? last;

  void addTo(Map<String, double> raw, Map<String, int> signals, String key, double weight) {
    raw[key] = (raw[key] ?? 0) + weight;
    signals[key] = (signals[key] ?? 0) + 1;
  }

  for (final TakeoutVideo video in data.videos.values) {
    // Rewatching matters, but a looped song must not outweigh everything.
    final double weight = decay(video.lastWatched) * (1 + 0.3 * (math.min(video.count, 5) - 1));
    if (video.isMusic) {
      music++;
    } else if (video.isShort) {
      shorts++;
    }
    final DateTime? at = video.lastWatched;
    if (at != null) {
      if (first == null || at.isBefore(first)) first = at;
      if (last == null || at.isAfter(last)) last = at;
    }
    if (video.channelId.isNotEmpty) {
      withChannel++;
      addTo(channelRaw, channelSignals, video.channelId, weight);
      if (video.channelTitle.isNotEmpty) channelTitles[video.channelId] = video.channelTitle;
    }
    final String? topic = video.isMusic
        ? 'music'
        : TopicClassifier.classify('${video.title} ${video.channelTitle}');
    if (topic != null) {
      classified++;
      addTo(topicRaw, topicSignals, topic, weight);
    }
  }
  for (final String id in data.subscriptions.keys) {
    addTo(channelRaw, channelSignals, id, 1.5);
  }
  for (final TakeoutSearch search in data.searches.values) {
    final String? topic = TopicClassifier.classify(search.query);
    if (topic != null) {
      addTo(topicRaw, topicSignals, topic, decay(search.lastUsed) * math.min(search.count, 3));
    }
  }

  final int evidence = withChannel + data.subscriptions.length * 3;
  final TakeoutConfidence confidence = evidence == 0 && topicSignals.isEmpty
      ? TakeoutConfidence.none
      : evidence < 50
      ? TakeoutConfidence.low
      : evidence < 500
      ? TakeoutConfidence.medium
      : TakeoutConfidence.good;
  // What someone watched years ago says less about today.
  final double freshness = last == null ? 1 : math.max(0.3, math.pow(0.5, now.difference(last).inDays / 365).toDouble());
  final double trust = freshness * switch (confidence) {
    TakeoutConfidence.none => 0,
    TakeoutConfidence.low => 0.4,
    TakeoutConfidence.medium => 0.75,
    TakeoutConfidence.good => 1,
  };

  List<TakeoutInterest> rank(
    Map<String, double> raw,
    Map<String, int> signals, {
    required bool Function(String key) keep,
    required String Function(String key) title,
    required int limit,
  }) {
    final List<MapEntry<String, double>> entries =
        raw.entries.where((MapEntry<String, double> e) => keep(e.key)).toList()
          ..sort((MapEntry<String, double> a, MapEntry<String, double> b) => b.value.compareTo(a.value));
    if (entries.isEmpty) return const <TakeoutInterest>[];
    final double top = math.log(1 + entries.first.value);
    return <TakeoutInterest>[
      for (final MapEntry<String, double> e in entries.take(limit))
        TakeoutInterest(
          key: e.key,
          title: title(e.key),
          weight: top <= 0 ? 0 : kMaxImportedWeight * trust * math.log(1 + e.value) / top,
          signals: signals[e.key]!,
        ),
    ];
  }

  // One accidental view is not an interest; subscribing is.
  bool meaningful(String id) => channelSignals[id]! >= 2 || data.subscriptions.containsKey(id);
  final bool anyMeaningful = channelRaw.keys.any(meaningful);

  return TakeoutAnalysis(
    confidence: confidence,
    channels: rank(
      channelRaw,
      channelSignals,
      keep: (String id) => !anyMeaningful || meaningful(id),
      title: (String id) => channelTitles[id] ?? '',
      limit: 60,
    ),
    topics: rank(
      topicRaw,
      topicSignals,
      keep: (String id) => topicSignals[id]! >= 3,
      title: (String id) => id,
      limit: 8,
    ),
    classifiedVideos: classified,
    videosWithChannel: withChannel,
    regularVideos: data.videos.length - shorts - music,
    shorts: shorts,
    music: music,
    firstWatched: first,
    lastWatched: last,
  );
}
