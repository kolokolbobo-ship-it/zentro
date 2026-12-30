import '../youtube/models.dart';

class Comment {
  const Comment({required this.id, required this.text, required this.author, this.avatarUrl = '', this.likes, this.publishedAt});

  final String id;
  final String text;
  final String author;
  final String avatarUrl;
  final int? likes;
  final DateTime? publishedAt;
}

/// Where upright videos of up to three minutes come from.
///
/// YouTube marks them itself: its search has a filter for them and channels a
/// tab. It tells neither the length nor the shape there, so the shape is looked
/// at once more before a video is shown, see `VerticalPlayers`.
abstract interface class VerticalSource {
  Future<Page<Video>> verticalSearch(String text, {required String regionCode, String? pageToken});

  /// Newest first.
  Future<Page<Video>> verticalOfChannel(String channelId, {String? pageToken});

  /// Fails for a video that has none.
  Future<Page<Comment>> comments(String videoId, {String? pageToken});
}
