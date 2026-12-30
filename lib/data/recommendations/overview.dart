import 'dart:math' as math;

import '../repositories/catalog_repository.dart';
import '../repositories/library_repository.dart';
import '../settings/app_settings.dart';
import '../youtube/models.dart';
import 'interest_profile.dart';
import 'topic_classifier.dart';

/// Why a video is in the overview. Shown under it.
enum OverviewReason {
  /// A topic the person has not watched here.
  newTopic,

  /// A channel they have not watched, on a topic they do.
  newChannel,

  /// They asked for more of this topic or channel.
  asked,

  /// Nothing is known about the person yet.
  start,

  /// No topic is known either.
  popular,
}

class OverviewItem {
  const OverviewItem(this.video, this.reason, {this.topic});

  final Video video;
  final OverviewReason reason;

  /// One of [TopicClassifier.topicIds]. Null for a channel that was asked for.
  final String? topic;
}

/// Videos that may be shown for one reason, and how often next to the others.
class OverviewPool {
  const OverviewPool(this.reason, this.topic, this.videos, this.weight);

  final OverviewReason reason;
  final String? topic;
  final List<Video> videos;
  final double weight;
}

/// Takes from [pools] in turn, by weight, so that no topic fills the page.
/// Nothing that is [excluded] ever gets through; [familiar] channels do only
/// when the page would be empty without them.
List<OverviewItem> pickOverview({
  required List<OverviewPool> pools,
  required bool Function(Video video, String? topic) excluded,
  required Set<String> familiar,
  int limit = 40,
}) {
  List<OverviewItem> pick({required bool strict}) {
    final List<OverviewItem> result = <OverviewItem>[];
    final Set<String> seen = <String>{};
    final Map<String, int> perChannel = <String, int>{};
    final List<Iterator<Video>> sources = <Iterator<Video>>[for (final OverviewPool p in pools) p.videos.iterator];
    final List<double> credit = List<double>.filled(pools.length, 0);
    final Set<int> open = <int>{for (int i = 0; i < pools.length; i++) i};

    Video? next(int index) {
      final OverviewPool pool = pools[index];
      while (sources[index].moveNext()) {
        final Video v = sources[index].current;
        if (v.isShort || v.title.isEmpty || seen.contains(v.id) || excluded(v, pool.topic)) continue;
        if (strict && pool.reason != OverviewReason.asked && familiar.contains(v.channelId)) continue;
        if (strict && v.channelId.isNotEmpty && (perChannel[v.channelId] ?? 0) >= 2) continue;
        return v;
      }
      return null;
    }

    while (result.length < limit && open.isNotEmpty) {
      double total = 0;
      for (final int i in open) {
        credit[i] += pools[i].weight;
        total += pools[i].weight;
      }
      final int best = open.reduce((int a, int b) => credit[b] > credit[a] ? b : a);
      credit[best] -= total;
      final Video? video = next(best);
      if (video == null) {
        open.remove(best);
        continue;
      }
      seen.add(video.id);
      perChannel[video.channelId] = (perChannel[video.channelId] ?? 0) + 1;
      result.add(OverviewItem(video, pools[best].reason, topic: pools[best].topic));
    }
    return result;
  }

  final List<OverviewItem> fresh = pick(strict: true);
  return fresh.isNotEmpty ? fresh : pick(strict: false);
}

/// A topic is left out after this many "not interested" more than "more".
const double _tired = -3;

