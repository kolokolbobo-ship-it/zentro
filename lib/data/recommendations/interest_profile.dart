import 'dart:math' as math;

import '../youtube/models.dart';

enum InterestKind { channel, topic }

/// One interest imported by the user (YouTube archive or Zentro Code), as
/// opposed to learned from watching on this device.
class InterestSeed {
  const InterestSeed({
    required this.source,
    required this.kind,
    required this.key,
    required this.title,
    required this.weight,
    required this.signals,
    required this.createdAt,
  });

  static const String sourceYouTube = 'youtube';
  static const String sourceZentro = 'zentro';

  /// Answers given in the overview: more of this, or, below zero, less.
  static const String sourceOverview = 'overview';

  final String source;
  final InterestKind kind;

  /// Channel id or topic id.
  final String key;
  final String title;
  final double weight;

  /// How many records support this interest.
  final int signals;
  final DateTime createdAt;

  Map<String, Object?> toDb() => <String, Object?>{
    'source': source,
    'kind': kind.name,
    'key': key,
    'title': title,
    'weight': weight,
    'signals': signals,
    'created_at': createdAt.millisecondsSinceEpoch,
  };

  factory InterestSeed.fromDb(Map<String, Object?> row) => InterestSeed(
    source: (row['source'] as String?) ?? '',
    kind: row['kind'] == InterestKind.topic.name ? InterestKind.topic : InterestKind.channel,
    key: (row['key'] as String?) ?? '',
    title: (row['title'] as String?) ?? '',
    weight: (row['weight'] as num?)?.toDouble() ?? 0,
    signals: (row['signals'] as num?)?.toInt() ?? 0,
    createdAt: DateTime.fromMillisecondsSinceEpoch((row['created_at'] as num?)?.toInt() ?? 0),
  );
}

/// Interest scores derived from on-device activity — watch history
/// (completion, rewatches, skips) and local likes — plus interests the user
/// imported themselves. Nothing is invented when metadata is missing: videos
/// without a category only ever contribute to their channel score.
class InterestProfile {
  const InterestProfile({
    required this.categoryScores,
    required this.channelScores,
    this.channelTitles = const <String, String>{},
  });

  /// channelId -> name, where one is known.
  final Map<String, String> channelTitles;

  /// categoryId -> weighted score (can be negative for skipped categories).
  final Map<String, double> categoryScores;

  /// channelId -> weighted score.
  final Map<String, double> channelScores;

  bool get hasSignals =>
      categoryScores.values.any((double s) => s > 0) ||
      channelScores.values.any((double s) => s > 0);

  /// Channels with a positive score, best first.
  List<String> topChannels({int count = 5}) {
    final List<MapEntry<String, double>> entries =
        channelScores.entries.where((MapEntry<String, double> e) => e.value > 0).toList()
          ..sort((MapEntry<String, double> a, MapEntry<String, double> b) => b.value.compareTo(a.value));
    return entries.take(count).map((MapEntry<String, double> e) => e.key).toList(growable: false);
  }

  /// Categories with a positive score, best first. Pure-numeric ids are
  /// legacy Data API category ids from before the source switch and are
  /// ignored (they have no meaning for the current providers).
  List<String> topCategories({int count = 5}) {
    final List<MapEntry<String, double>> entries = categoryScores.entries
        .where(
          (MapEntry<String, double> e) =>
              e.value > 0 && !RegExp(r'^\d+$').hasMatch(e.key),
        )
        .toList()
      ..sort((MapEntry<String, double> a, MapEntry<String, double> b) =>
          b.value.compareTo(a.value));
    return entries.take(count).map((MapEntry<String, double> e) => e.key).toList(growable: false);
  }
}

/// Half-life for signal decay: a signal from 30 days ago weighs half.
const Duration _halfLife = Duration(days: 30);

/// Imported interests fade more slowly than single views: they summarise
/// months of activity, but must still give way to what is watched here.
const Duration _seedHalfLife = Duration(days: 90);

double _decay(DateTime at, DateTime now, [Duration halfLife = _halfLife]) {
  final double ageDays = now.difference(at).inMicroseconds / Duration.microsecondsPerDay;
  if (ageDays <= 0) return 1;
  return math.pow(0.5, ageDays / halfLife.inDays).toDouble();
}

double _completionWeight(double progress, Duration duration) {
  if (progress >= 0.9) return 2.0;
  if (progress >= 0.5) return 1.0;
  if (progress >= 0.2) return 0.35;
  // Opened and left almost immediately: a (weak) skip signal, but only for
  // videos long enough that "almost immediately" is meaningful.
  if (duration >= const Duration(seconds: 30)) return -0.25;
  return 0;
}

/// Builds the profile from history + likes. Signals at or before
/// [resetAtMs] (epoch ms, 0 = never reset) are ignored.
InterestProfile computeInterestProfile({
  required List<HistoryEntry> history,
  required List<(Video, DateTime)> likes,
  required DateTime now,
  List<InterestSeed> seeds = const <InterestSeed>[],
  int resetAtMs = 0,
}) {
  final Map<String, String> channelTitles = <String, String>{};
  final Map<String, double> categories = <String, double>{};
  final Map<String, double> channels = <String, double>{};

  void add(Video video, double weight) {
    if (weight == 0) return;
    final String? categoryId = video.categoryId;
    if (categoryId != null && categoryId.isNotEmpty) {
      categories[categoryId] = (categories[categoryId] ?? 0) + weight;
    }
    if (video.channelId.isNotEmpty) {
      channels[video.channelId] = (channels[video.channelId] ?? 0) + weight * 0.6;
      if (video.channelTitle.isNotEmpty) channelTitles[video.channelId] = video.channelTitle;
    }
  }

  for (final HistoryEntry entry in history) {
    if (entry.watchedAt.millisecondsSinceEpoch <= resetAtMs) continue;
    double weight = _completionWeight(entry.progress, entry.duration);
    if (entry.playCount > 1) {
      weight += 0.4 * (math.min(entry.playCount, 5) - 1);
    }
    add(entry.video, weight * _decay(entry.watchedAt, now));
  }

  for (final (Video video, DateTime likedAt) in likes) {
    if (likedAt.millisecondsSinceEpoch <= resetAtMs) continue;
    add(video, 2.5 * _decay(likedAt, now));
  }

  // The same interest can arrive twice: from YouTube and inside a Zentro Code
  // made after that import. It counts once, at its strongest.
  final Map<(InterestKind, String), double> imported = <(InterestKind, String), double>{};
  for (final InterestSeed seed in seeds) {
    if (seed.createdAt.millisecondsSinceEpoch <= resetAtMs || seed.key.isEmpty || seed.weight <= 0) continue;
    final (InterestKind, String) key = (seed.kind, seed.key);
    imported[key] = math.max(imported[key] ?? 0, seed.weight * _decay(seed.createdAt, now, _seedHalfLife));
    if (seed.kind == InterestKind.channel && seed.title.isNotEmpty) {
      channelTitles.putIfAbsent(seed.key, () => seed.title);
    }
  }
  imported.forEach(((InterestKind, String) key, double weight) {
    final Map<String, double> scores = key.$1 == InterestKind.topic ? categories : channels;
    scores[key.$2] = (scores[key.$2] ?? 0) + weight;
  });

  return InterestProfile(
    categoryScores: categories,
    channelScores: channels,
    channelTitles: channelTitles,
  );
}
