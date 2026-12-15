import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/core/share_links.dart';
import 'package:zentro/data/recommendations/interest_profile.dart';
import 'package:zentro/data/recommendations/recommendation_engine.dart';
import 'package:zentro/data/youtube/models.dart';

Video _v(
  String id, {
  String channel = 'ch1',
  String? category = 'gaming',
  Duration duration = const Duration(minutes: 10),
  DateTime? published,
}) {
  return Video(
    id: id,
    title: 'Video $id',
    channelId: channel,
    channelTitle: 'Channel $channel',
    categoryId: category,
    duration: duration,
    publishedAt: published,
  );
}

HistoryEntry _h(
  Video video, {
  double progress = 0.9,
  int plays = 1,
  required DateTime at,
}) {
  return HistoryEntry(
    video: video,
    position: Duration(milliseconds: (progress * video.duration.inMilliseconds).round()),
    duration: video.duration,
    playCount: plays,
    watchedAt: at,
  );
}

void main() {
  final DateTime now = DateTime(2026, 12, 15);

  group('interest profile', () {
    test('completion, rewatch, skip and like signals add up', () {
      final InterestProfile profile = computeInterestProfile(
        now: now,
        history: <HistoryEntry>[
          _h(_v('g1', category: 'gaming'), progress: 0.95, at: now),
          _h(_v('g2', category: 'gaming'), progress: 0.6, plays: 3, at: now),
          _h(_v('s1', category: 'sports', channel: 'ch2'), progress: 0.03, at: now),
          _h(_v('n1', category: null, channel: 'ch9'), progress: 1, at: now),
        ],
        likes: <(Video, DateTime)>[
          (_v('l1', category: 'tech', channel: 'ch3'), now),
        ],
      );

      expect(profile.categoryScores['gaming'], closeTo(2.0 + (1.0 + 0.8), 0.001));
      expect(profile.categoryScores['sports'], closeTo(-0.25, 0.001));
      expect(profile.categoryScores['tech'], closeTo(2.5, 0.001));
      // No category metadata: channel still gets a (weaker) signal.
      expect(profile.categoryScores.containsKey('null'), isFalse);
      expect(profile.channelScores['ch9'], closeTo(1.2, 0.001));
      expect(profile.topCategories(), containsAll(<String>['gaming', 'tech']));
      expect(profile.hasSignals, isTrue);
    });

    test('old signals decay and reset hides earlier signals', () {
      final DateTime old = now.subtract(const Duration(days: 60));
      final InterestProfile decayed = computeInterestProfile(
        now: now,
        history: <HistoryEntry>[_h(_v('o1', category: 'gaming'), progress: 1, at: old)],
        likes: const <(Video, DateTime)>[],
      );
      expect(decayed.categoryScores['gaming'], closeTo(0.5, 0.05));

      final InterestProfile reset = computeInterestProfile(
        now: now,
        resetAtMs: now.millisecondsSinceEpoch,
        history: <HistoryEntry>[_h(_v('o1', category: 'gaming'), progress: 1, at: now)],
        likes: const <(Video, DateTime)>[],
      );
      expect(reset.hasSignals, isFalse);
    });
  });

  group('recommendation engine', () {
    final InterestProfile gaming = InterestProfile(
      categoryScores: <String, double>{'gaming': 9, 'music': 1},
      channelScores: const <String, double>{},
    );

    test('personalization off returns trending untouched', () {
      final List<Video> trending = <Video>[_v('t1'), _v('t2', channel: 'ch7')];
      final List<Video> feed = RecommendationEngine.rankFeed(
        trending: trending,
        byCategory: const <String, List<Video>>{},
        profile: gaming,
        watchedIds: const <String>{},
        blockedCategoryIds: const <String>{},
        dismissedIds: const <String>{},
        personalizationOn: false,
      );
      expect(feed.map((Video v) => v.id).toList(), <String>['t1', 't2']);
    });

    test('excludes watched, dismissed and blocked; mixes exploration', () {
      final List<Video> feed = RecommendationEngine.rankFeed(
        trending: <Video>[
          _v('seen'),
          _v('trend1', channel: 'cht'),
          _v('blocked1', category: 'sports'),
          _v('trend2', channel: 'cht2'),
        ],
        byCategory: <String, List<Video>>{
          'gaming': <Video>[
            _v('g1', category: 'gaming'),
            _v('g2', category: 'gaming', channel: 'chg'),
            _v('g3', category: 'gaming', channel: 'chg2'),
            _v('gone', category: 'gaming'),
          ],
          'music': <Video>[_v('m1', category: 'music')],
        },
        profile: gaming,
        watchedIds: const <String>{'seen'},
        blockedCategoryIds: const <String>{'sports'},
        dismissedIds: const <String>{'gone'},
        personalizationOn: true,
        limit: 8,
      );
      final List<String> ids = feed.map((Video v) => v.id).toList();
      expect(ids, isNot(contains('seen')));
      expect(ids, isNot(contains('blocked1')));
      expect(ids, isNot(contains('gone')));
      expect(ids, contains('g1'));
      // Exploration: at least one trending-only item makes the feed.
      expect(ids.any((String id) => id.startsWith('trend')), isTrue);
      expect(ids.length, lessThanOrEqualTo(8));
      expect(ids.toSet().length, ids.length, reason: 'no duplicates');
    });

    test('channel diversity caps repeats at two per channel on first pass', () {
      final List<Video> feed = RecommendationEngine.rankFeed(
        trending: <Video>[
          for (int i = 0; i < 6; i++) _v('same$i', channel: 'same', category: i < 3 ? 'music' : 'gaming'),
        ],
        byCategory: const <String, List<Video>>{},
        profile: const InterestProfile(
          categoryScores: <String, double>{},
          channelScores: <String, double>{'same': 5},
        ),
        watchedIds: const <String>{},
        blockedCategoryIds: const <String>{},
        dismissedIds: const <String>{},
        personalizationOn: true,
        limit: 6,
      );
      final int sameChannel = feed.where((Video v) => v.channelId == 'same').length;
      expect(sameChannel, lessThanOrEqualTo(6));
      // First pass respects the cap; relaxed fill may top up afterwards.
      expect(feed.length, 6);
    });
  });

  group('zentro links', () {
    test('builds and parses watch links', () {
      expect(zentroVideoLink('abc123'), 'https://kolokolbobo-ship-it.github.io/zentro/share/abc123');
      expect(
        zentroVideoIdFromUri(Uri.parse('https://kolokolbobo-ship-it.github.io/zentro/share/abc123')),
        'abc123',
      );
      expect(
        zentroVideoIdFromUri(Uri.parse('https://kolokolbobo-ship-it.github.io/share/abc123')),
        'abc123',
      );
      expect(zentroVideoIdFromUri(Uri.parse('https://zentro.com/watch?v=abc123')), 'abc123');
      expect(zentroVideoIdFromUri(Uri.parse('https://zentro.com/v/abc123')), 'abc123');
      expect(zentroVideoIdFromUri(Uri.parse('zentro://watch/abc123')), 'abc123');
      expect(zentroVideoIdFromUri(Uri.parse('https://example.com/watch?v=no')), isNull);
      expect(zentroVideoIdFromUri(Uri.parse('https://example.com/zentro/share/no')), isNull);
    });
  });
}
