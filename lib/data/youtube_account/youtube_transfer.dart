import 'dart:convert';

import '../library_import/import_control.dart';
import '../local/app_database.dart';
import '../library_import/import_analysis.dart';
import '../library_import/imported_library.dart';
import '../youtube/models.dart';
import 'youtube_pages.dart';
import 'youtube_session.dart';

/// Which part of the account is being read.
enum YouTubePart { feed, subscriptions, history, likes, watchLater, playlists }

/// Takes over what YouTube knows about the person: the recommendations of
/// their home page, and the library those grew from.
class YouTubeTransfer {
  YouTubeTransfer(this._database, this._session);

  final AppDatabase _database;
  final YouTubeSession _session;

  static const String _feedKey = 'youtube:home:v1';

  /// After this the old recommendations are no longer worth showing.
  static const Duration _feedLife = Duration(days: 14);

  // YouTube gives about 30 to 100 entries a page.
  static const Map<YouTubePart, int> _pages = <YouTubePart, int>{
    YouTubePart.feed: 4,
    YouTubePart.subscriptions: 15,
    YouTubePart.history: 12,
    YouTubePart.likes: 5,
    YouTubePart.watchLater: 5,
  };
  static const int _maxPlaylists = 40;
  static const int _playlistPages = 3;

  Future<List<YouTubePage>> _read(
    String id,
    int limit, {
    required String language,
    bool list = false,
    ImportCancelToken? cancel,
    DateTime? now,
  }) async {
    final List<YouTubePage> pages = <YouTubePage>[];
    String? next;
    for (int i = 0; i < limit; i++) {
      cancel?.throwIfCancelled();
      final Map<String, dynamic> json;
      try {
        json = await _session.browse(id: next == null ? id : null, continuation: next, language: language);
      } on YouTubeSessionException catch (error) {
        // What has arrived so far is still worth having.
        if (pages.isEmpty || error.error != YouTubeSessionError.unreachable) rethrow;
        break;
      }
      final YouTubePage page = YouTubePage.read(json, list: list, now: now, day: pages.lastOrNull?.day);
      if (page.signedOut) throw const YouTubeSessionException(YouTubeSessionError.signedOut);
      pages.add(page);
      if (page.next == null || page.next == next) break;
      next = page.next;
    }
    return pages;
  }

  static List<YouTubeEntry> _entries(List<YouTubePage> pages) => <YouTubeEntry>[
    for (final YouTubePage page in pages) ...page.videos,
  ];

  /// The recommendations of the person's own home page, best first. An empty
  /// answer is possible: YouTube shows nothing while its history is off.
  Future<int> refreshFeed({required String language, bool Function()? stillWanted}) async {
    final Map<String, Video> videos = <String, Video>{
      for (final YouTubeEntry e in _entries(
        await _read('FEwhat_to_watch', _pages[YouTubePart.feed]!, language: language),
      ))
        e.video.id: e.video,
    };
    if (videos.isEmpty) return 0;
    await _database.videos.upsertAll(videos.values.toList());
    // Nobody wants the feed of an account that was disconnected meanwhile.
    if (stillWanted != null && !stillWanted()) return 0;
    await _database.cache.write(
      _feedKey,
      jsonEncode(<Map<String, Object?>>[for (final Video v in videos.values) v.toJson()]),
      ttl: _feedLife,
    );
    return videos.length;
  }

  /// What [refreshFeed] brought last time. Never asks the network.
  static Future<List<Video>> feed(AppDatabase database) async {
    final String? saved = await database.cache.read(_feedKey);
    if (saved == null) return const <Video>[];
    try {
      return <Video>[
        for (final Object? v in jsonDecode(saved) as List<dynamic>)
          Video.fromJson((v! as Map<dynamic, dynamic>).cast<String, dynamic>()),
      ];
    } catch (_) {
      await database.cache.delete(_feedKey);
      return const <Video>[];
    }
  }

