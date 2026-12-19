import 'dart:convert';

import '../../core/constants.dart';
import '../local/library_writer.dart';
import '../recommendations/interest_profile.dart';
import '../repositories/settings_repository.dart';
import '../settings/app_settings.dart';
import 'zentro_code_container.dart';

typedef Dated = (String id, int at);
typedef BlockedTopic = ({String id, String title, int at});

class PortablePlaylist {
  const PortablePlaylist({
    required this.id,
    required this.name,
    required this.items,
    this.description = '',
    this.createdAt = 0,
  });

  final String id;
  final String name;
  final String description;
  final int createdAt;
  final List<Dated> items;
}

/// A profile as it travels between devices. A null section was left out by
/// the person who made the file, which is different from an empty one.
class ZentroProfile {
  const ZentroProfile({
    required this.createdAt,
    required this.appVersion,
    this.videos = const <String, VideoRow>{},
    this.channels = const <String, ChannelRow>{},
    this.seeds = const <InterestSeed>[],
    this.blocked = const <BlockedTopic>[],
    this.dismissed = const <Dated>[],
    this.subscriptions = const <Dated>[],
    this.likes = const <Dated>[],
    this.favorites = const <Dated>[],
    this.playlists = const <PortablePlaylist>[],
    this.history,
    this.searches,
    this.settings,
  });

  /// Version of the JSON inside the container.
  static const int schema = 1;

  final DateTime createdAt;
  final String appVersion;
  final Map<String, VideoRow> videos;
  final Map<String, ChannelRow> channels;
  final List<InterestSeed> seeds;
  final List<BlockedTopic> blocked;
  final List<Dated> dismissed;
  final List<Dated> subscriptions;
  final List<Dated> likes;
  final List<Dated> favorites;
  final List<PortablePlaylist> playlists;
  final List<HistoryRow>? history;
  final List<SearchRow>? searches;
  final Map<String, String>? settings;

  int get playlistItems => playlists.fold(0, (int sum, PortablePlaylist p) => sum + p.items.length);

  String encode() => jsonEncode(<String, Object?>{
    'app': 'zentro',
    'kind': 'profile',
    'schema': schema,
    'appVersion': appVersion,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'interests': <String, Object?>{
      'seeds': <Object?>[
        for (final InterestSeed s in seeds)
          <String, Object?>{
            'kind': s.kind.name,
            'key': s.key,
            'title': s.title,
            'weight': s.weight,
            'signals': s.signals,
          },
      ],
      'blocked': <Object?>[
        for (final BlockedTopic b in blocked) <Object?>[b.id, b.title, b.at],
      ],
      'dismissed': _dated(dismissed),
    },
    'subscriptions': _dated(subscriptions),
    'likes': _dated(likes),
    'favorites': _dated(favorites),
    'playlists': <Object?>[
      for (final PortablePlaylist p in playlists)
        <String, Object?>{
          'id': p.id,
          'name': p.name,
          'description': p.description,
          'createdAt': p.createdAt,
          'items': _dated(p.items),
        },
    ],
    if (history != null)
      'history': <Object?>[
        for (final HistoryRow h in history!)
          <Object?>[h.videoId, h.watchedAt, h.playCount, h.positionMs, h.durationMs],
      ],
    if (searches != null)
      'searches': <Object?>[
        for (final SearchRow s in searches!) <Object?>[s.query, s.count, s.lastUsedAt],
      ],
    'settings': ?settings,
    'videos': <Object?>[
      for (final VideoRow v in videos.values)
        <String, Object?>{
          'id': v.id,
          if (v.title.isNotEmpty) 'title': v.title,
          if (v.channelId.isNotEmpty) 'channelId': v.channelId,
          if (v.channelTitle.isNotEmpty) 'channel': v.channelTitle,
          'published': ?v.publishedAt,
          'thumbnail': v.thumbnail,
          if (v.durationSeconds > 0) 'duration': v.durationSeconds,
          'views': ?v.viewCount,
          'topic': ?v.categoryId,
          if (v.isShort) 'short': true,
        },
    ],
    'channels': <Object?>[
      for (final ChannelRow c in channels.values)
        <String, Object?>{'id': c.id, 'title': c.title, 'avatar': c.avatar, 'subscribers': ?c.subscriberCount},
    ],
  });

