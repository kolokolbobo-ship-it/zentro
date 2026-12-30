import '../local/daos/interest_dao.dart';
import '../local/daos/library_dao.dart';
import '../local/daos/video_dao.dart';
import '../recommendations/interest_profile.dart';
import '../settings/app_settings.dart';
import '../youtube/models.dart';

/// Local library behavior. History writes are gated by the user's privacy
/// setting here so no feature can accidentally record viewing activity.
class LibraryRepository {
  LibraryRepository({
    required this._library,
    required this._videos,
    required this._interests,
    required this._settings,
    this._onChanged,
  });

  final LibraryDao _library;
  final VideoDao _videos;
  final InterestDao _interests;
  final Future<AppSettings> Function() _settings;

  /// Called after every write, so open lists can refresh.
  final void Function()? _onChanged;

  Future<T> _write<T>(Future<T> write) async {
    final T result = await write;
    _onChanged?.call();
    return result;
  }

  Future<bool> isFavorite(String videoId) => _library.isFavorite(videoId);
  Future<bool> toggleFavorite(Video video) =>
      _write(_library.toggleFavorite(video));
  Future<List<Video>> favorites({int limit = 200, int offset = 0}) =>
      _library.favorites(limit: limit, offset: offset);
  Future<int> favoriteCount() => _library.favoriteCount();

  Future<bool> isLiked(String videoId) => _library.isLiked(videoId);
  Future<bool> toggleLike(Video video) =>
      _write(_library.toggleLike(video));
  Future<List<Video>> likedVideos({int limit = 200, int offset = 0}) =>
      _library.likedVideos(limit: limit, offset: offset);
  Future<Set<String>> likedVideoIds() => _library.likedVideoIds();
  Future<List<(Video, DateTime)>> likedWithTimes({int limit = 500}) =>
      _library.likedWithTimes(limit: limit);
  Future<int> likeCount() => _library.likeCount();

  Future<void> blockCategory(String categoryId, String title) =>
      _write(_library.blockCategory(categoryId, title));
  Future<void> unblockCategory(String categoryId) =>
      _write(_library.unblockCategory(categoryId));
  Future<Set<String>> blockedCategoryIds() => _library.blockedCategoryIds();
  Future<List<({String id, String title})>> blockedCategories() =>
      _library.blockedCategories();
  Future<void> dismissVideo(String videoId) =>
      _write(_library.dismissVideo(videoId));
  Future<void> undismissVideo(String videoId) =>
      _write(_library.undismissVideo(videoId));
  Future<Set<String>> dismissedVideoIds() => _library.dismissedVideoIds();
  Future<void> clearDismissed() =>
      _write(_library.clearDismissed());
  Future<int> dismissedCount() => _library.dismissedCount();
  Future<void> clearRecommendationControls() =>
      _write(_library.clearRecommendationControls().then((_) => _interests.clearAnswers()));

  /// "More like this" or "not interested" about a video of the overview.
  /// Returns what takes the answer back.
  Future<Future<void> Function()> answerOverview(Video video, String? topic, {required bool more}) async {
    final double change = more ? 1 : -1;
    final double? ofTopic = topic == null ? null : await _interests.answer(InterestKind.topic, topic, '', change);
    final double? ofChannel = video.channelId.isEmpty
        ? null
        : await _interests.answer(InterestKind.channel, video.channelId, video.channelTitle, change);
    if (!more) await _library.dismissVideo(video.id);
    return () async {
      if (ofTopic != null) await _interests.setAnswer(InterestKind.topic, topic!, '', ofTopic);
      if (ofChannel != null) {
        await _interests.setAnswer(InterestKind.channel, video.channelId, video.channelTitle, ofChannel);
      }
      if (!more) await _library.undismissVideo(video.id);
    };
  }

  Future<bool> isSubscribed(String channelId) => _library.isSubscribed(channelId);
  Future<void> subscribe(Channel channel) =>
      _write(_library.subscribe(channel));
  Future<void> unsubscribe(String channelId) =>
      _write(_library.unsubscribe(channelId));
  Future<List<Channel>> subscriptions() => _library.subscriptions();
  Future<int> subscriptionCount() => _library.subscriptionCount();

