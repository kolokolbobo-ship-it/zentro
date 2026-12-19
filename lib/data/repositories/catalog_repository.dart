import 'dart:convert';

import '../../core/cancellation.dart';
import '../local/daos/cache_dao.dart';
import '../local/daos/channel_dao.dart';
import '../local/daos/video_dao.dart';
import '../youtube/data_source.dart';
import '../youtube/models.dart';

/// Coordinates the compliant metadata provider with the local cache. Search
/// results are never cached (quota + freshness), while catalog surfaces use a
/// short-lived cache that also makes the app usable after a restart offline.
class CatalogRepository {
  CatalogRepository({
    required this._source,
    required this._videos,
    required this._channels,
    required this._cache,
  });

  final YouTubeDataSource _source;
  final VideoDao _videos;
  final ChannelDao _channels;
  final CacheDao _cache;

  static const Duration _catalogTtl = Duration(hours: 6);
  static const Duration _categoryTtl = Duration(hours: 24);

  Future<Page<Video>> popular({
    required String regionCode,
    String? categoryId,
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    final String key = 'popular:v2:$regionCode:${categoryId ?? 'all'}:${pageToken ?? '1'}';
    if (pageToken == null) {
      final Page<Video>? cached = await _readPage(key);
      if (cached != null) return cached;
    }
    final Page<Video> page = await _source.popular(
      regionCode: regionCode,
      categoryId: categoryId,
      pageToken: pageToken,
      canceller: canceller,
    );
    await _videos.upsertAll(page.items);
    if (pageToken == null) await _writePage(key, page, _catalogTtl);
    return page;
  }

  Future<Page<Video>> searchVideos(
    SearchQuery query, {
    required String regionCode,
    required String language,
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    final Page<Video> page = await _source.searchVideos(
      query,
      regionCode: regionCode,
      language: language,
      pageToken: pageToken,
      canceller: canceller,
    );
    await _videos.upsertAll(page.items);
    return page;
  }

  Future<Page<Channel>> searchChannels(
    SearchQuery query, {
    required String regionCode,
    required String language,
    String? pageToken,
    RequestCanceller? canceller,
  }) {
    return _source.searchChannels(
      query,
      regionCode: regionCode,
      language: language,
      pageToken: pageToken,
      canceller: canceller,
    );
  }

  Future<Page<Playlist>> searchPlaylists(
    SearchQuery query, {
    required String regionCode,
    required String language,
    String? pageToken,
    RequestCanceller? canceller,
  }) {
    return _source.searchPlaylists(
      query,
      regionCode: regionCode,
      language: language,
      pageToken: pageToken,
      canceller: canceller,
    );
  }

  Future<Video> video(String id, {RequestCanceller? canceller}) async {
    final Video video = await _source.video(id, canceller: canceller);
    await _videos.upsert(video);
    return video;
  }

  Future<Channel> channel(String id, {RequestCanceller? canceller}) async {
    final Channel channel = await _source.channel(id, canceller: canceller);
    await _channels.upsert(channel);
    return channel;
  }

  Future<Page<Video>> channelUploads({
    required String channelId,
    String? uploadsPlaylistId,
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    final Page<Video> page = await _source.channelUploads(
      channelId: channelId,
      uploadsPlaylistId: uploadsPlaylistId,
      pageToken: pageToken,
      canceller: canceller,
    );
    await _videos.upsertAll(page.items);
    return page;
  }

  /// Latest uploads for the feed: cached, because one feed asks for several
  /// channels at once.
  Future<List<Video>> recentUploads(String channelId) async {
    final String key = 'uploads:v1:$channelId';
    final Page<Video>? cached = await _readPage(key);
    if (cached != null) return cached.items;
    final Page<Video> page = await channelUploads(channelId: channelId);
    await _writePage(key, page, _catalogTtl);
    return page.items;
  }

  Future<Page<Video>> channelPopular(
    String channelId, {
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    final Page<Video> page = await _source.channelPopular(
      channelId,
      pageToken: pageToken,
      canceller: canceller,
    );
    await _videos.upsertAll(page.items);
    return page;
  }

  Future<Page<Playlist>> channelPlaylists(
    String channelId, {
    String? pageToken,
    RequestCanceller? canceller,
  }) {
    return _source.channelPlaylists(
      channelId,
      pageToken: pageToken,
      canceller: canceller,
    );
  }

  Future<List<VideoCategory>> categories({
    required String regionCode,
    RequestCanceller? canceller,
  }) async {
    final String key = 'categories:v2:$regionCode';
    final String? cached = await _cache.read(key);
    if (cached != null) {
      try {
        final List<dynamic> items = (jsonDecode(cached) as List<dynamic>);
        return items
            .map((dynamic raw) => (raw as Map<String, dynamic>))
            .map(
              (Map<String, dynamic> json) => VideoCategory(
                id: (json['id'] as String?) ?? '',
                title: (json['title'] as String?) ?? '',
              ),
            )
            .where((VideoCategory category) => category.id.isNotEmpty)
            .toList(growable: false);
      } catch (_) {
        await _cache.delete(key);
      }
    }
    final List<VideoCategory> categories = await _source.categories(
      regionCode: regionCode,
      canceller: canceller,
    );
    await _cache.write(
      key,
      jsonEncode(<Map<String, String>>[
        for (final VideoCategory category in categories)
          <String, String>{'id': category.id, 'title': category.title},
      ]),
      ttl: _categoryTtl,
    );
    return categories;
  }

  Future<Playlist> playlist(String id, {RequestCanceller? canceller}) {
    return _source.playlist(id, canceller: canceller);
  }

  Future<Page<Video>> playlistVideos(
    String playlistId, {
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    final Page<Video> page = await _source.playlistVideos(
      playlistId,
      pageToken: pageToken,
      canceller: canceller,
    );
    await _videos.upsertAll(page.items);
    return page;
  }

  Future<Page<Video>?> _readPage(String key) async {
    final String? payload = await _cache.read(key);
    if (payload == null) return null;
    try {
      final Map<String, dynamic> json = (jsonDecode(payload) as Map).cast<String, dynamic>();
      final List<dynamic> rawItems = (json['items'] as List<dynamic>?) ?? <dynamic>[];
      return Page<Video>(
        items: rawItems
            .map((dynamic raw) => Video.fromJson((raw as Map).cast<String, dynamic>()))
            .where((Video video) => video.id.isNotEmpty)
            .toList(growable: false),
        nextPageToken: json['nextPageToken'] as String?,
        totalResults: (json['totalResults'] as num?)?.toInt(),
      );
    } catch (_) {
      await _cache.delete(key);
      return null;
    }
  }

  Future<void> _writePage(String key, Page<Video> page, Duration ttl) {
    return _cache.write(
      key,
      jsonEncode(<String, Object?>{
        'items': <Map<String, Object?>>[for (final Video video in page.items) video.toJson()],
        'nextPageToken': page.nextPageToken,
        'totalResults': page.totalResults,
      }),
      ttl: ttl,
    );
  }
}
