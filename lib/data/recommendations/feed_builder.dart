import '../../data/recommendations/interest_profile.dart';
import '../../data/recommendations/recommendation_engine.dart';
import '../../data/repositories/catalog_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/settings/app_settings.dart';
import '../../data/youtube/models.dart';

/// Builds the personalized feed from on-device history + likes.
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
  final List<HistoryEntry> history = await library.history(limit: 300);
  final InterestProfile profile = computeInterestProfile(
    history: history,
    likes: await library.likedWithTimes(),
    now: DateTime.now(),
    resetAtMs: settings.recommendationResetAtMs,
  );
  if (!profile.hasSignals) return null;

  final Page<Video> trending = await catalog.popular(regionCode: region);
  final Map<String, List<Video>> pools = <String, List<Video>>{};
  // Legacy Data API numeric category ids in old history rows are not valid
  // topics/genres for the new source; skip pure-numeric keys.
  final List<String> poolCategories = profile
      .topCategories(count: 6)
      .where((String id) => !RegExp(r'^\d+$').hasMatch(id))
      .take(3)
      .toList();
  for (final String categoryId in poolCategories) {
    try {
      pools[categoryId] = (await catalog.popular(regionCode: region, categoryId: categoryId)).items;
    } catch (_) {
      pools[categoryId] = const <Video>[];
    }
  }

  final Set<String> watched = <String>{
    ...history.map((HistoryEntry e) => e.video.id),
    ...excludeIds,
  };
  final List<Video> ranked = RecommendationEngine.rankFeed(
    trending: trending.items,
    byCategory: pools,
    profile: profile,
    watchedIds: watched,
    blockedCategoryIds: await library.blockedCategoryIds(),
    dismissedIds: await library.dismissedVideoIds(),
    personalizationOn: true,
    limit: limit,
  );
  return ranked.isEmpty ? null : ranked;
}