  Future<LocalPlaylist?> playlist(String id) => _library.playlist(id);
  Future<List<LocalPlaylist>> playlists() => _library.playlists();
  Future<LocalPlaylist> createPlaylist({required String name, String description = ''}) =>
      _write(_library.createPlaylist(name: name, description: description));
  Future<void> updatePlaylist(String id, {String? name, String? description}) =>
      _write(_library.updatePlaylist(id, name: name, description: description));
  Future<void> deletePlaylist(String id) =>
      _write(_library.deletePlaylist(id));
  Future<bool> addToPlaylist(String playlistId, Video video) =>
      _write(_library.addToPlaylist(playlistId, video));
  /// Puts every group of videos into its collection, which is made when [id] is
  /// null. Call the result to take it all back.
  Future<Future<void> Function()> fillCollections(List<({String? id, String name, List<Video> videos})> groups) async {
    final List<String> made = <String>[];
    final List<(String, List<String>)> added = <(String, List<String>)>[];
    Future<void> fill() async {
      for (final ({String? id, String name, List<Video> videos}) group in groups) {
        String? id = group.id;
        if (id == null) made.add(id = (await _library.createPlaylist(name: group.name)).id);
        added.add((id, await _library.addAllToPlaylist(id, group.videos)));
      }
    }

    Future<void> undo() async {
      for (final (String id, List<String> videos) in added) {
        for (final String video in videos) {
          await _library.removeFromPlaylist(id, video);
        }
      }
      for (final String id in made) {
        // Unless something else was put into it since.
        if ((await _library.playlistItems(id)).isEmpty) await _library.deletePlaylist(id);
      }
    }

    await _write(fill());
    return () => _write(undo());
  }

  Future<void> removeFromPlaylist(String playlistId, String videoId) =>
      _write(_library.removeFromPlaylist(playlistId, videoId));
  Future<void> clearPlaylist(String playlistId) =>
      _write(_library.clearPlaylist(playlistId));
  Future<List<Video>> playlistItems(String playlistId) => _library.playlistItems(playlistId);
  Future<void> reorderPlaylist(String playlistId, List<String> orderedVideoIds) =>
      _write(_library.reorderPlaylist(playlistId, orderedVideoIds));
  Future<bool> isInPlaylist(String playlistId, String videoId) =>
      _library.isInPlaylist(playlistId, videoId);
  Future<void> addToWatchLater(Video video) =>
      _write(_library.addToWatchLater(video));

  Future<void> recordWatchStart(Video video, {Duration position = Duration.zero}) async {
    final AppSettings current = await _settings();
    if (!current.recordHistory) return;
    await _write(_videos.recordWatchStart(video, position: position));
  }

  /// [notify] is for the last save of a viewing; the periodic ones stay quiet.
  Future<void> updateProgress(
    String videoId,
    Duration position,
    Duration duration, {
    bool notify = false,
  }) async {
    final AppSettings current = await _settings();
    if (!current.recordHistory) return;
    await _videos.updateProgress(videoId, position, duration);
    if (notify) _onChanged?.call();
  }

  Future<Duration?> resumePosition(String videoId) async {
    final AppSettings current = await _settings();
    if (!current.resumePlayback) return null;
    return _videos.resumePosition(videoId);
  }

  Future<List<HistoryEntry>> history({int limit = 100, int offset = 0}) =>
      _videos.history(limit: limit, offset: offset);
  Future<List<HistoryEntry>> continueWatching({int limit = 12}) =>
      _videos.continueWatching(limit: limit);
  Future<void> removeHistory(String videoId) =>
      _write(_videos.removeHistory(videoId));
  Future<void> clearHistory() =>
      _write(_videos.clearHistory());
  Future<int> historyCount() => _videos.historyCount();
  Future<Set<String>> watchedVideoIds() => _videos.watchedIds();

  /// Interests the user imported, not learned from watching here.
  Future<List<InterestSeed>> interestSeeds() => _interests.seeds();
  Future<void> clearInterestSeeds() => _write(_interests.clear());

  Future<void> recordSearch(String query) =>
      _write(_library.recordSearch(query));
  Future<List<String>> searchHistory({int limit = 20}) =>
      _library.searchHistory(limit: limit);
  Future<List<String>> searchSuggestions(String prefix, {int limit = 8}) =>
      _library.searchSuggestions(prefix, limit: limit);
  Future<void> removeSearch(String query) =>
      _write(_library.removeSearch(query));
  Future<void> clearSearchHistory() =>
      _write(_library.clearSearchHistory());

  Future<LibraryStats> stats() => _library.stats();
}
