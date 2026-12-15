import 'package:dio/dio.dart';

import '../../core/cancellation.dart';
import '../../core/failures.dart';
import 'data_source.dart';
import 'models.dart';

/// Metadata/search via the local YouTube.js (youtubei.js) sidecar
/// (`tool/innertube_server/server.mjs`). No API key, no quota.
///
/// The sidecar is a small Node HTTP server wrapping InnerTube. On Windows
/// it listens on 127.0.0.1 by default; on the Android emulator use
/// `--dart-define=ZENTRO_INNERTUBE_URL=http://10.0.2.2:8911`.
class YouTubeJsDataSource implements YouTubeDataSource {
  YouTubeJsDataSource({required this.baseUrl})
      : _dio = Dio(
          BaseOptions(
            baseUrl: baseUrl,
            connectTimeout: const Duration(seconds: 5),
            receiveTimeout: const Duration(seconds: 30),
            responseType: ResponseType.json,
            headers: const <String, String>{'Accept': 'application/json'},
          ),
        );

  final String baseUrl;
  final Dio _dio;

  static const List<VideoCategory> _topics = <VideoCategory>[
    VideoCategory(id: 'music', title: 'Music'),
    VideoCategory(id: 'gaming', title: 'Gaming'),
    VideoCategory(id: 'news', title: 'News'),
    VideoCategory(id: 'movies', title: 'Movies'),
    VideoCategory(id: 'sports', title: 'Sports'),
    VideoCategory(id: 'comedy', title: 'Comedy'),
    VideoCategory(id: 'science', title: 'Science'),
    VideoCategory(id: 'tech', title: 'Technology'),
  ];

  static const Map<String, String> _topicQueries = <String, String>{
    'music': 'music',
    'gaming': 'gaming',
    'news': 'news',
    'movies': 'movies trailers',
    'sports': 'sports highlights',
    'comedy': 'comedy',
    'science': 'science documentary',
    'tech': 'technology review',
  };

  int _page(String? pageToken) {
    final int parsed = int.tryParse(pageToken ?? '') ?? 1;
    return parsed < 1 ? 1 : parsed;
  }

  Future<Map<String, dynamic>> _get(String path, {Map<String, dynamic>? query, RequestCanceller? canceller}) async {
    if (baseUrl.trim().isEmpty) {
      throw const AppFailure(FailureKind.apiError, 'YouTube.js sidecar is not configured.');
    }
    try {
      final Response<dynamic> response = await _dio.get<dynamic>(
        path,
        queryParameters: query,
        cancelToken: canceller?.dioToken,
      );
      if (response.data is Map) {
        return (response.data as Map).cast<String, dynamic>();
      }
      throw const AppFailure(FailureKind.apiError, 'Unexpected sidecar response.');
    } on DioException catch (error) {
      throw AppFailure(
        FailureKind.apiError,
        'YouTube.js sidecar is unavailable.',
        detail: '$error',
        statusCode: error.response?.statusCode,
      );
    }
  }

  List<dynamic> _items(Map<String, dynamic> data) =>
      (data['items'] as List<dynamic>?) ?? const <dynamic>[];

  bool _hasMore(Map<String, dynamic> data) => data['hasMore'] == true;

