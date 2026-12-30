import 'dart:math';

import '../../core/cancellation.dart';
import '../../core/failures.dart';
import '../../core/peertube_ids.dart';
import '../../engine/zentro_engine.dart';
import 'data_source.dart';
import 'models.dart';
import '../vertical/vertical_source.dart';

/// Search, channels and playlists from Zentro's own engine (`rust/`): those of
/// YouTube, and those of PeerTube for ids and searches that belong there.
class EngineDataSource implements YouTubeDataSource, VerticalSource {
  const EngineDataSource();

  static const List<VideoCategory> topics = <VideoCategory>[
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
    'movies': 'movies trailers',
    'sports': 'sports highlights',
    'science': 'science documentary',
    'tech': 'technology review',
  };

  /// YouTube has no page of trends any more, so these stand for it.
  static const List<String> _general = <String>['trending music', 'popular videos', 'trending news'];

  Future<Map<String, Object?>> _ask(String what, String provider, Map<String, Object?> more, RequestCanceller? canceller) async {
    try {
      final Object? answer = await ZentroEngine.ask(<String, Object?>{'do': what, 'provider': provider, ...more}, canceller: canceller);
      return (answer! as Map<dynamic, dynamic>).cast<String, Object?>();
    } on EngineFailure catch (failure) {
      throw AppFailure(
        failure.code == 'cancelled' ? FailureKind.cancelled : FailureKind.apiError,
        failure.message,
        detail: '$provider $what: ${failure.code}',
      );
    }
  }

  Future<Map<String, Object?>> _byId(String what, String id, RequestCanceller? canceller, [Map<String, Object?> more = const <String, Object?>{}]) =>
      _ask(what, isPeerTubeId(id) ? 'peertube' : 'youtube', <String, Object?>{'id': id, ...more}, canceller);

  Page<T> _page<T>(Map<String, Object?> answer, String list, T Function(Map<String, Object?>) parse) => Page<T>(
    items: <T>[for (final Object? item in answer[list]! as List<Object?>) parse((item! as Map<dynamic, dynamic>).cast<String, Object?>())],
    nextPageToken: answer['next'] as String?,
  );

  Future<Page<T>> _search<T>(
    SearchQuery query,
    SearchKind kind,
    String region,
    String? page,
    RequestCanceller? canceller,
    T Function(Map<String, Object?>) parse,
  ) async => _page<T>(
    await _ask('search', query.site.name, <String, Object?>{
      'text': query.text,
      'kind': kind.name,
      'sort': query.sort.name,
      'date': query.date.name,
      'duration': query.duration.name,
      'region': region,
      'page': page,
    }, canceller),
    kind.name,
    parse,
  );

  @override
  Future<Page<Video>> searchVideos(SearchQuery query, {required String regionCode, required String language, String? pageToken, RequestCanceller? canceller}) =>
      _search(query, SearchKind.videos, regionCode, pageToken, canceller, _video);

  @override
  Future<Page<Channel>> searchChannels(SearchQuery query, {required String regionCode, required String language, String? pageToken, RequestCanceller? canceller}) =>
      _search(query, SearchKind.channels, regionCode, pageToken, canceller, _channel);

  @override
  Future<Page<Playlist>> searchPlaylists(SearchQuery query, {required String regionCode, required String language, String? pageToken, RequestCanceller? canceller}) =>
      _search(query, SearchKind.playlists, regionCode, pageToken, canceller, _playlist);

  @override
  Future<Video> video(String id, {RequestCanceller? canceller}) async => _video(await _byId('video', id, canceller));

  @override
  Future<List<Video>> videosByIds(List<String> ids, {RequestCanceller? canceller}) async {
    final List<Video> found = <Video>[];
    // A few at a time: a hundred questions at once look like an attack.
    for (int i = 0; i < ids.length; i += 6) {
      final List<Video?> some = await Future.wait(<Future<Video?>>[
        for (final String id in ids.sublist(i, min(i + 6, ids.length)))
          video(id, canceller: canceller).then<Video?>((Video v) => v, onError: (Object _) => null),
      ]);
      found.addAll(some.nonNulls);
    }
    return found;
  }

  @override
  Future<Channel> channel(String id, {RequestCanceller? canceller}) async => _channel(await _byId('channel', id, canceller));

  @override
  Future<Page<Video>> channelUploads({required String channelId, String? uploadsPlaylistId, String? pageToken, RequestCanceller? canceller}) async =>
      _page(await _byId('channelVideos', channelId, canceller, <String, Object?>{'page': pageToken}), 'videos', _video);

  @override
  Future<Page<Video>> channelPopular(String channelId, {String? pageToken, RequestCanceller? canceller}) async =>
      _page(await _byId('channelVideos', channelId, canceller, <String, Object?>{'page': pageToken, 'popular': true}), 'videos', _video);

