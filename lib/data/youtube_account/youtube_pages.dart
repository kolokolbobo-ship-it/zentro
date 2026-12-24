import '../youtube/models.dart';

/// Reads the answers youtube.com gives to its own pages. YouTube changes them
/// without notice, so everything that is not understood is skipped, and the
/// older and the newer form of each element are both known.
///
/// The names of the pages and elements were checked against youtube.com itself;
/// the Grayjay YouTube plugin and YouTube.js describe the same ones. No code of
/// theirs is here.
class YouTubePage {
  YouTubePage();

  /// [list] stops at the end of a playlist: YouTube adds suggestions after it.
  factory YouTubePage.read(Object? json, {bool list = false, DateTime? now, DateTime? day}) {
    final YouTubePage page = YouTubePage()
      .._now = now ?? DateTime.now()
      .._day = day
      .._list = list;
    if (json is Map<String, dynamic>) page._status(json);
    page._walk(json);
    return page;
  }

  final List<YouTubeEntry> videos = <YouTubeEntry>[];

  /// Channel id and name.
  final Map<String, String> channels = <String, String>{};

  /// Playlist id and name.
  final Map<String, String> playlists = <String, String>{};

  /// Asks for the rest of the page.
  String? next;

  bool signedOut = false;

  /// The day the last entry of a history page belongs to.
  DateTime? get day => _day;

  late DateTime _now;
  DateTime? _day;
  bool _list = false;

  static final RegExp _videoId = RegExp(r'^[\w-]{11}$');
  static final RegExp _channelId = RegExp(r'^UC[\w-]{22}$');

  void _status(Map<String, dynamic> json) {
    final Object? error = json['error'];
    signedOut =
        _at(json, <Object>['responseContext', 'mainAppWebResponseContext', 'loggedOut']) == true ||
        error is Map && error['code'] == 401;
  }

  void _walk(Object? node) {
    if (_list && next != null) return;
    if (node is List) {
      node.forEach(_walk);
      return;
    }
    if (node is! Map) return;
    for (final MapEntry<dynamic, dynamic> entry in node.entries) {
      final Object? value = entry.value;
      if (value is! Map && value is! List) continue;
      final Map<dynamic, dynamic> v = value is Map ? value : const <String, dynamic>{};
      switch (entry.key) {
        case 'videoRenderer' || 'gridVideoRenderer' || 'compactVideoRenderer' || 'playlistVideoRenderer':
          _video(v);
        case 'lockupViewModel':
          _lockup(v);
        case 'channelRenderer' || 'gridChannelRenderer':
          _channel(v['channelId'], _text(v['title']));
        case 'gridPlaylistRenderer' || 'playlistRenderer':
          _playlist(v['playlistId'], _text(v['title']));
        case 'continuationItemRenderer' || 'continuationItemViewModel':
          next ??= _find(value, 'token');
        case 'itemSectionRenderer':
          final Object? title = _at(value, <Object>['header', 'itemSectionHeaderRenderer', 'title']);
          if (title != null) _day = historyDay(_text(title), _now) ?? _day;
          _walk(value);
        // Advertisements, and Shorts, which Zentro has no page for.
        case 'adSlotRenderer' || 'reelShelfRenderer' || 'shortsLockupViewModel' || 'topbar' || 'responseContext':
          break;
        case _:
          _walk(value);
      }
    }
  }

  void _video(Map<dynamic, dynamic> v) {
    final Object? owner = v['ownerText'] ?? v['shortBylineText'] ?? v['longBylineText'];
    _add(
      id: v['videoId'],
      title: _text(v['title']),
      channelId: _find(owner, 'browseId'),
      channel: _text(owner),
      length: _text(v['lengthText']),
      live: '${v['badges']}${v['thumbnailOverlays']}'.contains(RegExp('BADGE_STYLE_TYPE_LIVE_NOW|style: LIVE')),
    );
  }

  void _lockup(Map<dynamic, dynamic> v) {
    final Object? metadata = _at(v, <Object>['metadata', 'lockupMetadataViewModel']);
    final String title = _string(_at(metadata, <Object>['title', 'content']));
    final String type = '${v['contentType']}';
    if (type.endsWith('_CHANNEL')) return _channel(v['contentId'], title);
    if (type.endsWith('_PLAYLIST')) return _playlist(v['contentId'], title);
    if (!type.endsWith('_VIDEO')) return;
    final Object? row = _at(metadata, <Object>['metadata', 'contentMetadataViewModel', 'metadataRows', 0]);
    final List<String> badges = <String>[];
    _collect(v['contentImage'], 'thumbnailBadgeViewModel', (Object? badge) {
      if (badge is Map) badges.add('${badge['badgeStyle']} ${badge['text']}');
    });
    _add(
      id: v['contentId'],
      title: title,
      // The name is a link when several channels made the video together.
      channelId: _find(_at(metadata, <Object>['image']), 'browseId') ?? _find(row, 'browseId'),
      channel: _string(_at(row, <Object>['metadataParts', 0, 'text', 'content'])),
      length: badges.map((String b) => b.split(' ').last).firstWhere(_isLength, orElse: () => ''),
      live: badges.any((String b) => b.contains('_LIVE')),
    );
  }

