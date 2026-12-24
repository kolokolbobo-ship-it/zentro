import 'dart:async';

import '../repositories/catalog_repository.dart';
import '../repositories/library_repository.dart';
import '../settings/app_settings.dart';
import 'topic_classifier.dart';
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
/// videos (e.g. the one currently playing on the watch page). [fromYouTube]
/// are the recommendations brought over from the person's YouTube, best first.
Future<List<Video>?> buildPersonalizedFeed({
  required CatalogRepository catalog,
  required LibraryRepository library,
  required AppSettings settings,
  required String region,
  Set<String> excludeIds = const <String>{},
  int limit = 24,
  List<Video> fromYouTube = const <Video>[],
}) async {
  if (!settings.personalization) return null;
  List<Video> youtube = const <Video>[];
  if (fromYouTube.isNotEmpty) {
    final Set<String> skip = <String>{
      ...await library.watchedVideoIds(),
      ...await library.dismissedVideoIds(),
      ...excludeIds,
    };
    final Set<String> blocked = await library.blockedCategoryIds();
    youtube = <Video>[
      for (final Video v in fromYouTube)
        if (!skip.contains(v.id) &&
            !v.isShort &&
            !blocked.contains(v.categoryId ?? TopicClassifier.classify(v.title)))
          v,
    ];
  }
  List<Video>? own;
  try {
    own = await _ownFeed(catalog, library, settings, region, excludeIds, limit);
  } catch (_) {
    // The catalog being away is no reason to hide what is already here.
    if (youtube.isEmpty) rethrow;
  }
  return youtube.isEmpty ? own : blendFeeds(youtube, own ?? const <Video>[]);
}

/// Two recommendations of YouTube, then one of Zentro's own, so that the feed
/// still learns from what is watched here.
List<Video> blendFeeds(List<Video> youtube, List<Video> own) {
  final Map<String, Video> feed = <String, Video>{};
  final Iterator<Video> mine = own.iterator;
  for (final (int i, Video v) in youtube.indexed) {
    feed.putIfAbsent(v.id, () => v);
    if (i.isOdd && mine.moveNext()) feed.putIfAbsent(mine.current.id, () => mine.current);
  }
  while (mine.moveNext()) {
    feed.putIfAbsent(mine.current.id, () => mine.current);
  }
  return feed.values.toList();
}

Future<List<Video>?> _ownFeed(
  CatalogRepository catalog,
  LibraryRepository library,
  AppSettings settings,
  String region,
  Set<String> excludeIds,
  int limit,
) async {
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
