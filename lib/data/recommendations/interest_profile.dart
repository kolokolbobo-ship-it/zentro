import 'dart:math' as math;

import '../youtube/models.dart';

/// Interest scores derived exclusively from on-device activity: watch
/// history (completion, rewatches, skips) and local likes. Nothing is read
/// from outside Zentro, and nothing is invented when metadata is missing —
/// videos without a category only ever contribute to their channel score.
class InterestProfile {
  const InterestProfile({
    required this.categoryScores,
    required this.channelScores,
  });

  /// categoryId -> weighted score (can be negative for skipped categories).
  final Map<String, double> categoryScores;

  /// channelId -> weighted score.
  final Map<String, double> channelScores;

  bool get hasSignals =>
      categoryScores.values.any((double s) => s > 0) ||
      channelScores.values.any((double s) => s > 0);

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

double _decay(DateTime at, DateTime now) {
  final double ageDays = now.difference(at).inMicroseconds / Duration.microsecondsPerDay;
  if (ageDays <= 0) return 1;
  return math.pow(0.5, ageDays / _halfLife.inDays).toDouble();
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
  int resetAtMs = 0,
}) {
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

  return InterestProfile(categoryScores: categories, channelScores: channels);
}
