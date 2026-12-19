import 'dart:math' as math;

import '../youtube/models.dart';
import 'interest_profile.dart';

/// Pure ranking logic for the personalized home feed.
///
/// Design constraints (see README "Recommendations"):
/// - never recommend watched, dismissed, or blocked-category videos;
/// - personalize by category weight, but always mix in trending so the feed
///   is not a closed bubble (roughly every third slot is exploration);
/// - cap how many videos by the same channel appear on the first pass;
/// - when personalization is off or there are no signals, the feed is the
///   plain trending pool (still capped-then-filled so it stays complete).
abstract final class RecommendationEngine {
  /// Builds a ranked feed of at most [limit] videos. [byChannel] holds recent
  /// uploads of favourite channels, keyed by channel id.
  static List<Video> rankFeed({
    required List<Video> trending,
    required Map<String, List<Video>> byCategory,
    required InterestProfile profile,
    required Set<String> watchedIds,
    required Set<String> blockedCategoryIds,
    required Set<String> dismissedIds,
    required bool personalizationOn,
    Map<String, List<Video>> byChannel = const <String, List<Video>>{},
    int limit = 24,
  }) {
    bool excluded(Video video) {
      if (watchedIds.contains(video.id) || dismissedIds.contains(video.id)) return true;
      final String? categoryId = video.categoryId;
      return categoryId != null && blockedCategoryIds.contains(categoryId);
    }

    final List<Video> result = <Video>[];
    final Set<String> seen = <String>{};
    final Map<String, int> channelCounts = <String, int>{};

    bool channelOk(Video video) => (channelCounts[video.channelId] ?? 0) < 2;

    void emit(Video video) {
      seen.add(video.id);
      channelCounts[video.channelId] = (channelCounts[video.channelId] ?? 0) + 1;
      result.add(video);
    }

    /// First pass: respects the per-channel diversity cap.
    void takeCapped(List<Video> pool, int maxItems) {
      int emitted = 0;
      for (final Video video in pool) {
        if (result.length >= limit || emitted >= maxItems) return;
        if (seen.contains(video.id) || excluded(video) || !channelOk(video)) continue;
        emit(video);
        emitted++;
      }
    }

    /// Second pass: fills remaining slots ignoring the cap (hard
    /// exclusions still apply).
    void fillRelaxed(List<Video> pool) {
      for (final Video video in pool) {
        if (result.length >= limit) return;
        if (seen.contains(video.id) || excluded(video)) continue;
        emit(video);
      }
    }

    if (!personalizationOn || !profile.hasSignals) {
      takeCapped(trending, limit);
      fillRelaxed(trending);
      return result;
    }

    final List<String> top = profile.topCategories(count: 4);
    if (top.isEmpty && byChannel.values.every((List<Video> pool) => pool.isEmpty)) {
      // Signals exist only at channel level (no category metadata): still
      // personalize channel ordering inside the trending pool.
      final List<MapEntry<String, double>> channels = profile.channelScores.entries
          .where((MapEntry<String, double> e) => e.value > 0)
          .toList()
        ..sort((MapEntry<String, double> a, MapEntry<String, double> b) =>
            b.value.compareTo(a.value));
      final Set<String> hotChannels = channels
          .take(5)
          .map((MapEntry<String, double> e) => e.key)
          .toSet();
      final List<Video> sorted = <Video>[...trending]
        ..sort((Video a, Video b) {
          final bool aHot = hotChannels.contains(a.channelId);
          final bool bHot = hotChannels.contains(b.channelId);
          if (aHot != bHot) return aHot ? -1 : 1;
          return 0;
        });
      takeCapped(sorted, limit);
      fillRelaxed(sorted);
      return result;
    }

    // Topics first, then favourite channels. Each pool gets slots in
    // proportion to sqrt(score), so one loved interest cannot take the whole
    // feed.
    final List<({List<Video> videos, double weight})> sources =
        <({List<Video> videos, double weight})>[
          for (final String id in top)
            (
              videos: byCategory[id] ?? const <Video>[],
              weight: math.sqrt(math.max(0, profile.categoryScores[id] ?? 0)),
            ),
          for (final MapEntry<String, List<Video>> entry in byChannel.entries)
            (
              videos: entry.value,
              weight: math.sqrt(math.max(0, profile.channelScores[entry.key] ?? 0)),
            ),
        ];
    final double totalWeight = sources.fold<double>(
      0,
      (double sum, ({List<Video> videos, double weight}) source) => sum + source.weight,
    );
    final int personalizedSlots = (limit * 0.65).round();
    final List<int> slots = <int>[
      for (final ({List<Video> videos, double weight}) source in sources)
        math.max(
          2,
          totalWeight <= 0 ? 0 : (personalizedSlots * source.weight / totalWeight).round(),
        ),
    ];

    final List<List<Video>> pools = <List<Video>>[
      for (final ({List<Video> videos, double weight}) source in sources) source.videos,
    ];
    final List<int> poolIndex = List<int>.filled(pools.length, 0);
    int trendingIndex = 0;
    int picks = 0;

    void emitCounted(Video video) {
      emit(video);
      picks++;
    }

    // Round-robin across the pools, with a trending/exploration pick
    // after every second personalized pick.
    while (result.length < limit) {
      bool progressed = false;
      if (picks % 3 != 2) {
        for (int p = 0; p < pools.length && result.length < limit; p++) {
          if (slots[p] <= 0) continue;
          final List<Video> pool = pools[p];
          while (poolIndex[p] < pool.length) {
            final Video candidate = pool[poolIndex[p]++];
            if (seen.contains(candidate.id) || excluded(candidate) || !channelOk(candidate)) {
              continue;
            }
            slots[p]--;
            emitCounted(candidate);
            progressed = true;
            break;
          }
          if (picks % 3 == 2) break;
        }
      }
      while (result.length < limit && trendingIndex < trending.length) {
        final Video candidate = trending[trendingIndex++];
        if (seen.contains(candidate.id) || excluded(candidate) || !channelOk(candidate)) {
          continue;
        }
        emitCounted(candidate);
        progressed = true;
        break;
      }
      if (!progressed) break;
    }

    if (result.length < limit) {
      fillRelaxed(trending);
      for (final List<Video> pool in pools) {
        if (result.length >= limit) break;
        fillRelaxed(pool);
      }
    }
    return result;
  }
}
