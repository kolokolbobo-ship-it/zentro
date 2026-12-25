import '../../core/cancellation.dart';
import '../../core/failures.dart';
import '../../core/peertube_ids.dart';
import 'data_source.dart';
import 'models.dart';

/// Asks Zentro's own engine first, and the public servers when it fails or has
/// nothing. Those know YouTube only, so nothing of PeerTube is asked of them.
class FallbackYouTubeDataSource implements YouTubeDataSource {
  FallbackYouTubeDataSource({required this.primary, required this.secondary});

  final YouTubeDataSource primary;

  /// Piped and Invidious.
  final YouTubeDataSource secondary;

  Future<Page<T>> _list<T>(
    Future<Page<T>> Function(YouTubeDataSource source) call, {
    bool onlyPrimary = false,
  }) async {
    if (onlyPrimary) return call(primary);
    Page<T>? primaryResult;
    Object? primaryError;
    try {
      primaryResult = await call(primary);
      if (primaryResult.items.isNotEmpty) return primaryResult;
    } catch (error) {
      primaryError = error;
    }
    try {
      final Page<T> secondaryResult = await call(secondary);
      if (secondaryResult.items.isNotEmpty) return secondaryResult;
      return primaryResult ?? secondaryResult;
    } catch (_) {
      if (primaryResult != null) return primaryResult;
      throw primaryError ?? const AppFailure(FailureKind.apiError, 'No source available.');
    }
  }

  Future<T> _single<T>(
    Future<T> Function(YouTubeDataSource source) call, {
    bool Function(T value)? isUsable,
    bool onlyPrimary = false,
  }) async {
    if (onlyPrimary) return call(primary);
    try {
      final T result = await call(primary);
      if (isUsable == null || isUsable(result)) return result;
    } catch (_) {
      // Fall through to secondary.
    }
    return call(secondary);
  }

  @override
  Future<Page<Video>> searchVideos(
    SearchQuery query, {
    required String regionCode,
    required String language,
    String? pageToken,
    RequestCanceller? canceller,
  }) {
    return _list<Video>(
      (YouTubeDataSource s) => s.searchVideos(
        query,
        regionCode: regionCode,
        language: language,
        pageToken: pageToken,
        canceller: canceller,
      ),
      onlyPrimary: query.site != VideoSite.youtube,
    );
  }

  @override
  Future<Page<Channel>> searchChannels(
    SearchQuery query, {
    required String regionCode,
    required String language,
    String? pageToken,
    RequestCanceller? canceller,
  }) {
    return _list<Channel>(
      (YouTubeDataSource s) => s.searchChannels(
        query,
        regionCode: regionCode,
        language: language,
        pageToken: pageToken,
        canceller: canceller,
      ),
      onlyPrimary: query.site != VideoSite.youtube,
    );
  }

  @override
  Future<Page<Playlist>> searchPlaylists(
    SearchQuery query, {
    required String regionCode,
    required String language,
    String? pageToken,
    RequestCanceller? canceller,
  }) {
    return _list<Playlist>(
      (YouTubeDataSource s) => s.searchPlaylists(
        query,
        regionCode: regionCode,
        language: language,
        pageToken: pageToken,
        canceller: canceller,
      ),
      onlyPrimary: query.site != VideoSite.youtube,
    );
  }

  @override
  Future<Video> video(String id, {RequestCanceller? canceller}) {
    return _single<Video>(
      (YouTubeDataSource s) => s.video(id, canceller: canceller),
      onlyPrimary: isPeerTubeId(id),
      isUsable: (Video v) => v.id.isNotEmpty && v.title.isNotEmpty,
    );
  }

  @override
  Future<List<Video>> videosByIds(List<String> ids, {RequestCanceller? canceller}) async {
    try {
      final List<Video> primaryResult = await primary.videosByIds(ids, canceller: canceller);
      if (primaryResult.length >= ids.length) return primaryResult;
      final Set<String> have = primaryResult.map((Video v) => v.id).toSet();
      final List<String> missing = ids.where((String id) => !have.contains(id) && !isPeerTubeId(id)).toList();
      if (missing.isEmpty) return primaryResult;
      final List<Video> extra = await secondary.videosByIds(missing, canceller: canceller);
      return <Video>[...primaryResult, ...extra];
    } catch (_) {
      return secondary.videosByIds(ids.where((String id) => !isPeerTubeId(id)).toList(), canceller: canceller);
    }
  }

  @override
  Future<Channel> channel(String id, {RequestCanceller? canceller}) {
    return _single<Channel>(
      (YouTubeDataSource s) => s.channel(id, canceller: canceller),
      onlyPrimary: isPeerTubeId(id),
      isUsable: (Channel c) => c.title.isNotEmpty || c.avatarUrl.isNotEmpty,
    );
  }

  @override
  Future<Page<Video>> channelUploads({
    required String channelId,
    String? uploadsPlaylistId,
    String? pageToken,
    RequestCanceller? canceller,
  }) {
    return _list<Video>(
      (YouTubeDataSource s) => s.channelUploads(
        channelId: channelId,
        uploadsPlaylistId: uploadsPlaylistId,
        pageToken: pageToken,
        canceller: canceller,
      ),
      onlyPrimary: isPeerTubeId(channelId),
    );
  }

  @override
  Future<Page<Video>> channelPopular(
    String channelId, {
    String? pageToken,
    RequestCanceller? canceller,
  }) {
    return _list<Video>(
      (YouTubeDataSource s) => s.channelPopular(channelId, pageToken: pageToken, canceller: canceller),
      onlyPrimary: isPeerTubeId(channelId),
    );
  }

  @override
  Future<Page<Playlist>> channelPlaylists(
    String channelId, {
    String? pageToken,
    RequestCanceller? canceller,
  }) {
    return _list<Playlist>(
      (YouTubeDataSource s) => s.channelPlaylists(channelId, pageToken: pageToken, canceller: canceller),
      onlyPrimary: isPeerTubeId(channelId),
    );
  }

  @override
  Future<Page<Video>> popular({
    String? categoryId,
    String regionCode = 'US',
    String? pageToken,
    RequestCanceller? canceller,
  }) => _list<Video>(
    (YouTubeDataSource s) =>
        s.popular(categoryId: categoryId, regionCode: regionCode, pageToken: pageToken, canceller: canceller),
  );

  @override
  Future<List<VideoCategory>> categories({
    String regionCode = 'US',
    RequestCanceller? canceller,
  }) {
    return primary.categories(regionCode: regionCode, canceller: canceller);
  }

  @override
  Future<Playlist> playlist(String id, {RequestCanceller? canceller}) {
    return _single<Playlist>(
      (YouTubeDataSource s) => s.playlist(id, canceller: canceller),
      onlyPrimary: isPeerTubeId(id),
      isUsable: (Playlist p) => p.title.isNotEmpty,
    );
  }

  @override
  Future<Page<Video>> playlistVideos(
    String playlistId, {
    String? pageToken,
    RequestCanceller? canceller,
  }) {
    return _list<Video>(
      (YouTubeDataSource s) => s.playlistVideos(playlistId, pageToken: pageToken, canceller: canceller),
      onlyPrimary: isPeerTubeId(playlistId),
    );
  }
}