  static List<Object?> _dated(List<Dated> rows) => <Object?>[
    for (final Dated row in rows) <Object?>[row.$1, row.$2],
  ];

  /// Reads and fully checks the content. Anything malformed rejects the whole
  /// file, so nothing half-valid ever reaches the database.
  static ZentroProfile decode(String source, {DateTime? now}) {
    try {
      final Map<String, dynamic> json = jsonDecode(source) as Map<String, dynamic>;
      if (json['app'] != 'zentro' || json['kind'] != 'profile') throw const FormatException('kind');
      final int fileSchema = json['schema'] as int;
      if (fileSchema > schema) throw ZentroCodeException(ZentroCodeError.tooNew, 'schema $fileSchema');
      if (fileSchema < 1) throw const FormatException('schema');
      return _Reader(now ?? DateTime.now()).profile(_upgrade(json, fileSchema));
    } on ZentroCodeException {
      rethrow;
    } catch (error) {
      throw ZentroCodeException(ZentroCodeError.invalidContent, '$error');
    }
  }

  /// Brings files written by older versions up to [schema]. When the schema
  /// grows from n to n + 1, append the function that converts n here.
  static const List<Map<String, dynamic> Function(Map<String, dynamic> json)> _upgrades =
      <Map<String, dynamic> Function(Map<String, dynamic> json)>[];

  static Map<String, dynamic> _upgrade(Map<String, dynamic> json, int from) =>
      _upgrades.skip(from - 1).fold(json, (Map<String, dynamic> current, upgrade) => upgrade(current));

  /// Only settings that make sense on another device, with the values they
  /// may have. Everything else is ignored.
  static final Map<String, bool Function(String value)> _settingRules = <String, bool Function(String)>{
    SettingsRepository.themeKey: (String v) => ThemePreference.values.any((ThemePreference t) => t.name == v),
    SettingsRepository.regionKey: supportedRegions.contains,
    SettingsRepository.languageKey: supportedLanguages.containsKey,
    for (final String key in const <String>[
      SettingsRepository.recordHistoryKey,
      SettingsRepository.autoplayKey,
      SettingsRepository.resumeKey,
      SettingsRepository.personalizationKey,
      SettingsRepository.backgroundPlaybackKey,
      SettingsRepository.zettiSoundKey,
    ])
      key: (String v) => v == 'true' || v == 'false',
  };

  static Map<String, String> portableSettings(Map<String, String> all) => <String, String>{
    for (final MapEntry<String, String> e in all.entries)
      if (_settingRules[e.key]?.call(e.value) ?? false) e.key: e.value,
  };
}

class _Reader {
  // Two devices rarely agree on the time to the minute.
  _Reader(DateTime now) : _latest = now.add(const Duration(days: 2)).millisecondsSinceEpoch;

  final int _latest;

  static final RegExp _idShape = RegExp(r'^[A-Za-z0-9_-]{1,80}$');
  static const int _maxRows = 500000;

  String _id(Object? v) {
    if (v is! String || !_idShape.hasMatch(v)) throw FormatException('id: $v');
    return v;
  }

  String _text(Object? v, [int max = 1000]) {
    if (v == null) return '';
    if (v is! String || v.length > max) throw const FormatException('text');
    return v;
  }

  int _time(Object? v) {
    if (v is! int || v < 0 || v > _latest) throw FormatException('time: $v');
    return v;
  }

  int _count(Object? v) {
    if (v is! int || v < 0 || v > 1 << 40) throw FormatException('number: $v');
    return v;
  }

  double _weight(Object? v) {
    if (v is! num || !v.isFinite || v < 0 || v > 1000) throw const FormatException('weight');
    return v.toDouble();
  }

  List<Object?> _list(Object? v) {
    if (v == null) return const <Object?>[];
    if (v is! List || v.length > _maxRows) throw const FormatException('list');
    return v;
  }

  Iterable<Map<String, dynamic>> _maps(Object? v) => _list(v).cast<Map<String, dynamic>>();

  Iterable<List<Object?>> _rows(Object? v, int length) => _list(v).map((Object? row) {
    if (row is! List || row.length < length) throw const FormatException('row');
    return row;
  });

