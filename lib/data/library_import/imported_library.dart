/// A library read from somewhere else, before it is written into Zentro.
library;

class ImportedVideo {
  ImportedVideo({
    required this.id,
    this.title = '',
    this.channelId = '',
    this.channelTitle = '',
    this.lastWatched,
    this.count = 0,
  });

  final String id;
  final String title;
  final String channelId;
  final String channelTitle;

  /// Null when it was not watched, or nobody knows when.
  DateTime? lastWatched;
  int count;
}

class ImportedPlaylistItem {
  const ImportedPlaylistItem(this.videoId, [this.addedAt]);

  final String videoId;
  final DateTime? addedAt;
}

enum ImportedPlaylistRole { regular, watchLater, liked }

class ImportedPlaylist {
  const ImportedPlaylist({
    required this.name,
    required this.items,
    required this.youtubeId,
    this.role = ImportedPlaylistRole.regular,
  });

  final String name;
  final String youtubeId;
  final ImportedPlaylistRole role;
  final List<ImportedPlaylistItem> items;
}

/// How much the interests can be trusted. Shown to the user as is.
enum ImportConfidence { none, low, medium, good }

class ImportedInterest {
  const ImportedInterest({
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

class ImportAnalysis {
  const ImportAnalysis({required this.confidence, required this.channels, required this.topics});

  final ImportConfidence confidence;
  final List<ImportedInterest> channels;
  final List<ImportedInterest> topics;
}

class ImportedLibrary {
  final Map<String, ImportedVideo> videos = <String, ImportedVideo>{};

  /// channelId -> name.
  final Map<String, String> subscriptions = <String, String>{};
  final List<ImportedPlaylist> playlists = <ImportedPlaylist>[];

  /// Some of it could not be read; the rest is still worth having.
  bool partial = false;

  late ImportAnalysis analysis;

  List<ImportedPlaylistItem> get liked => <ImportedPlaylistItem>[
    for (final ImportedPlaylist p in playlists)
      if (p.role == ImportedPlaylistRole.liked) ...p.items,
  ];
}