/// What the usual feed does not show: topics and channels that were not
/// watched here. Works without any history too.
Future<List<OverviewItem>> buildOverview({
  required CatalogRepository catalog,
  required LibraryRepository library,
  required AppSettings settings,
  required DateTime now,
}) async {
  final Set<String> hidden = <String>{
    ...await library.watchedVideoIds(),
    ...await library.dismissedVideoIds(),
    ...await library.likedVideoIds(),
  };
  final Set<String> blocked = <String>{
    for (final String id in await library.blockedCategoryIds()) ...<String>[id, ?TopicClassifier.known(id)],
  };

  // The answers given here are kept apart: a topic asked for is still new.
  final Map<(InterestKind, String), double> answers = <(InterestKind, String), double>{};
  final Set<String> knownTopics = <String>{};
  final Set<String> knownChannels = <String>{};
  if (settings.personalization) {
    final List<InterestSeed> seeds = await library.interestSeeds();
    for (final InterestSeed s in seeds) {
      if (s.createdAt.millisecondsSinceEpoch <= settings.recommendationResetAtMs) continue;
      if (s.source == InterestSeed.sourceOverview) {
        answers[(s.kind, s.key)] = s.weight;
      } else if (s.kind == InterestKind.topic) {
        knownTopics.add(s.key);
      } else {
        knownChannels.add(s.key);
      }
    }
    void learn(Video v, DateTime at) {
      if (at.millisecondsSinceEpoch <= settings.recommendationResetAtMs) return;
      if (TopicClassifier.ofVideo(v) case final String topic) knownTopics.add(topic);
      knownChannels.add(v.channelId);
    }

    for (final HistoryEntry e in await library.history(limit: 300)) {
      learn(e.video, e.watchedAt);
    }
    for (final (Video v, DateTime at) in await library.likedWithTimes()) {
      learn(v, at);
    }
    for (final Channel c in await library.subscriptions()) {
      knownChannels.add(c.id);
    }
  }
  final bool isNew = knownTopics.isEmpty && knownChannels.isEmpty;

  double answer(InterestKind kind, String key) => answers[(kind, key)] ?? 0;

  Object? failure;
  Future<List<Video>> load(Future<List<Video>> source) async {
    try {
      return await source.timeout(const Duration(seconds: 7));
    } catch (e) {
      failure ??= e;
      return const <Video>[];
    }
  }

  // The order changes from day to day, not from one look to the next.
  final List<String> topics = <String>[
    for (final String id in TopicClassifier.topicIds)
      if (!blocked.contains(id) && answer(InterestKind.topic, id) > _tired) id,
  ]..shuffle(math.Random(now.year * 1000 + now.month * 40 + now.day));
  final List<String> askedChannels = <String>[
    for (final MapEntry<(InterestKind, String), double> e in answers.entries)
      if (e.key.$1 == InterestKind.channel && e.value > 0) e.key.$2,
  ];
  final List<List<Video>> videos = await Future.wait(<Future<List<Video>>>[
    for (final String id in topics)
      load(catalog.popular(regionCode: settings.regionCode, categoryId: id).then((Page<Video> p) => p.items)),
    for (final String id in askedChannels.take(4)) load(catalog.recentUploads(id)),
  ]);

  final List<OverviewPool> pools = <OverviewPool>[
    for (final (int i, String id) in topics.indexed)
      OverviewPool(
        answer(InterestKind.topic, id) > 0
            ? OverviewReason.asked
            : isNew
            ? OverviewReason.start
            : knownTopics.contains(id)
            ? OverviewReason.newChannel
            : OverviewReason.newTopic,
        id,
        videos[i],
        (knownTopics.contains(id) ? 0.4 : 1) * math.pow(1.7, answer(InterestKind.topic, id)).toDouble(),
      ),
    for (int i = topics.length; i < videos.length; i++) OverviewPool(OverviewReason.asked, null, videos[i], 0.7),
  ];

  bool excluded(Video v, String? topic) {
    if (hidden.contains(v.id) || answer(InterestKind.channel, v.channelId) < 0) return true;
    // A video on a page of one topic can plainly be about another.
    final String? own = TopicClassifier.ofVideo(v);
    return blocked.contains(v.categoryId) || blocked.contains(own) || blocked.contains(topic) ||
        (own != null && answer(InterestKind.topic, own) <= _tired);
  }

  final List<OverviewItem> items = pickOverview(pools: pools, excluded: excluded, familiar: knownChannels);
  if (items.isNotEmpty) return items;

  final List<Video> trending = await load(
    catalog.popular(regionCode: settings.regionCode).then((Page<Video> p) => p.items),
  );
  final List<OverviewItem> rest = pickOverview(
    pools: <OverviewPool>[OverviewPool(OverviewReason.popular, null, trending, 1)],
    excluded: excluded,
    familiar: knownChannels,
  );
  // Without a connection the page says so instead of looking empty.
  if (rest.isEmpty && failure != null) throw failure!;
  return rest;
}

/// [before] stays where it is, as far as it may still be shown, and what
/// changed follows. A page must not jump under the finger.
List<OverviewItem> keepPlace(List<OverviewItem> before, List<OverviewItem> now) {
  final Set<String> kept = <String>{for (final OverviewItem i in before) i.video.id};
  return <OverviewItem>[...before, for (final OverviewItem i in now) if (!kept.contains(i.video.id)) i];
}