  @override
  Future<Page<Playlist>> channelPlaylists(String channelId, {String? pageToken, RequestCanceller? canceller}) async =>
      _page(await _byId('channelPlaylists', channelId, canceller, <String, Object?>{'page': pageToken}), 'playlists', _playlist);

  @override
  Future<Page<Video>> popular({String? categoryId, String regionCode = 'US', String? pageToken, RequestCanceller? canceller}) async {
    Future<Page<Video>> topic(String text, [String? page]) =>
        searchVideos(SearchQuery(text: text), regionCode: regionCode, language: 'en', pageToken: page, canceller: canceller);
    if (categoryId != null && categoryId != 'all') return topic(_topicQueries[categoryId] ?? categoryId, pageToken);
    final List<Page<Video>?> pages = await Future.wait(<Future<Page<Video>?>>[
      for (final String text in _general) topic(text).then<Page<Video>?>((Page<Video> p) => p, onError: (Object _) => null),
    ]);
    if (pages.every((Page<Video>? p) => p == null)) throw const AppFailure(FailureKind.apiError, 'YouTube did not answer.');
    // One of each in turn.
    final Map<String, Video> mixed = <String, Video>{};
    for (int i = 0; pages.any((Page<Video>? p) => p != null && i < p.items.length); i++) {
      for (final Page<Video> page in pages.nonNulls) {
        if (i < page.items.length) mixed.putIfAbsent(page.items[i].id, () => page.items[i]);
      }
    }
    return Page<Video>(items: mixed.values.toList(growable: false));
  }

  @override
  Future<Page<Video>> verticalSearch(String text, {required String regionCode, String? pageToken}) async => _page(
    await _ask('search', 'youtube', <String, Object?>{'text': text, 'kind': 'vertical', 'region': regionCode, 'page': pageToken}, null),
    'vertical',
    _video,
  );

  @override
  Future<Page<Video>> verticalOfChannel(String channelId, {String? pageToken}) async =>
      _page(await _byId('channelVertical', channelId, null, <String, Object?>{'page': pageToken}), 'vertical', _video);

  @override
  Future<Page<Comment>> comments(String videoId, {String? pageToken}) async => _page(
    await _byId('comments', videoId, null, <String, Object?>{'page': pageToken}),
    'comments',
    (Map<String, Object?> m) => Comment(
      id: m['id']! as String,
      text: m['text']! as String,
      author: m['author']! as String,
      avatarUrl: m['authorAvatarUrl']! as String,
      likes: m['likes'] as int?,
      publishedAt: switch (m['publishedAt']) {
        final int seconds => DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
        _ => null,
      },
    ),
  );

  @override
  Future<List<VideoCategory>> categories({String regionCode = 'US', RequestCanceller? canceller}) async => topics;

  @override
  Future<Playlist> playlist(String id, {RequestCanceller? canceller}) async => _playlist(await _byId('playlist', id, canceller));

  @override
  Future<Page<Video>> playlistVideos(String playlistId, {String? pageToken, RequestCanceller? canceller}) async =>
      _page(await _byId('playlistVideos', playlistId, canceller, <String, Object?>{'page': pageToken}), 'videos', _video);

  static Video _video(Map<String, Object?> m) {
    final bool live = m['isLive'] == true;
    final String? category = m['category'] as String?;
    final int? published = m['publishedAt'] as int?;
    return Video(
      id: m['id']! as String,
      title: m['title']! as String,
      description: m['description']! as String,
      channelId: m['channelId']! as String,
      channelTitle: m['channelTitle']! as String,
      channelAvatarUrl: m['channelAvatarUrl']! as String,
      thumbnailUrl: m['thumbnailUrl']! as String,
      duration: Duration(seconds: m['durationSeconds']! as int),
      viewCount: m['viewCount'] as int?,
      likeCount: m['likeCount'] as int?,
      publishedAt: live || published == null ? null : cleanPublishedAt(DateTime.fromMillisecondsSinceEpoch(published * 1000)),
      categoryId: category?.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-'),
      tags: (m['tags']! as List<Object?>).cast<String>(),
      liveBroadcastContent: live ? 'live' : 'none',
    );
  }

  static Channel _channel(Map<String, Object?> m) => Channel(
    id: m['id']! as String,
    title: m['title']! as String,
    description: m['description']! as String,
    avatarUrl: m['avatarUrl']! as String,
    bannerUrl: m['bannerUrl']! as String,
    subscriberCount: m['subscriberCount'] as int?,
    customUrl: m['customUrl'] as String?,
  );

  static Playlist _playlist(Map<String, Object?> m) => Playlist(
    id: m['id']! as String,
    title: m['title']! as String,
    description: m['description']! as String,
    channelId: m['channelId']! as String,
    channelTitle: m['channelTitle']! as String,
    thumbnailUrl: m['thumbnailUrl']! as String,
    itemCount: m['itemCount'] as int?,
  );
}