  void _add({
    required Object? id,
    required String title,
    required Object? channelId,
    required String channel,
    required String length,
    required bool live,
  }) {
    if (id is! String || !_videoId.hasMatch(id) || title.isEmpty) return;
    videos.add(
      YouTubeEntry(
        Video(
          id: id,
          title: title,
          channelId: channelId is String && _channelId.hasMatch(channelId) ? channelId : '',
          channelTitle: channel,
          thumbnailUrl: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
          duration: _length(length),
          liveBroadcastContent: live ? 'live' : 'none',
        ),
        _day,
      ),
    );
  }

  void _channel(Object? id, String title) {
    if (id is String && _channelId.hasMatch(id)) channels[id] = title;
  }

  void _playlist(Object? id, String title) {
    // Not mixes (RD…), which YouTube makes up anew each time, and not the two
    // lists that are asked for by name.
    if (id is! String || id.startsWith('RD') || id == 'LL' || id == 'WL' || title.isEmpty) return;
    playlists[id] = title;
  }

  static String _string(Object? value) => value is String ? value : '';

  static bool _isLength(String s) => RegExp(r'^\d{1,3}(:\d\d){1,2}$').hasMatch(s);

  static Duration _length(String s) => !_isLength(s)
      ? Duration.zero
      : Duration(seconds: s.split(':').fold<int>(0, (int sum, String part) => sum * 60 + int.parse(part)));

  static String _text(Object? node) {
    if (node is! Map) return '';
    if (node['simpleText'] case final String s) return s;
    if (node['content'] case final String s) return s;
    if (node['runs'] case final List<dynamic> runs) {
      return runs.map((dynamic r) => r is Map ? '${r['text'] ?? ''}' : '').join();
    }
    return '';
  }

  static Object? _at(Object? node, List<Object> path) {
    Object? at = node;
    for (final Object step in path) {
      at = switch (at) {
        final Map<dynamic, dynamic> m when step is String => m[step],
        final List<dynamic> l when step is int && step < l.length => l[step],
        _ => null,
      };
    }
    return at;
  }

  static String? _find(Object? node, String key) {
    if (node is Map) {
      if (node[key] case final String value) return value;
      for (final Object? child in node.values) {
        if (_find(child, key) case final String found) return found;
      }
    } else if (node is List) {
      for (final Object? child in node) {
        if (_find(child, key) case final String found) return found;
      }
    }
    return null;
  }

  static void _collect(Object? node, String key, void Function(Object? value) found) {
    if (node is Map) {
      for (final MapEntry<dynamic, dynamic> e in node.entries) {
        e.key == key ? found(e.value) : _collect(e.value, key, found);
      }
    } else if (node is List) {
      for (final Object? child in node) {
        _collect(child, key, found);
      }
    }
  }

  static const List<String> _months = <String>[
    'jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec',
  ];
  static const List<String> _weekdays = <String>['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

  /// "Today", "Tuesday", "Dec 14" or "Dec 14, 2025", the headings of the
  /// history in English. Null for anything else: no date is made up.
  static DateTime? historyDay(String heading, DateTime now) {
    final String text = heading.trim().toLowerCase();
    final DateTime today = DateTime(now.year, now.month, now.day);
    if (text == 'today') return today;
    if (text == 'yesterday') return DateTime(now.year, now.month, now.day - 1);
    if (text.length < 3) return null;
    final String start = text.substring(0, 3);
    if (text.endsWith('day') && _weekdays.contains(start)) {
      final int back = (now.weekday - 1 - _weekdays.indexOf(start)) % 7;
      return DateTime(now.year, now.month, now.day - (back == 0 ? 7 : back));
    }
    final RegExpMatch? date = RegExp(r'^[a-z]+\.? (\d{1,2})(?:, (\d{4}))?$').firstMatch(text);
    final int month = _months.indexOf(start) + 1;
    if (date == null || month == 0) return null;
    final int? year = int.tryParse(date[2] ?? '');
    final DateTime day = DateTime(year ?? now.year, month, int.parse(date[1]!));
    return year == null && day.isAfter(today) ? DateTime(now.year - 1, month, day.day) : day;
  }
}

class YouTubeEntry {
  const YouTubeEntry(this.video, this.day);

  final Video video;

  /// When it was watched, on a history page with headings.
  final DateTime? day;
}
