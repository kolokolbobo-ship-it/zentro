import '../../core/formatters.dart';

/// Drops impossible publish dates from legacy cached rows (epoch/negative
/// timestamps written for live items before the source switch).
DateTime? cleanPublishedAt(DateTime? date) {
  if (date == null) return null;
  if (date.isBefore(DateTime(2005))) return null;
  if (date.isAfter(DateTime.now().add(const Duration(days: 1)))) return null;
  return date;
}

/// Drops negative counts (live items used -1 for views in some sources).
int? cleanCount(int? value) {
  if (value == null || value < 0) return null;
  return value;
}

class Page<T> {
  const Page({
    required this.items,
    this.nextPageToken,
    this.totalResults,
  });

  final List<T> items;
  final String? nextPageToken;
  final int? totalResults;

  bool get hasMore => nextPageToken != null && nextPageToken!.isNotEmpty;

  Page<R> map<R>(R Function(T value) transform) {
    return Page<R>(
      items: items.map(transform).toList(growable: false),
      nextPageToken: nextPageToken,
      totalResults: totalResults,
    );
  }
}

class Video {
  const Video({
    required this.id,
    required this.title,
    required this.channelId,
    required this.channelTitle,
    this.channelAvatarUrl = '',
    this.description = '',
    this.publishedAt,
    this.thumbnailUrl = '',
    this.duration = Duration.zero,
    this.viewCount,
    this.likeCount,
    this.commentCount,
    this.categoryId,
    this.tags = const <String>[],
    this.liveBroadcastContent = 'none',
    this.defaultAudioLanguage,
  });

  final String id;
  final String title;
  final String description;
  final String channelId;
  final String channelTitle;

  /// Channel avatar as reported by the source item itself (Piped
  /// `uploaderAvatar`, Invidious `authorThumbnails`, YouTube.js author
  /// thumbnails). Not persisted in the videos table; the watch page falls
  /// back to the separately fetched [Channel] avatar when this is empty.
  final String channelAvatarUrl;
  final DateTime? publishedAt;
  final String thumbnailUrl;
  final Duration duration;
  final int? viewCount;
  final int? likeCount;
  final int? commentCount;
  final String? categoryId;
  final List<String> tags;
  final String liveBroadcastContent;
  final String? defaultAudioLanguage;

  bool get isLive => liveBroadcastContent == 'live';
  bool get isUpcoming => liveBroadcastContent == 'upcoming';
  bool get isShort => !isLive && duration > Duration.zero && duration <= const Duration(seconds: 61);

  Video copyWith({
    String? id,
    String? title,
    String? description,
    String? channelId,
    String? channelTitle,
    String? channelAvatarUrl,
    DateTime? publishedAt,
    String? thumbnailUrl,
    Duration? duration,
    int? viewCount,
    int? likeCount,
    int? commentCount,
    String? categoryId,
    List<String>? tags,
    String? liveBroadcastContent,
    String? defaultAudioLanguage,
  }) {
    return Video(
      id: id ?? this.id,
      title: title ?? this.title,
      description: description ?? this.description,
      channelId: channelId ?? this.channelId,
      channelTitle: channelTitle ?? this.channelTitle,
      channelAvatarUrl: channelAvatarUrl ?? this.channelAvatarUrl,
      publishedAt: publishedAt ?? this.publishedAt,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      duration: duration ?? this.duration,
      viewCount: viewCount ?? this.viewCount,
      likeCount: likeCount ?? this.likeCount,
      commentCount: commentCount ?? this.commentCount,
      categoryId: categoryId ?? this.categoryId,
      tags: tags ?? this.tags,
      liveBroadcastContent: liveBroadcastContent ?? this.liveBroadcastContent,
      defaultAudioLanguage: defaultAudioLanguage ?? this.defaultAudioLanguage,
    );
  }

  Map<String, Object?> toDb() => <String, Object?>{
    'id': id,
    'title': title,
    'description': description,
    'channel_id': channelId,
    'channel_title': channelTitle,
    'published_at': publishedAt?.toUtc().toIso8601String(),
    'thumbnail_url': thumbnailUrl,
    'duration_seconds': duration.inSeconds,
    'view_count': viewCount,
    'like_count': likeCount,
    'category_id': categoryId,
    'is_short': isShort ? 1 : 0,
    'updated_at': DateTime.now().millisecondsSinceEpoch,
  };

