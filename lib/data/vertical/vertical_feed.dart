import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import '../local/daos/settings_dao.dart';
import '../recommendations/feed_builder.dart';
import '../recommendations/interest_profile.dart';
import '../recommendations/topic_classifier.dart';
import '../repositories/library_repository.dart';
import '../settings/app_settings.dart';
import '../youtube/models.dart';
import 'vertical_source.dart';

/// One topic or channel, read page by page.
class _Stream {
  _Stream(this.load);

  final Future<Page<Video>> Function(String? page) load;
  final List<Video> ready = <Video>[];
  String? _next;
  bool _started = false;
  bool ended = false;

  Future<void> fill() async {
    if (ready.isNotEmpty || ended) return;
    final Page<Video> page = await load(_next).timeout(const Duration(seconds: 10));
    ready.addAll(page.items);
    _next = page.nextPageToken;
    ended = _started && page.items.isEmpty || _next == null;
    _started = true;
  }
}

/// The vertical feed: topics and subscriptions of this device in turn. Nobody
/// measures how long somebody looks at what, and nothing is repeated.
class VerticalFeed {
  VerticalFeed({
    required this._source,
    required this._library,
    required this._store,
    required this._settings,
    required this._topicNames,
    math.Random? random,
  }) : _random = random ?? math.Random();

  static const String _seenKey = 'vertical.seen';
  static const int _remembered = 600;

  final VerticalSource _source;
  final LibraryRepository _library;
  final SettingsDao _store;
  final AppSettings _settings;

  /// What to search for: the topics by their names in the person's language.
  final Map<String, String> _topicNames;
  final math.Random _random;

  List<_Stream>? _streams;
  final Set<String> _offered = <String>{};
  List<String> _seen = <String>[];
  Set<String> _blocked = const <String>{};
  Set<String> _dismissed = const <String>{};
  int _turn = 0;

  Future<List<_Stream>> _open() async {
    try {
      _seen = (jsonDecode(await _store.get(_seenKey) ?? '[]') as List<dynamic>).cast<String>().toList();
    } on FormatException {
      _seen = <String>[];
    }
    _blocked = <String>{for (final String id in await _library.blockedCategoryIds()) TopicClassifier.known(id) ?? id};
    _dismissed = await _library.dismissedVideoIds();
    List<String> liked = const <String>[];
    final List<Channel> channels = <Channel>[];
    if (_settings.personalization) {
      final InterestProfile profile = await loadInterestProfile(_library, _settings);
      liked = profile.topCategories(count: 3);
      channels.addAll(await _library.subscriptions());
    }
    final List<String> topics = <String>[
      for (final String id in _topicNames.keys)
        if (!_blocked.contains(id)) id,
    ]..shuffle(_random);
    // What is liked comes first and the rest after it, so something new gets in.
    topics.sort((String a, String b) => (liked.contains(b) ? 1 : 0) - (liked.contains(a) ? 1 : 0));
    channels.shuffle(_random);
    final List<_Stream> byTopic = <_Stream>[
      for (final String id in topics.take(5))
        _Stream((String? page) => _source.verticalSearch(_topicNames[id]!, regionCode: _settings.regionCode, pageToken: page)),
    ];
    final List<_Stream> byChannel = <_Stream>[
      for (final Channel c in channels.take(5))
        if (c.id.startsWith('UC')) _Stream((String? page) => _source.verticalOfChannel(c.id, pageToken: page)),
    ];
    return <_Stream>[
      for (int i = 0; i < math.max(byTopic.length, byChannel.length); i++) ...<_Stream>[
        if (i < byTopic.length) byTopic[i],
        if (i < byChannel.length) byChannel[i],
      ],
    ];
  }

  bool _fits(Video v) {
    if (v.isLive || v.duration > const Duration(minutes: 3, seconds: 1)) return false;
    if (_offered.contains(v.id) || _seen.contains(v.id) || _dismissed.contains(v.id)) return false;
    return !_blocked.contains(TopicClassifier.ofVideo(v));
  }

  /// The next [count] videos, fewer only at the end. Throws when nothing came
  /// because nobody answered.
  Future<List<Video>> more({int count = 8}) async {
    final List<_Stream> streams = _streams ??= await _open();
    final List<Video> result = <Video>[];
    Object? failure;
    int empty = 0;
    final Set<_Stream> silent = <_Stream>{};
    while (result.length < count && streams.isNotEmpty && empty < streams.length) {
      final _Stream stream = streams[_turn++ % streams.length];
      if (silent.contains(stream)) {
        empty++;
        continue;
      }
      try {
        await stream.fill();
      } catch (error) {
        failure ??= error;
        silent.add(stream);
        empty++;
        continue;
      }
      Video? found;
      while (stream.ready.isNotEmpty && found == null) {
        final Video v = stream.ready.removeAt(0);
        if (_fits(v)) found = v;
      }
      if (found == null) {
        // Everything on this page is known; the next round reads another.
        if (stream.ended) empty++;
        continue;
      }
      empty = 0;
      _offered.add(found.id);
      result.add(found);
    }
    if (result.isEmpty && failure != null) throw failure;
    return result;
  }

  /// [videoId] was on the screen and does not come again.
  Future<void> seen(String videoId) async {
    if (_seen.contains(videoId)) return;
    _seen.add(videoId);
    if (_seen.length > _remembered) _seen = _seen.sublist(_seen.length - _remembered);
    await _store.set(_seenKey, jsonEncode(_seen));
  }
}
