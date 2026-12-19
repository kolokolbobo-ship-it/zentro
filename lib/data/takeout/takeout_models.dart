/// What was found in a Google Takeout archive. Plain data only, so it can be
/// handed back from the parsing isolate.
library;

/// Why an archive could not be read at all.
enum TakeoutError {
  /// Not a ZIP (or a single export file) we understand.
  unsupportedFormat,

  /// A .tgz export; Takeout can produce ZIP instead.
  tgzArchive,

  /// The archive is cut off or broken.
  damaged,

  /// Password-protected ZIP.
  encrypted,

  /// Readable, but there is no YouTube data inside.
  noYouTubeData,

  /// The file could not be opened.
  unreadable,
}

class TakeoutException implements Exception {
  const TakeoutException(this.error, [this.detail]);

  final TakeoutError error;
  final String? detail;

  @override
  String toString() => 'TakeoutException($error${detail == null ? '' : ', $detail'})';
}

enum TakeoutPhase { opening, reading, analyzing }

class TakeoutProgress {
  const TakeoutProgress(this.phase, {this.filesDone = 0, this.filesTotal = 0, this.records = 0});

  final TakeoutPhase phase;
  final int filesDone;
  final int filesTotal;
  final int records;
}

/// One distinct video from the watch history, however often it was watched.
class TakeoutVideo {
  TakeoutVideo({
    required this.id,
    this.title = '',
    this.channelId = '',
    this.channelTitle = '',
    this.lastWatched,
    this.count = 0,
    this.isShort = false,
    this.isMusic = false,
  });

  final String id;
  String title;
  String channelId;
  String channelTitle;

  /// Null when the export carried no readable date.
  DateTime? lastWatched;
  int count;
  bool isShort;
  bool isMusic;
}

class TakeoutSearch {
  TakeoutSearch(this.query, {this.count = 0, this.lastUsed});

  final String query;
  int count;
  DateTime? lastUsed;
}

class TakeoutPlaylistItem {
  const TakeoutPlaylistItem(this.videoId, [this.addedAt]);

  final String videoId;
  final DateTime? addedAt;
}

enum TakeoutPlaylistRole { regular, watchLater, liked }

class TakeoutPlaylist {
  TakeoutPlaylist({
    required this.name,
    required this.items,
    this.youtubeId = '',
    this.role = TakeoutPlaylistRole.regular,
  });

  String name;
  String youtubeId;
  TakeoutPlaylistRole role;
  final List<TakeoutPlaylistItem> items;
}

/// How much the profile can be trusted. Shown to the user as is.
enum TakeoutConfidence { none, low, medium, good }

class TakeoutInterest {
  const TakeoutInterest({
    required this.key,
    required this.title,
    required this.weight,
    required this.signals,
  });

  final String key;
  final String title;
  final double weight;
  final int signals;
}

class TakeoutAnalysis {
  const TakeoutAnalysis({
    required this.confidence,
    required this.channels,
    required this.topics,
    required this.classifiedVideos,
    required this.videosWithChannel,
    required this.regularVideos,
    required this.shorts,
    required this.music,
    this.firstWatched,
    this.lastWatched,
  });

  final TakeoutConfidence confidence;
  final List<TakeoutInterest> channels;
  final List<TakeoutInterest> topics;

  /// Videos whose topic could be read from the title or channel name.
  final int classifiedVideos;
  final int videosWithChannel;
  final int regularVideos;
  final int shorts;
  final int music;
  final DateTime? firstWatched;
  final DateTime? lastWatched;
}

class TakeoutData {
  TakeoutData();

  final Map<String, TakeoutVideo> videos = <String, TakeoutVideo>{};
  final Map<String, TakeoutSearch> searches = <String, TakeoutSearch>{};

  /// channelId -> name.
  final Map<String, String> subscriptions = <String, String>{};
  final List<TakeoutPlaylist> playlists = <TakeoutPlaylist>[];

  int records = 0;
  int adsSkipped = 0;

  /// Removed or private videos: the export has no title or link for them.
  int unavailableSkipped = 0;
  int undated = 0;

  /// Files that were present but broken or not parseable.
  final List<String> damagedFiles = <String>[];
  bool usedHtmlHistory = false;
  bool hasWatchHistory = false;
  bool hasSearchHistory = false;
  bool hasSubscriptions = false;

  late TakeoutAnalysis analysis;

  List<TakeoutPlaylist> get regularPlaylists => playlists
      .where((TakeoutPlaylist p) => p.role != TakeoutPlaylistRole.liked)
      .toList(growable: false);

  List<TakeoutPlaylistItem> get liked => <TakeoutPlaylistItem>[
    for (final TakeoutPlaylist p in playlists)
      if (p.role == TakeoutPlaylistRole.liked) ...p.items,
  ];

  bool get isEmpty => videos.isEmpty && searches.isEmpty && subscriptions.isEmpty && playlists.isEmpty;
}
