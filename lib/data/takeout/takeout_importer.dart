import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../import_control.dart';
import '../local/app_database.dart';
import '../local/daos/interest_dao.dart';
import '../local/daos/library_dao.dart';
import '../local/library_writer.dart';
import '../recommendations/interest_profile.dart';
import 'takeout_models.dart';
import 'takeout_parser.dart';

/// Which parts of the archive the user wants in Zentro.
class TakeoutSelection {
  const TakeoutSelection({
    this.history = true,
    this.subscriptions = true,
    this.playlists = true,
    this.searches = true,
    this.interests = true,
  });

  final bool history;
  final bool subscriptions;
  final bool playlists;
  final bool searches;
  final bool interests;

  bool get isEmpty => !history && !subscriptions && !playlists && !searches && !interests;

  TakeoutSelection copyWith({
    bool? history,
    bool? subscriptions,
    bool? playlists,
    bool? searches,
    bool? interests,
  }) => TakeoutSelection(
    history: history ?? this.history,
    subscriptions: subscriptions ?? this.subscriptions,
    playlists: playlists ?? this.playlists,
    searches: searches ?? this.searches,
    interests: interests ?? this.interests,
  );
}

/// What actually changed. Counts are new rows, so a repeated import says 0.
class TakeoutImportResult {
  const TakeoutImportResult({
    required this.history,
    required this.subscriptions,
    required this.likes,
    required this.playlists,
    required this.playlistItems,
    required this.searches,
    required this.interests,
  });

  final int history;
  final int subscriptions;
  final int likes;
  final int playlists;
  final int playlistItems;
  final int searches;
  final int interests;
}

/// Where the current imported interests came from, for the Interests screen.
class ImportSummary {
  const ImportSummary({
    required this.at,
    required this.videos,
    required this.subscriptions,
    required this.confidence,
  });

  final DateTime at;
  final int videos;
  final int subscriptions;
  final TakeoutConfidence confidence;

  String encode() => jsonEncode(<String, Object?>{
    'at': at.millisecondsSinceEpoch,
    'videos': videos,
    'subscriptions': subscriptions,
    'confidence': confidence.name,
  });

  static ImportSummary? decode(String? value) {
    if (value == null || value.isEmpty) return null;
    try {
      final Map<String, dynamic> json = jsonDecode(value) as Map<String, dynamic>;
      return ImportSummary(
        at: DateTime.fromMillisecondsSinceEpoch(json['at'] as int),
        videos: json['videos'] as int,
        subscriptions: json['subscriptions'] as int,
        confidence: TakeoutConfidence.values.byName(json['confidence'] as String),
      );
    } catch (_) {
      return null;
    }
  }
}

class TakeoutImporter {
  TakeoutImporter(this._database);

  final AppDatabase _database;

  static const String summaryKey = 'import.youtube';

  /// More suggestions than this would only make the search box slower.
  static const int _maxSearches = 2000;

  /// Reads the archive in its own isolate, so a history with a hundred
  /// thousand records does not freeze the app and can be stopped at once.
  static Future<TakeoutData> read(
    String path, {
    required ImportCancelToken cancel,
    void Function(TakeoutProgress progress)? onProgress,
  }) async {
    final ReceivePort port = ReceivePort();
    final Completer<TakeoutData> result = Completer<TakeoutData>();
    final Isolate isolate = await Isolate.spawn(
      _parse,
      (path: path, port: port.sendPort),
      onError: port.sendPort,
      onExit: port.sendPort,
    );
    final StreamSubscription<Object?> messages = port.listen((Object? message) {
      if (result.isCompleted) return;
      switch (message) {
        case final TakeoutProgress progress:
          onProgress?.call(progress);
        case final TakeoutData data:
          result.complete(data);
        case final TakeoutException error:
          result.completeError(error);
        case _:
          // An uncaught error or an exit without a result: in practice the
          // device ran out of memory.
          result.completeError(TakeoutException(TakeoutError.unreadable, '$message'));
      }
    });
    unawaited(
      cancel.whenCancelled.then((_) {
        if (!result.isCompleted) result.completeError(const ImportCancelled());
      }),
    );
    try {
      return await result.future;
    } finally {
      isolate.kill(priority: Isolate.immediate);
      await messages.cancel();
      port.close();
    }
  }

  static Future<void> _parse(({String path, SendPort port}) job) async {
    Object reply;
    try {
      reply = await TakeoutParser(onProgress: job.port.send).parseFile(job.path);
    } on TakeoutException catch (error) {
      reply = error;
    } catch (error) {
      reply = TakeoutException(TakeoutError.damaged, '$error');
    }
    // Hands the memory over instead of copying it.
    Isolate.exit(job.port, reply);
  }