  @override
  Future<Page<Video>> searchVideos(
    SearchQuery query, {
    required String regionCode,
    required String language,
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    final int page = _page(pageToken);
    final Map<String, dynamic> data = await _get(
      '/search',
      query: <String, dynamic>{'q': query.text, 'type': 'video', 'page': '$page'},
      canceller: canceller,
    );
    return Page<Video>(
      items: _items(data).whereType<Map>().map(_parseVideo).toList(growable: false),
      nextPageToken: _hasMore(data) ? '${page + 1}' : null,
    );
  }

  @override
  Future<Page<Channel>> searchChannels(
    SearchQuery query, {
    required String regionCode,
    required String language,
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    final int page = _page(pageToken);
    final Map<String, dynamic> data = await _get(
      '/search',
      query: <String, dynamic>{'q': query.text, 'type': 'channel', 'page': '$page'},
      canceller: canceller,
    );
    return Page<Channel>(
      items: _items(data).whereType<Map>().map(_parseChannel).toList(growable: false),
      nextPageToken: _hasMore(data) ? '${page + 1}' : null,
    );
  }

  @override
  Future<Page<Playlist>> searchPlaylists(
    SearchQuery query, {
    required String regionCode,
    required String language,
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    final int page = _page(pageToken);
    final Map<String, dynamic> data = await _get(
      '/search',
      query: <String, dynamic>{'q': query.text, 'type': 'playlist', 'page': '$page'},
      canceller: canceller,
    );
    return Page<Playlist>(
      items: _items(data).whereType<Map>().map(_parsePlaylist).toList(growable: false),
      nextPageToken: _hasMore(data) ? '${page + 1}' : null,
    );
  }

  @override
  Future<Video> video(String id, {RequestCanceller? canceller}) async {
    final Map<String, dynamic> data = await _get('/video/$id', canceller: canceller);
    return _parseVideoDetails(data);
  }

  @override
  Future<List<Video>> videosByIds(List<String> ids, {RequestCanceller? canceller}) async {
    final List<Future<Video?>> futures = ids.map((String id) async {
      try {
        return await video(id, canceller: canceller);
      } catch (_) {
        return null;
      }
    }).toList();
    final List<Video?> results = await Future.wait(futures);
    return results.whereType<Video>().toList(growable: false);
  }

  @override
  Future<Channel> channel(String id, {RequestCanceller? canceller}) async {
    final Map<String, dynamic> data = await _get('/channel/$id', canceller: canceller);
    final Channel parsed = _parseChannel(data);
    if (parsed.title.isEmpty && parsed.avatarUrl.isEmpty) {
      throw AppFailure(FailureKind.apiError, 'This channel could not be loaded right now.', detail: 'channel=$id');
    }
    return parsed;
  }

  @override
  Future<Page<Video>> channelUploads({
    required String channelId,
    String? uploadsPlaylistId,
    String? pageToken,
    RequestCanceller? canceller,
  }) {
    return _channelVideos(channelId, pageToken, canceller: canceller);
  }

  @override
  Future<Page<Video>> channelPopular(
    String channelId, {
    String? pageToken,
    RequestCanceller? canceller,
  }) {
    return _channelVideos(channelId, pageToken, canceller: canceller);
  }

  Future<Page<Video>> _channelVideos(String channelId, String? pageToken, {RequestCanceller? canceller}) async {
    final int page = _page(pageToken);
    final Map<String, dynamic> data = await _get(
      '/channel/$channelId/videos',
      query: <String, dynamic>{'page': '$page'},
      canceller: canceller,
    );
    return Page<Video>(
      items: _items(data).whereType<Map>().map(_parseVideo).toList(growable: false),
      nextPageToken: _hasMore(data) ? '${page + 1}' : null,
    );
  }

  @override
  Future<Page<Playlist>> channelPlaylists(
    String channelId, {
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    final int page = _page(pageToken);
    final Map<String, dynamic> data = await _get(
      '/channel/$channelId/playlists',
      query: <String, dynamic>{'page': '$page'},
      canceller: canceller,
    );
    return Page<Playlist>(
      items: _items(data).whereType<Map>().map(_parsePlaylist).toList(growable: false),
      nextPageToken: _hasMore(data) ? '${page + 1}' : null,
    );
  }

  @override
  Future<Page<Video>> popular({
    String? categoryId,
    String regionCode = 'US',
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    if (categoryId == null || categoryId == 'all') {
      final Map<String, dynamic> data = await _get(
        '/trending',
        query: <String, dynamic>{'region': regionCode.toUpperCase()},
        canceller: canceller,
      );
      return Page<Video>(
        items: _items(data).whereType<Map>().map(_parseVideo).toList(growable: false),
        nextPageToken: _hasMore(data) ? '${_page(pageToken) + 1}' : null,
      );
    }
    final String query = _topicQueries[categoryId] ?? categoryId;
    final int page = _page(pageToken);
    final Map<String, dynamic> data = await _get(
      '/search',
      query: <String, dynamic>{'q': query, 'type': 'video', 'page': '$page'},
      canceller: canceller,
    );
    return Page<Video>(
      items: _items(data).whereType<Map>().map(_parseVideo).toList(growable: false),
      nextPageToken: _hasMore(data) ? '${page + 1}' : null,
    );
  }

  @override
  Future<List<VideoCategory>> categories({
    String regionCode = 'US',
    RequestCanceller? canceller,
  }) async {
    return _topics;
  }

  @override
  Future<Playlist> playlist(String id, {RequestCanceller? canceller}) async {
    final Map<String, dynamic> data = await _get('/playlist/$id', canceller: canceller);
    final Playlist parsed = _parsePlaylist(data);
    if (parsed.title.isEmpty) {
      throw AppFailure(FailureKind.apiError, 'This playlist could not be loaded right now.', detail: 'playlist=$id');
    }
    return parsed;
  }

  @override
  Future<Page<Video>> playlistVideos(
    String playlistId, {
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    final int page = _page(pageToken);
    final Map<String, dynamic> data = await _get(
      '/playlist/$playlistId/videos',
      query: <String, dynamic>{'page': '$page'},
      canceller: canceller,
    );
    return Page<Video>(
      items: _items(data).whereType<Map>().map(_parseVideo).toList(growable: false),
      nextPageToken: _hasMore(data) ? '${page + 1}' : null,
    );
  }

  // ---------------------------------------------------------------------------
  // Parsers (sidecar normalized JSON)
  // ---------------------------------------------------------------------------

  String? _asString(Object? value) => value is String ? value : (value is num ? value.toString() : null);

  String _absoluteUrl(Object? value) {
    final String s = _asString(value) ?? '';
    if (s.startsWith('//')) return 'https:$s';
    return s;
  }

  int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.replaceAll(',', ''));
    return null;
  }

  int? _nonNegativeInt(Object? value) {
    final int? parsed = _asInt(value);
    if (parsed == null || parsed < 0) return null;
    return parsed;
  }

  Duration _duration(Object? value) {
    final int? parsed = _asInt(value);
    if (parsed == null || parsed <= 0) return Duration.zero;
    return Duration(seconds: parsed);
  }

  DateTime? _publishedAt(Object? value) {
    final String? text = _asString(value);
    if (text == null || text.isEmpty) return null;
    final DateTime? parsed = DateTime.tryParse(text);
    if (parsed == null) return null;
    if (parsed.isBefore(DateTime(2005))) return null;
    if (parsed.isAfter(DateTime.now().add(const Duration(days: 1)))) return null;
    return parsed;
  }

  String? _slug(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    return value.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
  }

  Video _parseVideo(Map<dynamic, dynamic> raw) {
    final Map<String, dynamic> m = raw.cast<String, dynamic>();
    final bool isLive = m['isLive'] == true;
    return Video(
      id: _asString(m['id']) ?? '',
      title: _asString(m['title']) ?? '',
      channelId: _asString(m['channelId']) ?? '',
      channelTitle: _asString(m['channelTitle']) ?? '',
      channelAvatarUrl: _absoluteUrl(m['channelAvatarUrl']),
      thumbnailUrl: _asString(m['thumbnailUrl']) ?? '',
      duration: _duration(m['durationSeconds']),
      viewCount: _nonNegativeInt(m['viewCount']),
      publishedAt: isLive ? null : _publishedAt(m['publishedAt']),
      liveBroadcastContent: isLive ? 'live' : 'none',
    );
  }

  Video _parseVideoDetails(Map<String, dynamic> m) {
    final bool isLive = m['isLive'] == true;
    return Video(
      id: _asString(m['id']) ?? '',
      title: _asString(m['title']) ?? '',
      description: _asString(m['description']) ?? '',
      channelId: _asString(m['channelId']) ?? '',
      channelTitle: _asString(m['channelTitle']) ?? '',
      channelAvatarUrl: _absoluteUrl(m['channelAvatarUrl']),
      thumbnailUrl: _asString(m['thumbnailUrl']) ?? '',
      duration: _duration(m['durationSeconds']),
      viewCount: _nonNegativeInt(m['viewCount']),
      likeCount: _nonNegativeInt(m['likeCount']),
      publishedAt: isLive ? null : _publishedAt(m['publishedAt']),
      categoryId: _slug(_asString(m['category'])),
      tags: m['tags'] is List
          ? (m['tags'] as List<dynamic>).whereType<String>().toList(growable: false)
          : const <String>[],
      liveBroadcastContent: isLive ? 'live' : 'none',
    );
  }

  Channel _parseChannel(Map<dynamic, dynamic> raw) {
    final Map<String, dynamic> m = raw.cast<String, dynamic>();
    return Channel(
      id: _asString(m['id']) ?? '',
      title: _asString(m['title']) ?? '',
      description: _asString(m['description']) ?? '',
      avatarUrl: _absoluteUrl(m['avatarUrl']),
      bannerUrl: _absoluteUrl(m['bannerUrl']),
      subscriberCount: _nonNegativeInt(m['subscriberCount']),
      customUrl: _asString(m['customUrl']),
    );
  }

  Playlist _parsePlaylist(Map<dynamic, dynamic> raw) {
    final Map<String, dynamic> m = raw.cast<String, dynamic>();
    return Playlist(
      id: _asString(m['id']) ?? '',
      title: _asString(m['title']) ?? '',
      description: _asString(m['description']) ?? '',
      channelId: _asString(m['channelId']) ?? '',
      channelTitle: _asString(m['channelTitle']) ?? '',
      thumbnailUrl: _asString(m['thumbnailUrl']) ?? '',
      itemCount: _nonNegativeInt(m['itemCount']),
    );
  }
}

/// Tries the YouTube.js sidecar first and falls back to Piped/Invidious/
/// innertube-browse on errors or empty list results. Trending (`popular`
/// with no category) prefers the secondary source first because the
/// anonymous InnerTube home feed is empty; the sidecar topic feeds and
/// search/details/channels/playlists are preferred over the public
/// instances, which are intermittently dead.
class FallbackYouTubeDataSource implements YouTubeDataSource {
  FallbackYouTubeDataSource({required this.primary, required this.secondary});

  /// YouTube.js sidecar source.
  final YouTubeDataSource primary;

  /// Piped/Invidious/innertube-browse source.
  final YouTubeDataSource secondary;

  Future<Page<T>> _list<T>(
    Future<Page<T>> Function(YouTubeDataSource source) call,
  ) async {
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
  }) async {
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
    );
  }

  @override
  Future<Video> video(String id, {RequestCanceller? canceller}) {
    return _single<Video>(
      (YouTubeDataSource s) => s.video(id, canceller: canceller),
      isUsable: (Video v) => v.id.isNotEmpty && v.title.isNotEmpty,
    );
  }

  @override
  Future<List<Video>> videosByIds(List<String> ids, {RequestCanceller? canceller}) async {
    try {
      final List<Video> primaryResult = await primary.videosByIds(ids, canceller: canceller);
      if (primaryResult.length >= ids.length) return primaryResult;
      final Set<String> have = primaryResult.map((Video v) => v.id).toSet();
      final List<String> missing = ids.where((String id) => !have.contains(id)).toList();
      if (missing.isEmpty) return primaryResult;
      final List<Video> extra = await secondary.videosByIds(missing, canceller: canceller);
      return <Video>[...primaryResult, ...extra];
    } catch (_) {
      return secondary.videosByIds(ids, canceller: canceller);
    }
  }

  @override
  Future<Channel> channel(String id, {RequestCanceller? canceller}) {
    return _single<Channel>(
      (YouTubeDataSource s) => s.channel(id, canceller: canceller),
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
    );
  }

  @override
  Future<Page<Video>> popular({
    String? categoryId,
    String regionCode = 'US',
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    // Real trending lives on Piped/Invidious; the sidecar is the fallback.
    // Topic pages prefer the sidecar search feed.
    final bool trendingFirst = categoryId == null || categoryId == 'all';
    Future<Page<Video>> call(YouTubeDataSource s) => s.popular(
          categoryId: categoryId,
          regionCode: regionCode,
          pageToken: pageToken,
          canceller: canceller,
        );
    if (trendingFirst) {
      try {
        final Page<Video> secondaryResult = await call(secondary);
        if (secondaryResult.items.isNotEmpty) return secondaryResult;
      } catch (_) {
        // Fall through to sidecar.
      }
      return call(primary);
    }
    return _list<Video>(call);
  }

  @override
  Future<List<VideoCategory>> categories({
    String regionCode = 'US',
    RequestCanceller? canceller,
  }) {
    return secondary.categories(regionCode: regionCode, canceller: canceller);
  }

  @override
  Future<Playlist> playlist(String id, {RequestCanceller? canceller}) {
    return _single<Playlist>(
      (YouTubeDataSource s) => s.playlist(id, canceller: canceller),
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
    );
  }
}