  factory Video.fromDb(Map<String, Object?> row) {
    // Legacy rows written before the metadata-source switch can carry
    // impossible values (viewCount -1, epoch/0 publish dates from live
    // items). Sanitize on read so the UI never renders them.
    final DateTime? rawPublished = DateTime.tryParse((row['published_at'] as String?) ?? '');
    final int? rawViews = row['view_count'] as int?;
    final int? rawLikes = row['like_count'] as int?;
    final int rawDuration = (row['duration_seconds'] as int?) ?? 0;
    return Video(
      id: row['id'] as String,
      title: row['title'] as String,
      description: (row['description'] as String?) ?? '',
      channelId: (row['channel_id'] as String?) ?? '',
      channelTitle: (row['channel_title'] as String?) ?? '',
      publishedAt: cleanPublishedAt(rawPublished),
      thumbnailUrl: (row['thumbnail_url'] as String?) ?? '',
      duration: Duration(seconds: rawDuration < 0 ? 0 : rawDuration),
      viewCount: cleanCount(rawViews),
      likeCount: cleanCount(rawLikes),
      categoryId: row['category_id'] as String?,
      liveBroadcastContent: 'none',
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'title': title,
    'description': description,
    'channelId': channelId,
    'channelTitle': channelTitle,
    'channelAvatarUrl': channelAvatarUrl,
    'publishedAt': publishedAt?.toUtc().toIso8601String(),
    'thumbnailUrl': thumbnailUrl,
    'duration': duration.inSeconds,
    'viewCount': viewCount,
    'likeCount': likeCount,
    'commentCount': commentCount,
    'categoryId': categoryId,
    'tags': tags,
    'liveBroadcastContent': liveBroadcastContent,
    'defaultAudioLanguage': defaultAudioLanguage,
  };

  factory Video.fromJson(Map<String, dynamic> json) {
    int? asInt(Object? value) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      return null;
    }

    return Video(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      channelId: (json['channelId'] as String?) ?? '',
      channelTitle: (json['channelTitle'] as String?) ?? '',
      channelAvatarUrl: (json['channelAvatarUrl'] as String?) ?? '',
      publishedAt: cleanPublishedAt(DateTime.tryParse((json['publishedAt'] as String?) ?? '')),
      thumbnailUrl: (json['thumbnailUrl'] as String?) ?? '',
      duration: Duration(seconds: (asInt(json['duration']) ?? 0) < 0 ? 0 : (asInt(json['duration']) ?? 0)),
      viewCount: cleanCount(asInt(json['viewCount'])),
      likeCount: cleanCount(asInt(json['likeCount'])),
      commentCount: cleanCount(asInt(json['commentCount'])),
      categoryId: json['categoryId'] as String?,
      tags: (json['tags'] is List)
          ? (json['tags'] as List).whereType<String>().toList(growable: false)
          : const <String>[],
      liveBroadcastContent: (json['liveBroadcastContent'] as String?) ?? 'none',
      defaultAudioLanguage: json['defaultAudioLanguage'] as String?,
    );
  }
}

class Channel {
  const Channel({
    required this.id,
    required this.title,
    this.description = '',
    this.customUrl,
    this.avatarUrl = '',
    this.bannerUrl = '',
    this.subscriberCount,
    this.hiddenSubscriberCount = false,
    this.videoCount,
    this.uploadsPlaylistId,
    this.publishedAt,
    this.country,
  });

  final String id;
  final String title;
  final String description;
  final String? customUrl;
  final String avatarUrl;
  final String bannerUrl;
  final int? subscriberCount;
  final bool hiddenSubscriberCount;
  final int? videoCount;
  final String? uploadsPlaylistId;
  final DateTime? publishedAt;
  final String? country;

  String get handle {
    if (customUrl != null && customUrl!.isNotEmpty) {
      return customUrl!.startsWith('@') ? customUrl! : '@$customUrl';
    }
    return '';
  }

  String get subscriberLabel {
    if (hiddenSubscriberCount) return 'Subscribers hidden';
    if (subscriberCount == null) return '';
    return '${compactCount(subscriberCount)} subscribers';
  }

  String get videoCountLabel =>
      videoCount == null ? '' : '${compactCount(videoCount)} videos';

  Map<String, Object?> toDb() => <String, Object?>{
    'id': id,
    'title': title,
    'description': description,
    'avatar_url': avatarUrl,
    'banner_url': bannerUrl,
    'subscriber_count': subscriberCount,
    'video_count': videoCount,
    'uploads_playlist_id': uploadsPlaylistId,
    'updated_at': DateTime.now().millisecondsSinceEpoch,
  };