  /// Writes the chosen parts in one transaction: either everything arrives or
  /// nothing changes.
  Future<TakeoutImportResult> apply(
    TakeoutData data,
    TakeoutSelection selection, {
    required ImportCancelToken cancel,
    void Function(double fraction)? onProgress,
    DateTime? now,
  }) async {
    final DateTime time = now ?? DateTime.now();
    final int nowMs = time.millisecondsSinceEpoch;

    final List<TakeoutVideo> watched = !selection.history
        ? const <TakeoutVideo>[]
        // Without a date an entry has no place in a dated history.
        : data.videos.values.where((TakeoutVideo v) => v.lastWatched != null).toList(growable: false);
    final List<TakeoutPlaylist> playlists = selection.playlists
        ? data.regularPlaylists.where((TakeoutPlaylist p) => p.items.isNotEmpty).toList(growable: false)
        : const <TakeoutPlaylist>[];
    final Map<String, int> liked = <String, int>{
      if (selection.playlists)
        for (final TakeoutPlaylistItem item in data.liked) item.videoId: _ms(item.addedAt, nowMs),
    };
    final Set<String> videoIds = <String>{
      ...watched.map((TakeoutVideo v) => v.id),
      ...liked.keys,
      for (final TakeoutPlaylist p in playlists) ...p.items.map((TakeoutPlaylistItem i) => i.videoId),
    };
    final List<TakeoutSearch> searches = selection.searches
        ? (data.searches.values.toList()..sort(
            (TakeoutSearch a, TakeoutSearch b) => _ms(b.lastUsed, 0).compareTo(_ms(a.lastUsed, 0)),
          ))
        : <TakeoutSearch>[];
    final List<TakeoutSearch> recent = searches.take(_maxSearches).toList(growable: false);
    final Map<String, String> subscriptions = selection.subscriptions
        ? data.subscriptions
        : const <String, String>{};

    final int total =
        videoIds.length + watched.length + liked.length + recent.length + subscriptions.length * 2 +
        playlists.fold<int>(0, (int sum, TakeoutPlaylist p) => sum + p.items.length);
    int done = 0;

    return _database.db.transaction((Transaction txn) async {
      final Map<String, int> before = await _counts(txn);
      final LibraryWriter writer = LibraryWriter(
        txn,
        cancel: cancel,
        onRows: (int rows) {
          done += rows;
          if (total > 0) onProgress?.call((done / total).clamp(0, 1));
        },
      );
      await writer.videos(
        videoIds.map((String id) {
          final TakeoutVideo? v = data.videos[id];
          return VideoRow(
            id: id,
            title: v?.title ?? '',
            channelId: v?.channelId ?? '',
            channelTitle: v?.channelTitle ?? '',
            isShort: v?.isShort ?? false,
          );
        }),
      );
      await writer.history(
        watched.map(
          (TakeoutVideo v) => HistoryRow(
            videoId: v.id,
            watchedAt: v.lastWatched!.millisecondsSinceEpoch,
            playCount: v.count,
          ),
        ),
      );
      await writer.channels(
        subscriptions.entries.map((MapEntry<String, String> e) => ChannelRow(id: e.key, title: e.value)),
      );
      // The export has no subscription dates. One step apart keeps its order.
      int step = 0;
      await writer.marks(
        MarkTable.subscriptions,
        subscriptions.keys.map((String id) => (id, nowMs - step++)),
      );
      await writer.marks(MarkTable.likes, liked.entries.map((MapEntry<String, int> e) => (e.key, e.value)));
      for (final TakeoutPlaylist p in playlists) {
        final bool later = p.role == TakeoutPlaylistRole.watchLater;
        await writer.playlist(
          id: later ? LibraryDao.watchLaterId : _playlistId(p),
          name: p.name,
          items: <(String, int)>[
            for (final TakeoutPlaylistItem i in p.items) (i.videoId, _ms(i.addedAt, nowMs)),
          ],
        );
      }
      await writer.searches(
        recent.map(
          (TakeoutSearch s) => SearchRow(query: s.query, count: s.count, lastUsedAt: _ms(s.lastUsed, 0)),
        ),
      );

      final List<InterestSeed> seeds = selection.interests
          ? seedsFrom(data.analysis, time)
          : const <InterestSeed>[];
      if (selection.interests) {
        await InterestDao.replaceSource(txn, InterestSeed.sourceYouTube, seeds);
        await txn.insert('settings', <String, Object?>{
          'key': summaryKey,
          'value': ImportSummary(
            at: time,
            videos: data.videos.length,
            subscriptions: data.subscriptions.length,
            confidence: data.analysis.confidence,
          ).encode(),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      cancel.throwIfCancelled();

      final Map<String, int> after = await _counts(txn);
      int added(String table) => after[table]! - before[table]!;
      return TakeoutImportResult(
        history: added('history'),
        subscriptions: added('subscriptions'),
        likes: added('likes'),
        playlists: added('playlists'),
        playlistItems: added('playlist_items'),
        searches: added('search_history'),
        interests: seeds.length,
      );
    });
  }

  static List<InterestSeed> seedsFrom(TakeoutAnalysis analysis, DateTime at) => <InterestSeed>[
    for (final (InterestKind kind, List<TakeoutInterest> interests) in <(InterestKind, List<TakeoutInterest>)>[
      (InterestKind.channel, analysis.channels),
      (InterestKind.topic, analysis.topics),
    ])
      for (final TakeoutInterest i in interests)
        InterestSeed(
          source: InterestSeed.sourceYouTube,
          kind: kind,
          key: i.key,
          title: kind == InterestKind.channel ? i.title : '',
          weight: i.weight,
          signals: i.signals,
          createdAt: at,
        ),
  ];

  static int _ms(DateTime? time, int fallback) => time?.millisecondsSinceEpoch ?? fallback;

  /// Stable across imports, so a second import updates the same playlist.
  static String _playlistId(TakeoutPlaylist playlist) => playlist.youtubeId.isNotEmpty
      ? 'yt_${playlist.youtubeId}'
      : 'yt_${const Uuid().v5(Namespace.url.value, 'zentro:takeout:${playlist.name}')}';

  static Future<Map<String, int>> _counts(DatabaseExecutor db) async => <String, int>{
    for (final String table in const <String>[
      'history', 'subscriptions', 'likes', 'playlists', 'playlist_items', 'search_history',
    ])
      table: Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM $table')) ?? 0,
  };
}