  Future<void> forgetFeed() => _database.cache.delete(_feedKey);

  /// Reads the library of the account. Nothing is written here.
  Future<ImportedLibrary> library({
    required String language,
    required ImportCancelToken cancel,
    void Function(YouTubePart part)? onPart,
    DateTime? now,
  }) async {
    final DateTime time = now ?? DateTime.now();
    final ImportedLibrary data = ImportedLibrary();

    void known(Video v) => data.videos.putIfAbsent(
      v.id,
      () => ImportedVideo(id: v.id, title: v.title, channelId: v.channelId, channelTitle: v.channelTitle, count: 1),
    );

    /// A list the account does not have is no reason to stop.
    Future<List<YouTubePage>> part(
      YouTubePart part,
      String id, {
      int? pages,
      String? titles,
      bool list = false,
    }) async {
      onPart?.call(part);
      try {
        return await _read(
          id,
          pages ?? _pages[part]!,
          language: titles ?? language,
          list: list,
          cancel: cancel,
          now: time,
        );
      } on YouTubeSessionException catch (error) {
        if (error.error != YouTubeSessionError.unreachable) rethrow;
        data.partial = true;
        return const <YouTubePage>[];
      }
    }

    for (final YouTubePage page in await part(YouTubePart.subscriptions, 'FEchannels')) {
      data.subscriptions.addAll(page.channels);
    }

    // In English the headings with the days can be read.
    final List<YouTubeEntry> history = _entries(await part(YouTubePart.history, 'FEhistory', titles: 'en'));
    for (final (int i, YouTubeEntry e) in history.indexed) {
      final ImportedVideo? seen = data.videos[e.video.id];
      if (seen != null) {
        seen.count++;
        continue;
      }
      known(e.video);
      final DateTime? day = e.day;
      if (day == null) continue;
      // YouTube names the day, not the hour. The order inside it is kept.
      final DateTime end = day.add(const Duration(hours: 23));
      data.videos[e.video.id]!.lastWatched = (end.isAfter(time) ? time : end).subtract(Duration(seconds: i));
    }

    final Map<String, ({YouTubePart part, ImportedPlaylistRole role, String name})> lists =
        <String, ({YouTubePart part, ImportedPlaylistRole role, String name})>{
          'LL': (part: YouTubePart.likes, role: ImportedPlaylistRole.liked, name: ''),
          'WL': (part: YouTubePart.watchLater, role: ImportedPlaylistRole.watchLater, name: ''),
        };
    for (final YouTubePage page in await part(YouTubePart.playlists, 'FEplaylist_aggregation', pages: 3)) {
      for (final MapEntry<String, String> p in page.playlists.entries.take(_maxPlaylists)) {
        lists[p.key] = (part: YouTubePart.playlists, role: ImportedPlaylistRole.regular, name: p.value);
      }
    }
    for (final MapEntry<String, ({YouTubePart part, ImportedPlaylistRole role, String name})> l in lists.entries) {
      final List<YouTubeEntry> entries = _entries(
        await part(l.value.part, 'VL${l.key}', pages: _pages[l.value.part] ?? _playlistPages, list: true),
      );
      // Liked and saved videos say about as much as watched ones.
      entries.map((YouTubeEntry e) => e.video).forEach(known);
      if (entries.isEmpty) continue;
      data.playlists.add(
        ImportedPlaylist(
          name: l.value.name,
          youtubeId: l.key,
          role: l.value.role,
          items: <ImportedPlaylistItem>[
            // The newest like comes first, and this order is all there is.
            for (final (int i, YouTubeEntry e) in entries.indexed)
              ImportedPlaylistItem(
                e.video.id,
                l.value.role == ImportedPlaylistRole.regular ? null : time.subtract(Duration(seconds: i)),
              ),
          ],
        ),
      );
    }
    cancel.throwIfCancelled();
    data.analysis = analyzeImport(data, now: time);
    return data;
  }
}