  factory Channel.fromDb(Map<String, Object?> row) {
    return Channel(
      id: row['id'] as String,
      title: (row['title'] as String?) ?? '',
      description: (row['description'] as String?) ?? '',
      avatarUrl: (row['avatar_url'] as String?) ?? '',
      bannerUrl: (row['banner_url'] as String?) ?? '',
      subscriberCount: row['subscriber_count'] as int?,
      videoCount: row['video_count'] as int?,
      uploadsPlaylistId: row['uploads_playlist_id'] as String?,
    );
  }
}

class Playlist {
  const Playlist({
    required this.id,
    required this.title,
    this.description = '',
    this.channelId = '',
    this.channelTitle = '',
    this.thumbnailUrl = '',
    this.itemCount,
    this.publishedAt,
  });

  final String id;
  final String title;
  final String description;
  final String channelId;
  final String channelTitle;
  final String thumbnailUrl;
  final int? itemCount;
  final DateTime? publishedAt;
}

class VideoCategory {
  const VideoCategory({required this.id, required this.title});

  final String id;
  final String title;
}

class ChannelSection {
  const ChannelSection({
    required this.videos,
    this.nextPageToken,
  });

  final List<Video> videos;
  final String? nextPageToken;
}

class LocalPlaylist {
  const LocalPlaylist({
    required this.id,
    required this.name,
    this.description = '',
    this.isSystem = false,
    this.createdAt,
    this.updatedAt,
    this.itemCount = 0,
    this.thumbnailUrl = '',
  });

  final String id;
  final String name;
  final String description;
  final bool isSystem;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final int itemCount;
  final String thumbnailUrl;
}

class HistoryEntry {
  const HistoryEntry({
    required this.video,
    required this.position,
    required this.duration,
    required this.watchedAt,
    this.playCount = 1,
  });

  final Video video;
  final Duration position;
  final Duration duration;
  final DateTime watchedAt;

  /// How many times this video was opened (rewatches feed recommendations).
  final int playCount;

  double get progress {
    if (duration.inMilliseconds <= 0) return 0;
    return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }

  bool get isNearlyFinished => progress >= 0.95;
}

enum SearchKind { videos, channels, playlists }

enum SearchSort { relevance, date, views }

enum SearchDateFilter { any, hour, today, week, month, year }

enum SearchDurationFilter { any, short, medium, long }

class SearchQuery {
  const SearchQuery({
    required this.text,
    this.kind = SearchKind.videos,
    this.sort = SearchSort.relevance,
    this.date = SearchDateFilter.any,
    this.duration = SearchDurationFilter.any,
  });

  final String text;
  final SearchKind kind;
  final SearchSort sort;
  final SearchDateFilter date;
  final SearchDurationFilter duration;

  bool get isEmpty => text.trim().isEmpty;

  SearchQuery copyWith({
    String? text,
    SearchKind? kind,
    SearchSort? sort,
    SearchDateFilter? date,
    SearchDurationFilter? duration,
  }) {
    return SearchQuery(
      text: text ?? this.text,
      kind: kind ?? this.kind,
      sort: sort ?? this.sort,
      date: date ?? this.date,
      duration: duration ?? this.duration,
    );
  }

  Map<String, String> toParams() {
    final Map<String, String> params = <String, String>{
      'part': 'snippet',
      'type': kind.name,
      'q': text.trim(),
      'maxResults': '24',
    };
    switch (sort) {
      case SearchSort.relevance:
        params['order'] = 'relevance';
      case SearchSort.date:
        params['order'] = 'date';
      case SearchSort.views:
        params['order'] = 'viewCount';
    }
    if (date != SearchDateFilter.any) {
      params['publishedAfter'] = _publishedAfter().toUtc().toIso8601String();
    }
    if (kind == SearchKind.videos && duration != SearchDurationFilter.any) {
      params['videoDuration'] = duration.name;
    }
    return params;
  }

  DateTime _publishedAfter() {
    final DateTime now = DateTime.now();
    return switch (date) {
      SearchDateFilter.any => now,
      SearchDateFilter.hour => now.subtract(const Duration(hours: 1)),
      SearchDateFilter.today => DateTime(now.year, now.month, now.day),
      SearchDateFilter.week => now.subtract(const Duration(days: 7)),
      SearchDateFilter.month => now.subtract(const Duration(days: 30)),
      SearchDateFilter.year => now.subtract(const Duration(days: 365)),
    };
  }
}