  /// Pictures may only come from Google's own image hosts: a crafted file
  /// must not make the app call an address of its author's choosing.
  String _image(Object? v) {
    final Uri? uri = v is String && v.length < 2000 ? Uri.tryParse(v) : null;
    if (uri == null || uri.scheme != 'https') return '';
    final bool ok = const <String>[
      'ytimg.com',
      'ggpht.com',
      'googleusercontent.com',
    ].any((String h) => uri.host == h || uri.host.endsWith('.$h'));
    return ok ? uri.toString() : '';
  }

  List<Dated> _dated(Object? v) =>
      _rows(v, 2).map((List<Object?> r) => (_id(r[0]), _time(r[1]))).toList(growable: false);

  VideoRow _video(Map<String, dynamic> v) => VideoRow(
    id: _id(v['id']),
    title: _text(v['title']),
    channelId: v['channelId'] == null ? '' : _id(v['channelId']),
    channelTitle: _text(v['channel']),
    publishedAt: v['published'] == null
        ? null
        : DateTime.parse(_text(v['published'], 40)).toUtc().toIso8601String(),
    thumbnail: _image(v['thumbnail']),
    durationSeconds: v['duration'] == null ? 0 : _count(v['duration']),
    viewCount: v['views'] == null ? null : _count(v['views']),
    categoryId: v['topic'] == null ? null : _text(v['topic'], 100),
    isShort: v['short'] == true,
  );

  ChannelRow _channel(Map<String, dynamic> c) => ChannelRow(
    id: _id(c['id']),
    title: _text(c['title']),
    avatar: _image(c['avatar']),
    subscriberCount: c['subscribers'] == null ? null : _count(c['subscribers']),
  );

  ZentroProfile profile(Map<String, dynamic> json) {
    final Map<String, dynamic> interests =
        (json['interests'] as Map<String, dynamic>?) ?? const <String, dynamic>{};
    final Map<String, dynamic>? settings = json['settings'] as Map<String, dynamic>?;
    final DateTime createdAt = DateTime.fromMillisecondsSinceEpoch(_time(json['createdAt']));
    return ZentroProfile(
      createdAt: createdAt,
      appVersion: _text(json['appVersion'], 40),
      videos: <String, VideoRow>{
        for (final VideoRow v in _maps(json['videos']).map(_video)) v.id: v,
      },
      channels: <String, ChannelRow>{
        for (final ChannelRow c in _maps(json['channels']).map(_channel)) c.id: c,
      },
      seeds: <InterestSeed>[
        for (final Map<String, dynamic> s in _maps(interests['seeds']))
          InterestSeed(
            source: InterestSeed.sourceZentro,
            kind: InterestKind.values.byName(s['kind'] as String),
            key: _text(s['key'], 100),
            title: _text(s['title']),
            weight: _weight(s['weight']),
            signals: _count(s['signals']),
            createdAt: createdAt,
          ),
      ],
      blocked: <BlockedTopic>[
        for (final List<Object?> b in _rows(interests['blocked'], 3))
          (id: _text(b[0], 100), title: _text(b[1]), at: _time(b[2])),
      ],
      dismissed: _dated(interests['dismissed']),
      subscriptions: _dated(json['subscriptions']),
      likes: _dated(json['likes']),
      favorites: _dated(json['favorites']),
      playlists: <PortablePlaylist>[
        for (final Map<String, dynamic> p in _maps(json['playlists']))
          PortablePlaylist(
            id: _id(p['id']),
            name: _text(p['name']),
            description: _text(p['description'], 10000),
            createdAt: _time(p['createdAt']),
            items: _dated(p['items']),
          ),
      ],
      history: json['history'] == null
          ? null
          : <HistoryRow>[
              for (final List<Object?> h in _rows(json['history'], 5))
                HistoryRow(
                  videoId: _id(h[0]),
                  watchedAt: _time(h[1]),
                  playCount: _count(h[2]),
                  positionMs: _count(h[3]),
                  durationMs: _count(h[4]),
                ),
            ],
      searches: json['searches'] == null
          ? null
          : <SearchRow>[
              for (final List<Object?> s in _rows(json['searches'], 3))
                SearchRow(query: _text(s[0]), count: _count(s[1]), lastUsedAt: _time(s[2])),
            ],
      settings: settings == null
          ? null
          : ZentroProfile.portableSettings(<String, String>{
              for (final MapEntry<String, dynamic> e in settings.entries)
                if (e.value is String) e.key: e.value as String,
            }),
    );
  }
}
