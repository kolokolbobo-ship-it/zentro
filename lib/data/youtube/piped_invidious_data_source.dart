import 'dart:async';

import 'package:dio/dio.dart';

import '../../core/cancellation.dart';
import '../../core/failures.dart';
import '../youtube/data_source.dart';
import '../youtube/models.dart';

/// Metadata/search source replacing the YouTube Data API v3: no API key, no
/// quota. This mirrors the approach used by GasTube:
///
/// 1. **Piped** (`api.piped.private.coffee`): trending + search (all kinds).
/// 2. **Invidious** (`yt.chocolatemoo53.com`, then `inv.nadeko.net`) -
///    trending (incl. `type=gaming`), search, and full video details
///    (the `/videos/<id>` payload also carries the genre used as our
///    category signal for recommendations).
/// 3. **Innertube browse** (youtubei/web context, no key): channel pages
///    and playlists, whose Piped/Invidious endpoints are currently dead on
///    every reachable instance. This is the same technique NewPipe uses.
///
/// Instances are community-run and come and go; every call tries instances
/// in order with short timeouts and fails with a typed [AppFailure] only
/// when all of them fail. Nothing here counts quota: there is none.
class PipedInvidiousDataSource implements YouTubeDataSource {
  PipedInvidiousDataSource({required this._usePiped, required this._invidiousServers}) {
    _piped = Dio(
      BaseOptions(
        baseUrl: _pipedBase,
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 15),
        responseType: ResponseType.json,
        headers: const <String, String>{'Accept': 'application/json'},
      ),
    );
    _invidious = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 15),
        responseType: ResponseType.json,
        headers: const <String, String>{'Accept': 'application/json'},
      ),
    );
    _innertube = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 25),
        headers: const <String, String>{
          'Content-Type': 'application/json',
          'Origin': 'https://www.youtube.com',
          'User-Agent':
              'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.5 Safari/605.1.15',
        },
      ),
    );
  }

  static const String _pipedBase = 'https://api.piped.private.coffee';
  static const List<String> _defaultBases = <String>[
    'https://yt.chocolatemoo53.com',
    'https://inv.nadeko.net',
  ];

  final bool Function() _usePiped;
  final List<String> Function() _invidiousServers;

  List<String> get _invidiousBases {
    final List<String> chosen = _invidiousServers();
    return chosen.isEmpty ? _defaultBases : chosen;
  }

  /// Piped takes part only where it was switched on.
  Future<Response<dynamic>> _askPiped(String path, {Map<String, dynamic>? queryParameters, CancelToken? cancelToken}) {
    if (!_usePiped()) throw const AppFailure(FailureKind.apiError, 'Piped is switched off.');
    return _piped.get<dynamic>(path, queryParameters: queryParameters, cancelToken: cancelToken);
  }

  /// Topics offered as home categories. `all` and `gaming` map to real
  /// trending types; the rest are search-driven topic feeds. Ids are also
  /// what recommendation pools key on.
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
    'news': 'news',
    'movies': 'movies trailers',
    'sports': 'sports highlights',
    'comedy': 'comedy',
    'science': 'science documentary',
    'tech': 'technology review',
  };

  late final Dio _piped;
  late final Dio _invidious;
  late final Dio _innertube;

  // ---------------------------------------------------------------------------
  // Trending / popular
  // ---------------------------------------------------------------------------

  @override
  Future<Page<Video>> popular({
    String? categoryId,
    String regionCode = 'US',
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    if (categoryId == null || categoryId == 'all') {
      return _trending(regionCode, pageToken, canceller: canceller);
    }
    if (categoryId == 'gaming') {
      final Page<Video>? gaming = await _invidiousTrending(regionCode, type: 'gaming', pageToken: pageToken, canceller: canceller);
      if (gaming != null) return gaming;
      return _trending(regionCode, pageToken, canceller: canceller);
    }
    final String query = _topicQueries[categoryId] ?? categoryId;
    final Page<Video> searched = await searchVideos(
      SearchQuery(text: query),
      regionCode: regionCode,
      language: 'en',
      pageToken: pageToken,
      canceller: canceller,
    );
    return searched;
  }

  Future<Page<Video>> _trending(String regionCode, String? pageToken, {RequestCanceller? canceller}) async {
    // Piped first (GasTube's default instance), Invidious as fallback.
    try {
      final Response<dynamic> response = await _askPiped(
        '/trending',
        queryParameters: <String, dynamic>{'region': regionCode.toUpperCase()},
        cancelToken: _cancelToken(canceller),
      );
      if (response.data is List) {
        final List<Video> items = _parsePipedVideos(response.data as List<dynamic>);
        if (items.isNotEmpty) return Page<Video>(items: items);
      }
    } catch (_) {
      // Fall through to Invidious.
    }
    final Page<Video>? invidious = await _invidiousTrending(regionCode, pageToken: pageToken, canceller: canceller);
    if (invidious != null) return invidious;
    throw const AppFailure(
      FailureKind.apiError,
      'Trending is unavailable right now. Check your connection and try again.',
    );
  }

  Future<Page<Video>?> _invidiousTrending(
    String regionCode, {
    String? type,
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    for (final String base in _invidiousBases) {
      try {
        final Response<dynamic> response = await _invidious.get<dynamic>(
          '$base/api/v1/trending',
          queryParameters: <String, dynamic>{
            'region': regionCode.toUpperCase(),
            'type': ?type,
            'page': ?pageToken,
          },
          cancelToken: _cancelToken(canceller),
        );
        if (response.data is List) {
          final List<Video> items = _parseInvidiousVideos(response.data as List<dynamic>);
          if (items.isNotEmpty) {
            return Page<Video>(
              items: items,
              nextPageToken: pageToken == null ? '2' : '${(int.tryParse(pageToken) ?? 1) + 1}',
            );
          }
        }
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Search
  // ---------------------------------------------------------------------------

  @override
  Future<Page<Video>> searchVideos(
    SearchQuery query, {
    required String regionCode,
    required String language,
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    final Page<Video> piped = await _pipedSearch(query.text, 'videos', pageToken, canceller: canceller);
    if (piped.items.isNotEmpty) return piped;
    final Page<Video> invidious = await _invidiousSearch(query.text, 'video', pageToken, canceller: canceller);
    if (invidious.items.isNotEmpty) return invidious;
    if (piped.items.isEmpty && invidious.items.isEmpty) {
      // Both sources answered empty (or failed): surface the search result
      // whichever produced a page object first; caller shows empty state.
      return piped;
    }
    return invidious;
  }

  @override
  Future<Page<Channel>> searchChannels(
    SearchQuery query, {
    required String regionCode,
    required String language,
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    try {
      final Response<dynamic> response = await _askPiped(
        '/search',
        queryParameters: <String, dynamic>{
          'q': query.text,
          'filter': 'channels',
          'nextpage': ?pageToken,
        },
        cancelToken: _cancelToken(canceller),
      );
      if (response.data is Map) {
        final Map<String, dynamic> data = (response.data as Map).cast<String, dynamic>();
        final List<dynamic> items = (data['items'] as List<dynamic>?) ?? const <dynamic>[];
        return Page<Channel>(
          items: items.whereType<Map>().map(_parsePipedChannelItem).toList(growable: false),
          nextPageToken: data['nextpage'] as String?,
        );
      }
    } catch (_) {
      // Fall through.
    }
    for (final String base in _invidiousBases) {
      try {
        final Response<dynamic> response = await _invidious.get<dynamic>(
          '$base/api/v1/search',
          queryParameters: <String, dynamic>{
            'q': query.text,
            'type': 'channel',
            'page': ?pageToken,
          },
          cancelToken: _cancelToken(canceller),
        );
        if (response.data is List) {
          return Page<Channel>(
            items: (response.data as List<dynamic>)
                .whereType<Map>()
                .map(_parseInvidiousChannelItem)
                .toList(growable: false),
            nextPageToken: pageToken == null ? '2' : '${(int.tryParse(pageToken) ?? 1) + 1}',
          );
        }
      } catch (_) {
        continue;
      }
    }
    throw const AppFailure(FailureKind.apiError, 'Channel search is unavailable right now.');
  }

  @override
  Future<Page<Playlist>> searchPlaylists(
    SearchQuery query, {
    required String regionCode,
    required String language,
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    try {
      final Response<dynamic> response = await _askPiped(
        '/search',
        queryParameters: <String, dynamic>{
          'q': query.text,
          'filter': 'playlists',
          'nextpage': ?pageToken,
        },
        cancelToken: _cancelToken(canceller),
      );
      if (response.data is Map) {
        final Map<String, dynamic> data = (response.data as Map).cast<String, dynamic>();
        final List<dynamic> items = (data['items'] as List<dynamic>?) ?? const <dynamic>[];
        return Page<Playlist>(
          items: items.whereType<Map>().map(_parsePipedPlaylistItem).toList(growable: false),
          nextPageToken: data['nextpage'] as String?,
        );
      }
    } catch (_) {
      // Fall through.
    }
    for (final String base in _invidiousBases) {
      try {
        final Response<dynamic> response = await _invidious.get<dynamic>(
          '$base/api/v1/search',
          queryParameters: <String, dynamic>{
            'q': query.text,
            'type': 'playlist',
            'page': ?pageToken,
          },
          cancelToken: _cancelToken(canceller),
        );
        if (response.data is List) {
          return Page<Playlist>(
            items: (response.data as List<dynamic>)
                .whereType<Map>()
                .map(_parseInvidiousPlaylistItem)
                .toList(growable: false),
            nextPageToken: pageToken == null ? '2' : '${(int.tryParse(pageToken) ?? 1) + 1}',
          );
        }
      } catch (_) {
        continue;
      }
    }
    throw const AppFailure(FailureKind.apiError, 'Playlist search is unavailable right now.');
  }

  Future<Page<Video>> _pipedSearch(String query, String filter, String? pageToken, {RequestCanceller? canceller}) async {
    try {
      final Response<dynamic> response = await _askPiped(
        '/search',
        queryParameters: <String, dynamic>{
          'q': query,
          'filter': filter,
          'nextpage': ?pageToken,
        },
        cancelToken: _cancelToken(canceller),
      );
      if (response.data is Map) {
        final Map<String, dynamic> data = (response.data as Map).cast<String, dynamic>();
        final List<dynamic> items = (data['items'] as List<dynamic>?) ?? const <dynamic>[];
        return Page<Video>(
          items: items.whereType<Map>().map(_parsePipedVideoItem).toList(growable: false),
          nextPageToken: data['nextpage'] as String?,
        );
      }
    } catch (_) {
      // Fall through to Invidious.
    }
    return const Page<Video>(items: <Video>[]);
  }

  Future<Page<Video>> _invidiousSearch(String query, String type, String? pageToken, {RequestCanceller? canceller}) async {
    for (final String base in _invidiousBases) {
      try {
        final Response<dynamic> response = await _invidious.get<dynamic>(
          '$base/api/v1/search',
          queryParameters: <String, dynamic>{
            'q': query,
            'type': type,
            'page': ?pageToken,
          },
          cancelToken: _cancelToken(canceller),
        );
        if (response.data is List) {
          return Page<Video>(
            items: _parseInvidiousVideos(response.data as List<dynamic>),
            nextPageToken: pageToken == null ? '2' : '${(int.tryParse(pageToken) ?? 1) + 1}',
          );
        }
      } catch (_) {
        continue;
      }
    }
    return const Page<Video>(items: <Video>[]);
  }

  // ---------------------------------------------------------------------------
  // Video details
  // ---------------------------------------------------------------------------

  @override
  Future<Video> video(String id, {RequestCanceller? canceller}) async {
    // Invidious video payload carries genre (our category signal), likes,
    // views, keywords: everything the watch page/profile needs.
    for (final String base in _invidiousBases) {
      try {
        final Response<dynamic> response = await _invidious.get<dynamic>(
          '$base/api/v1/videos/$id',
          cancelToken: _cancelToken(canceller),
        );
        if (response.data is Map) {
          return _parseInvidiousVideoDetails((response.data as Map).cast<String, dynamic>());
        }
      } catch (_) {
        continue;
      }
    }
    // Piped streams payload as fallback (metadata fields only).
    try {
      final Response<dynamic> response = await _askPiped(
        '/streams/$id',
        cancelToken: _cancelToken(canceller),
      );
      if (response.data is Map) {
        return _parsePipedStreamDetails((response.data as Map).cast<String, dynamic>(), id);
      }
    } catch (_) {
      // Fall through to failure below.
    }
    throw AppFailure(
      FailureKind.apiError,
      'This video could not be loaded right now.',
      detail: 'video=$id',
    );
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

  // ---------------------------------------------------------------------------
  // Channels (innertube browse: Piped/Invidious channel endpoints are dead)
  // ---------------------------------------------------------------------------

  @override
  Future<Channel> channel(String id, {RequestCanceller? canceller}) async {
    final Map<String, dynamic> data = await _browse(<String, dynamic>{'browseId': id}, canceller: canceller);
    final Channel parsed = _parseChannelBrowse(data, id);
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
  }) async {
    return _channelVideos(channelId, pageToken, canceller: canceller);
  }

  @override
  Future<Page<Video>> channelPopular(
    String channelId, {
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    // No sort parameter on the instances we have; uploads page stands in.
    return _channelVideos(channelId, pageToken, canceller: canceller);
  }

  // ---------------------------------------------------------------------------
  // Playlists (innertube browse)
  // ---------------------------------------------------------------------------

  @override
  Future<Playlist> playlist(String id, {RequestCanceller? canceller}) async {
    final Map<String, dynamic> data = await _browse(<String, dynamic>{'browseId': 'VL$id'}, canceller: canceller);
    final Playlist parsed = _parsePlaylistBrowse(data, id).meta;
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
    final Map<String, dynamic> body = pageToken == null
        ? <String, dynamic>{'browseId': 'VL$playlistId'}
        : <String, dynamic>{'continuation': pageToken};
    final Map<String, dynamic> data = await _browse(body, canceller: canceller);
    final PlaylistBrowse parsed = _parsePlaylistBrowse(data, playlistId);
    return Page<Video>(items: parsed.videos, nextPageToken: parsed.nextPageToken);
  }

  @override
  Future<Page<Playlist>> channelPlaylists(
    String channelId, {
    String? pageToken,
    RequestCanceller? canceller,
  }) async {
    // No working endpoint on the reachable instances; the channel screen
    // treats an empty page as "no playlists section".
    return const Page<Playlist>(items: <Playlist>[]);
  }

  @override
  Future<List<VideoCategory>> categories({
    String regionCode = 'US',
    RequestCanceller? canceller,
  }) async {
    return _topics;
  }

  // ---------------------------------------------------------------------------
  // Innertube browse plumbing
  // ---------------------------------------------------------------------------

  Map<String, dynamic> get _webContext => <String, dynamic>{
        'context': <String, dynamic>{
          'client': <String, dynamic>{
            'clientName': 'WEB',
            'clientVersion': '2.20250312.04.00',
            'userAgent':
                'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.5 Safari/605.1.15,gzip(gfe)',
            'hl': 'en',
            'gl': 'US',
            'timeZone': 'UTC',
            'utcOffsetMinutes': 0,
          },
        },
      };

  Future<Map<String, dynamic>> _browse(Map<String, dynamic> body, {RequestCanceller? canceller}) async {
    try {
      final Response<dynamic> response = await _innertube.post<dynamic>(
        'https://www.youtube.com/youtubei/v1/browse?prettyPrint=false',
        data: <String, dynamic>{..._webContext, ...body},
        cancelToken: _cancelToken(canceller),
      );
      if (response.data is Map) {
        return (response.data as Map).cast<String, dynamic>();
      }
    } on DioException catch (error) {
      throw AppFailure(
        _isNotFound(error) ? FailureKind.notFound : FailureKind.apiError,
        'This page could not be loaded right now.',
        detail: '$error',
      );
    }
    throw const AppFailure(FailureKind.apiError, 'This page could not be loaded right now.');
  }

  bool _isNotFound(DioException error) => error.response?.statusCode == 404;

  CancelToken? _cancelToken(RequestCanceller? canceller) => canceller?.dioToken;

  Future<Page<Video>> _channelVideos(String channelId, String? pageToken, {RequestCanceller? canceller}) async {
    final Map<String, dynamic> body = pageToken == null
        ? <String, dynamic>{'browseId': channelId}
        : <String, dynamic>{'continuation': pageToken};
    final Map<String, dynamic> data = await _browse(body, canceller: canceller);
    final List<Video> videos = <Video>[];
    String? nextToken;
    final List<dynamic> items = _findRichGridItems(data);
    for (final dynamic item in items) {
      final Video? video = _parseRichVideo(item, channelId: channelId);
      if (video != null) videos.add(video);
    }
    nextToken = _findContinuation(data);
    return Page<Video>(items: videos, nextPageToken: nextToken);
  }

  /// Walks the browse JSON for the first richGridRenderer contents list.
  List<dynamic> _findRichGridItems(Map<String, dynamic> json) {
    final dynamic found = _findFirst(json, 'richGridRenderer');
    if (found is Map) {
      final dynamic contents = found['contents'];
      if (contents is List) return contents;
    }
    return const <dynamic>[];
  }

  String? _findContinuation(Object? node) {
    if (node is Map) {
      final dynamic cont = node['nextContinuationData'];
      if (cont is Map && cont['continuation'] is String) {
        return cont['continuation'] as String;
      }
      for (final dynamic value in node.values) {
        final String? found = _findContinuation(value);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final dynamic value in node) {
        final String? found = _findContinuation(value);
        if (found != null) return found;
      }
    }
    return null;
  }

  Object? _findFirst(Object? node, String key) {
    if (node is Map) {
      if (node.containsKey(key)) return node[key];
      for (final dynamic value in node.values) {
        final Object? found = _findFirst(value, key);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final dynamic value in node) {
        final Object? found = _findFirst(value, key);
        if (found != null) return found;
      }
    }
    return null;
  }

  Video? _parseRichVideo(dynamic item, {String? channelId}) {
    Map<String, dynamic>? renderer;
    if (item is Map) {
      final dynamic rich = item['richItemRenderer'];
      if (rich is Map) {
        final dynamic content = rich['content'];
        if (content is Map && content['videoRenderer'] is Map) {
          renderer = (content['videoRenderer'] as Map).cast<String, dynamic>();
        }
      }
      if (renderer == null && item['videoRenderer'] is Map) {
        renderer = (item['videoRenderer'] as Map).cast<String, dynamic>();
      }
    }
    if (renderer == null) return null;
    final String videoId = _asString(renderer['videoId']) ?? '';
    if (videoId.isEmpty) return null;
    String title = '';
    final dynamic titleObj = renderer['title'];
    if (titleObj is Map && titleObj['runs'] is List) {
      title = (titleObj['runs'] as List<dynamic>)
          .whereType<Map>()
          .map((Map r) => _asString(r['text']) ?? '')
          .join('');
    }
    String thumb = '';
    final dynamic thumbObj = renderer['thumbnail'];
    if (thumbObj is Map && thumbObj['thumbnails'] is List) {
      final List<dynamic> thumbs = thumbObj['thumbnails'] as List<dynamic>;
      if (thumbs.isNotEmpty && thumbs.last is Map) {
        thumb = _asString((thumbs.last as Map)['url']) ?? '';
      }
    }
    return Video(
      id: videoId,
      title: title,
      channelId: channelId ?? '',
      channelTitle: '',
      thumbnailUrl: thumb,
      duration: _parseLengthText(_asString(renderer['lengthText'])),
      viewCount: _parseCountText(_nestedText(renderer['viewCountText'])),
    );
  }

  Channel _parseChannelBrowse(Map<String, dynamic> data, String channelId) {
    final dynamic header = data['header'];
    String title = '';
    String avatar = '';
    String banner = '';
    String? customUrl;
    int? subscribers;
    if (header is Map) {
      final dynamic c4 = header['c4TabbedHeaderRenderer'];
      if (c4 is Map) {
        title = _asString(c4['title']) ?? '';
        final dynamic avatarObj = c4['avatar'];
        if (avatarObj is Map && avatarObj['image'] is Map) {
          final dynamic thumbs = (avatarObj['image'] as Map)['thumbnails'];
          if (thumbs is List && thumbs.isNotEmpty && thumbs.last is Map) {
            avatar = _absoluteUrl((thumbs.last as Map)['url']);
          }
        }
        final dynamic bannerObj = c4['banner'];
        if (bannerObj is Map && bannerObj['image'] is Map) {
          final dynamic thumbs = (bannerObj['image'] as Map)['thumbnails'];
          if (thumbs is List && thumbs.isNotEmpty && thumbs.last is Map) {
            banner = _absoluteUrl((thumbs.last as Map)['url']);
          }
        }
        subscribers = _parseCountText(_nestedText(c4['subscriberCountText']));
      }
      // Newer channel pages use pageHeaderRenderer/pageHeaderViewModel
      // instead of c4TabbedHeaderRenderer (title/avatar/banner/subs/handle
      // all live in the view-model tree). Fall back to it when the legacy
      // header is absent — this is what made avatars/names disappear.
      final dynamic pageHeader = header['pageHeaderRenderer'];
      if (pageHeader is Map && (title.isEmpty || avatar.isEmpty)) {
        title = _asString(pageHeader['pageTitle']) ?? title;
        final dynamic content = pageHeader['content'];
        final dynamic viewModel = content is Map ? content['pageHeaderViewModel'] : null;
        if (viewModel is Map) {
          if (title.isEmpty) {
            title = _deepTextContent(viewModel['title']) ?? title;
          }
          if (avatar.isEmpty) {
            avatar = _largestSourceUrl(_findFirst(viewModel['image'], 'decoratedAvatarViewModel'));
          }
          if (banner.isEmpty) {
            banner = _largestSourceUrl(viewModel['banner']);
          }
        }
        final List<String> strings = <String>[];
        _collectStrings(header, strings, 0);
        for (final String s in strings) {
          subscribers ??= s.toLowerCase().contains('subscriber') ? _parseCountText(s) : null;
          if (customUrl == null && RegExp(r'^@[\w.\-]+$').hasMatch(s.trim())) {
            customUrl = s.trim();
          }
        }
      }
    }
    return Channel(
      id: channelId,
      title: title,
      avatarUrl: avatar,
      bannerUrl: banner,
      subscriberCount: subscribers,
      customUrl: customUrl,
    );
  }

  String? _deepTextContent(Object? node) {
    if (node is Map) {
      final dynamic dynamicText = node['dynamicTextViewModel'];
      if (dynamicText is Map) {
        final dynamic text = dynamicText['text'];
        if (text is Map && text['content'] is String) return text['content'] as String;
      }
      if (node['content'] is String && node.containsKey('styleRuns')) {
        return node['content'] as String;
      }
      for (final dynamic value in node.values) {
        final String? found = _deepTextContent(value);
        if (found != null && found.isNotEmpty) return found;
      }
    } else if (node is List) {
      for (final dynamic value in node) {
        final String? found = _deepTextContent(value);
        if (found != null && found.isNotEmpty) return found;
      }
    }
    return null;
  }

  String _largestSourceUrl(Object? node) {
    final dynamic sources = _findFirst(node, 'sources');
    if (sources is! List || sources.isEmpty) return '';
    Map<dynamic, dynamic>? best;
    int bestWidth = -1;
    for (final dynamic entry in sources) {
      if (entry is! Map) continue;
      final int w = _asInt(entry['width']) ?? 0;
      if (w >= bestWidth) {
        bestWidth = w;
        best = entry;
      }
    }
    return best == null ? '' : _absoluteUrl(best['url']);
  }

  void _collectStrings(Object? node, List<String> out, int depth) {
    if (depth > 14 || node == null) return;
    if (node is Map) {
      for (final dynamic value in node.values) {
        _collectStrings(value, out, depth + 1);
      }
    } else if (node is List) {
      for (final dynamic value in node) {
        _collectStrings(value, out, depth + 1);
      }
    } else if (node is String && node.isNotEmpty && node.length < 200) {
      out.add(node);
    }
  }

  String _absoluteUrl(Object? value) {
    final String s = _asString(value) ?? '';
    if (s.startsWith('//')) return 'https:$s';
    return s;
  }

  PlaylistBrowse _parsePlaylistBrowse(Map<String, dynamic> data, String playlistId) {
    String title = '';
    String thumb = '';
    String channelTitle = '';
    final dynamic micro = data['microformat'];
    if (micro is Map) {
      final dynamic renderer = micro['microformatDataRenderer'];
      if (renderer is Map) {
        title = _asString(renderer['title']) ?? '';
        final dynamic thumbs = renderer['thumbnail'];
        if (thumbs is Map && thumbs['thumbnails'] is List) {
          final List<dynamic> list = thumbs['thumbnails'] as List<dynamic>;
          if (list.isNotEmpty && list.last is Map) {
            thumb = _asString((list.last as Map)['url']) ?? '';
          }
        }
      }
    }
    final List<Video> videos = <Video>[];
    final dynamic listRenderer = _findFirst(data, 'playlistVideoListRenderer');
    if (listRenderer is Map) {
      final dynamic contents = listRenderer['contents'];
      if (contents is List) {
        for (final dynamic entry in contents) {
          if (entry is! Map) continue;
          final dynamic r = entry['playlistVideoRenderer'];
          if (r is! Map) continue;
          final Map<String, dynamic> renderer = r.cast<String, dynamic>();
          final String videoId = _asString(renderer['videoId']) ?? '';
          if (videoId.isEmpty) continue;
          String vTitle = '';
          final dynamic t = renderer['title'];
          if (t is Map && t['runs'] is List) {
            vTitle = (t['runs'] as List<dynamic>)
                .whereType<Map>()
                .map((Map run) => _asString(run['text']) ?? '')
                .join('');
          }
          if (channelTitle.isEmpty) {
            final dynamic byline = renderer['shortBylineText'];
            if (byline is Map && byline['runs'] is List) {
              channelTitle = (byline['runs'] as List<dynamic>)
                  .whereType<Map>()
                  .map((Map run) => _asString(run['text']) ?? '')
                  .join('');
            }
          }
          String vThumb = '';
          final dynamic th = renderer['thumbnail'];
          if (th is Map && th['thumbnails'] is List) {
            final List<dynamic> list = th['thumbnails'] as List<dynamic>;
            if (list.isNotEmpty && list.last is Map) {
              vThumb = _asString((list.last as Map)['url']) ?? '';
            }
          }
          videos.add(
            Video(
              id: videoId,
              title: vTitle,
              channelId: '',
              channelTitle: channelTitle,
              thumbnailUrl: vThumb,
              duration: _parseLengthText(_asString(renderer['lengthText'])),
            ),
          );
        }
      }
    }
    final String? next = listRenderer is Map ? _findContinuation(listRenderer) : _findContinuation(data);
    return PlaylistBrowse(
      meta: Playlist(
        id: playlistId,
        title: title,
        description: '',
        channelTitle: channelTitle,
        thumbnailUrl: thumb,
        itemCount: videos.isEmpty ? null : videos.length,
      ),
      videos: videos,
      nextPageToken: next,
    );
  }

  // ---------------------------------------------------------------------------
  // Piped parsers
  // ---------------------------------------------------------------------------

  Video _parsePipedVideoItem(Map<dynamic, dynamic> raw) {
    final Map<String, dynamic> m = raw.cast<String, dynamic>();
    final String url = _asString(m['url']) ?? '';
    final String videoId = _idFromWatchUrl(url);
    final String? uploaderUrl = _asString(m['uploaderUrl']);
    final String channelId = uploaderUrl == null ? '' : _idFromChannelUrl(uploaderUrl);
    // Piped `uploaded` is milliseconds since epoch (0/-1 for live streams).
    final DateTime? publishedAt = _sanitizeDate(_parsePublished(m['uploaded']));
    final bool isLive = m['isLive'] == true || m['liveNow'] == true;
    return Video(
      id: videoId,
      title: _asString(m['title']) ?? '',
      channelId: channelId,
      channelTitle: _asString(m['uploaderName']) ?? '',
      channelAvatarUrl: _absoluteUrl(m['uploaderAvatar']),
      thumbnailUrl: _asString(m['thumbnail']) ?? '',
      duration: _durationFromSeconds(m['duration']),
      viewCount: _nonNegativeInt(m['views']),
      publishedAt: isLive ? null : publishedAt,
      liveBroadcastContent: isLive ? 'live' : 'none',
    );
  }

  Channel _parsePipedChannelItem(Map<dynamic, dynamic> raw) {
    final Map<String, dynamic> m = raw.cast<String, dynamic>();
    final String url = _asString(m['url']) ?? '';
    return Channel(
      id: _idFromChannelUrl(url),
      title: _asString(m['name']) ?? '',
      description: _asString(m['description']) ?? '',
      avatarUrl: _asString(m['thumbnail']) ?? '',
      subscriberCount: _parseCountText(_asString(m['subscribers'])),
      videoCount: _asInt(m['videos']),
    );
  }

  Playlist _parsePipedPlaylistItem(Map<dynamic, dynamic> raw) {
    final Map<String, dynamic> m = raw.cast<String, dynamic>();
    final String url = _asString(m['url']) ?? '';
    final String id = _queryParam(url, 'list');
    return Playlist(
      id: id,
      title: _asString(m['name']) ?? '',
      thumbnailUrl: _asString(m['thumbnail']) ?? '',
      channelTitle: _asString(m['uploaderName']) ?? '',
    );
  }

  Video _parsePipedStreamDetails(Map<String, dynamic> m, String videoId) {
    final dynamic rel = m['relatedStreams'];
    String thumb = _asString(m['thumbnailUrl']) ?? '';
    if (thumb.isEmpty && rel is List && rel.isNotEmpty && rel.first is Map) {
      thumb = _asString((rel.first as Map)['thumbnail']) ?? '';
    }
    final String uploaderUrl = _asString(m['uploaderUrl']) ?? '';
    return Video(
      id: videoId,
      title: _asString(m['title']) ?? '',
      description: _asString(m['description']) ?? '',
      channelId: _idFromChannelUrl(uploaderUrl),
      channelTitle: _asString(m['uploader']) ?? '',
      channelAvatarUrl: _absoluteUrl(m['uploaderAvatar']),
      publishedAt: _sanitizeDate(_parseDateText(_asString(m['uploadDate']))),
      thumbnailUrl: thumb,
      duration: _durationFromSeconds(m['duration']),
      viewCount: _nonNegativeInt(m['views']),
      likeCount: _nonNegativeInt(m['likes']),
      categoryId: _slug(_asString(m['category'])),
      liveBroadcastContent: m['livestream'] == true ? 'live' : 'none',
    );
  }

  List<Video> _parsePipedVideos(List<dynamic> items) =>
      items.whereType<Map>().map(_parsePipedVideoItem).toList(growable: false);

  // ---------------------------------------------------------------------------
  // Invidious parsers
  // ---------------------------------------------------------------------------

  Video _parseInvidiousVideoItem(Map<dynamic, dynamic> raw) {
    final Map<String, dynamic> m = raw.cast<String, dynamic>();
    return Video(
      id: _asString(m['videoId']) ?? '',
      title: _asString(m['title']) ?? '',
      channelId: _asString(m['authorId']) ?? '',
      channelTitle: _asString(m['author']) ?? '',
      channelAvatarUrl: _bestThumbnail(m['authorThumbnails']),
      thumbnailUrl: _bestThumbnail(m['videoThumbnails']),
      duration: _durationFromSeconds(m['lengthSeconds']),
      viewCount: _nonNegativeInt(m['viewCount']),
      publishedAt: m['liveNow'] == true ? null : _sanitizeDate(_parsePublished(m['published'])),
      liveBroadcastContent: m['liveNow'] == true ? 'live' : 'none',
    );
  }

  Video _parseInvidiousVideoDetails(Map<String, dynamic> m) {
    return Video(
      id: _asString(m['videoId']) ?? '',
      title: _asString(m['title']) ?? '',
      description: _asString(m['description']) ?? '',
      channelId: _asString(m['authorId']) ?? '',
      channelTitle: _asString(m['author']) ?? '',
      channelAvatarUrl: _bestThumbnail(m['authorThumbnails']),
      publishedAt: m['liveNow'] == true ? null : _sanitizeDate(_parsePublished(m['published'])),
      thumbnailUrl: _bestThumbnail(m['videoThumbnails']),
      duration: _durationFromSeconds(m['lengthSeconds']),
      viewCount: _nonNegativeInt(m['viewCount']),
      likeCount: _nonNegativeInt(m['likeCount']),
      categoryId: _slug(_asString(m['genre'])),
      tags: m['keywords'] is List
          ? (m['keywords'] as List<dynamic>).whereType<String>().toList(growable: false)
          : const <String>[],
      liveBroadcastContent: m['liveNow'] == true ? 'live' : 'none',
    );
  }

  Channel _parseInvidiousChannelItem(Map<dynamic, dynamic> raw) {
    final Map<String, dynamic> m = raw.cast<String, dynamic>();
    return Channel(
      id: _asString(m['authorId']) ?? _idFromChannelUrl(_asString(m['authorUrl']) ?? ''),
      title: _asString(m['author']) ?? '',
      description: _asString(m['description']) ?? '',
      avatarUrl: _bestThumbnail(m['authorThumbnails']),
      subscriberCount: _parseCountText(_asString(m['subCountText']) ?? _asString(m['subscriberCount'])),
    );
  }

  Playlist _parseInvidiousPlaylistItem(Map<dynamic, dynamic> raw) {
    final Map<String, dynamic> m = raw.cast<String, dynamic>();
    return Playlist(
      id: _asString(m['playlistId']) ?? '',
      title: _asString(m['title']) ?? '',
      thumbnailUrl: _bestThumbnail(m['videoThumbnails']),
      channelTitle: _asString(m['author']) ?? '',
      channelId: _asString(m['authorId']) ?? '',
      itemCount: _asInt(m['videoCount']),
    );
  }

  List<Video> _parseInvidiousVideos(List<dynamic> items) =>
      items.whereType<Map>().map(_parseInvidiousVideoItem).toList(growable: false);

  // ---------------------------------------------------------------------------
  // Small tolerant helpers
  // ---------------------------------------------------------------------------

  String _bestThumbnail(Object? thumbs) {
    if (thumbs is! List || thumbs.isEmpty) return '';
    Map<dynamic, dynamic>? best;
    int bestWidth = -1;
    for (final dynamic entry in thumbs) {
      if (entry is! Map) continue;
      final int w = _asInt(entry['width']) ?? 0;
      if (w >= bestWidth) {
        bestWidth = w;
        best = entry;
      }
    }
    return best == null ? '' : _absoluteUrl(best['url']);
  }

  String _idFromWatchUrl(String url) {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return url;
    return uri.queryParameters['v'] ?? '';
  }

  String _idFromChannelUrl(String url) {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return url;
    final List<String> segments = uri.pathSegments.where((String s) => s.isNotEmpty).toList();
    if (segments.length >= 2 && segments.first == 'channel') return segments[1];
    if (segments.isNotEmpty && segments.first.startsWith('UC')) return segments.first;
    return segments.isEmpty ? '' : segments.last;
  }

  String _queryParam(String url, String key) {
    return Uri.tryParse(url)?.queryParameters[key] ?? '';
  }

  String? _slug(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    return value.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
  }

  String? _asString(Object? value) => value is String ? value : (value is num ? value.toString() : null);

  int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.replaceAll(',', ''));
    return null;
  }

  String? _nestedText(Object? value) {
    if (value is Map && value['simpleText'] is String) return value['simpleText'] as String;
    if (value is Map && value['runs'] is List) {
      return (value['runs'] as List<dynamic>)
          .whereType<Map>()
          .map((Map r) => _asString(r['text']) ?? '')
          .join('');
    }
    return _asString(value);
  }

  int? _parseCountText(String? text) {
    if (text == null || text.isEmpty) return null;
    final RegExpMatch? match = RegExp(r'([\d.,]+)\s*([KMB]?)', caseSensitive: false).firstMatch(text.replaceAll(',', ''));
    if (match == null) return null;
    final double base = double.tryParse(match.group(1) ?? '') ?? 0;
    final String suffix = (match.group(2) ?? '').toUpperCase();
    final double mul = switch (suffix) {
      'K' => 1e3,
      'M' => 1e6,
      'B' => 1e9,
      _ => 1.0,
    };
    return (base * mul).round();
  }

  Duration _parseLengthText(String? text) {
    if (text == null || text.isEmpty) return Duration.zero;
    final List<String> parts = text.split(':');
    if (parts.length == 2) {
      final int m = int.tryParse(parts[0]) ?? 0;
      final int s = int.tryParse(parts[1]) ?? 0;
      return Duration(minutes: m, seconds: s);
    }
    if (parts.length == 3) {
      final int h = int.tryParse(parts[0]) ?? 0;
      final int m = int.tryParse(parts[1]) ?? 0;
      final int s = int.tryParse(parts[2]) ?? 0;
      return Duration(hours: h, minutes: m, seconds: s);
    }
    return Duration.zero;
  }

  /// Handles both seconds (Invidious, ~1.7e9) and milliseconds (Piped,
  /// ~1.7e12) epoch values.
  DateTime? _parsePublished(Object? value) {
    final int? raw = _asInt(value);
    if (raw == null || raw <= 0) return null;
    final int millis = raw > 100000000000 ? raw : raw * 1000;
    return DateTime.fromMillisecondsSinceEpoch(millis);
  }

  DateTime? _parseDateText(String? text) {
    if (text == null || text.isEmpty) return null;
    return DateTime.tryParse(text);
  }

  /// Drops impossible dates (epoch 0/-1 from live items, far-future values
  /// from unit mix-ups). YouTube did not exist before 2005.
  DateTime? _sanitizeDate(DateTime? date) {
    if (date == null) return null;
    if (date.isBefore(DateTime(2005))) return null;
    if (date.isAfter(DateTime.now().add(const Duration(days: 1)))) return null;
    return date;
  }

  int? _nonNegativeInt(Object? value) {
    final int? parsed = _asInt(value);
    if (parsed == null || parsed < 0) return null;
    return parsed;
  }

  Duration _durationFromSeconds(Object? value) {
    final int? parsed = _asInt(value);
    if (parsed == null || parsed <= 0) return Duration.zero;
    return Duration(seconds: parsed);
  }

}

/// Parsed playlist browse payload.
class PlaylistBrowse {
  const PlaylistBrowse({
    required this.meta,
    required this.videos,
    required this.nextPageToken,
  });

  final Playlist meta;
  final List<Video> videos;
  final String? nextPageToken;
}
