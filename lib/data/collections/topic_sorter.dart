import '../recommendations/topic_classifier.dart';
import '../youtube/models.dart';

/// What could go into a collection about one topic.
class TopicProposal {
  const TopicProposal({required this.topicId, required this.videos, this.collectionId});

  final String topicId;
  final List<Video> videos;

  /// The collection that already has the name of the topic.
  final String? collectionId;
}

/// Only an offer: nothing changes until somebody agrees to it.
class SortOffer {
  const SortOffer({this.proposals = const <TopicProposal>[], this.unknown = 0});

  final List<TopicProposal> proposals;

  /// Videos whose words do not tell the topic. They are not guessed at.
  final int unknown;
}

/// A collection of one video is no help to anybody.
const int _fewest = 2;

/// Sorts [videos] by topic. [names] gives the name of a topic, and [existing]
/// the collections by name with the videos in them.
SortOffer offerTopics(
  Iterable<Video> videos, {
  required String Function(String topicId) names,
  Map<String, (String id, Set<String> videoIds)> existing = const <String, (String, Set<String>)>{},
}) {
  final Map<String, Map<String, Video>> byTopic = <String, Map<String, Video>>{};
  final Set<String> unknown = <String>{};
  for (final Video video in videos) {
    final String? topic = TopicClassifier.ofVideo(video);
    if (topic == null) {
      unknown.add(video.id);
    } else {
      (byTopic[topic] ??= <String, Video>{})[video.id] = video;
    }
  }
  final List<TopicProposal> proposals = <TopicProposal>[];
  byTopic.forEach((String topic, Map<String, Video> found) {
    final (String, Set<String>)? there = existing[names(topic).toLowerCase()];
    final List<Video> fresh = <Video>[
      for (final Video v in found.values)
        if (!(there?.$2.contains(v.id) ?? false)) v,
    ];
    if (fresh.length < (there == null ? _fewest : 1)) return;
    proposals.add(TopicProposal(topicId: topic, videos: fresh, collectionId: there?.$1));
  });
  proposals.sort((TopicProposal a, TopicProposal b) => b.videos.length.compareTo(a.videos.length));
  return SortOffer(proposals: proposals, unknown: unknown.length);
}
