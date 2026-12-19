import 'dart:async';

import '../repositories/catalog_repository.dart';
import '../repositories/library_repository.dart';
import '../settings/app_settings.dart';
import '../youtube/models.dart';
import 'interest_profile.dart';
import 'recommendation_engine.dart';

/// The interest profile of this device: watching, likes and imports.
Future<InterestProfile> loadInterestProfile(LibraryRepository library, AppSettings settings) async {
  return computeInterestProfile(
    history: await library.history(limit: 300),
    likes: await library.likedWithTimes(),
    seeds: await library.interestSeeds(),
    now: DateTime.now(),
    resetAtMs: settings.recommendationResetAtMs,
  );
}

/// How long one source of the feed may keep the others waiting.
const Duration _poolTimeout = Duration(seconds: 7);

/// Builds the personalized feed from on-device signals.
///
/// Returns null when personalization is off or there are no signals, so
/// callers can fall back to plain trending. [excludeIds] removes specific
/// videos (e.g. the one currently playing on the watch page).
Future<List<Video>?> buildPersonalizedFeed({
  required CatalogRepository catalog,
  required LibraryRepository library,
  required AppSettings settings,
  required String region,
  Set<String> excludeIds = const <String>{},
  int limit = 24,
}) async {
  if (!settings.personalization) return null;
  final InterestProfile profile = await loadInterestProfile(library, settings);
  if (!profile.hasSignals) return null;

  Future<List<Video>> pool(Future<List<Video>> source) async {
    try {
      return await source.timeout(_poolTimeout);
    } catch (_) {
      // One unavailable topic or channel must not empty the feed.
      return const <Video>[];
    }
  }

  Future<List<Video>> topic(String id) async =>
      (await catalog.popular(regionCode: region, categoryId: id)).items;

  final List<String> topics = profile.topCategories(count: 3);
  final List<String> channels = profile.topChannels(count: 5);
  final Future<List<List<Video>>> topicPools =
      Future.wait(<Future<List<Video>>>[for (final String id in topics) pool(topic(id))]);
  final Future<List<List<Video>>> channelPools = Future.wait(
    <Future<List<Video>>>[for (final String id in channels) pool(catalog.recentUploads(id))],
  );
  final Page<Video> trending = await catalog.popular(regionCode: region);
  final List<List<Video>> byTopic = await topicPools;
  final List<List<Video>> byChannel = await channelPools;

  final List<Video> ranked = RecommendationEngine.rankFeed(
    trending: trending.items,
    byCategory: <String, List<Video>>{
      for (int i = 0; i < topics.length; i++) topics[i]: byTopic[i],
    },
    byChannel: <String, List<Video>>{
      for (int i = 0; i < channels.length; i++)
        if (byChannel[i].isNotEmpty) channels[i]: byChannel[i],
    },
    profile: profile,
    watchedIds: <String>{...await library.watchedVideoIds(), ...excludeIds},
    blockedCategoryIds: await library.blockedCategoryIds(),
    dismissedIds: await library.dismissedVideoIds(),
    personalizationOn: true,
    limit: limit,
  );
  return ranked.isEmpty ? null : ranked;
}
