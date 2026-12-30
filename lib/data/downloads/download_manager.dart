import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../core/share_links.dart';
import '../local/app_folder.dart';
import '../local/app_database.dart';
import '../local/daos/download_dao.dart';
import '../youtube/models.dart';
import '../../playback/playback_models.dart';
import '../../playback/source_manager.dart';
import '../../app/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Sequential download queue for offline playback.
///
/// Files live in `<appSupport>/Zentro/downloads/<videoId>@<quality>/` —
/// private app storage, never the public gallery. State is persisted in the
/// downloads table so pause/resume survives restarts. Resumes use HTTP Range
/// requests (verified to work against the stream CDN); a server that ignores
/// Range restarts the file cleanly instead of corrupting it.
class DownloadManager extends ChangeNotifier {
  DownloadManager({
    required this._sourceManager,
    required this._dao,
    this.onChanged,
    this.spokenLanguage,
    this._loadEarly,
    this._saveEarly,
  });

  final Future<String?> Function()? _loadEarly;
  final Future<void> Function(String)? _saveEarly;

  /// Videos that Zentro downloaded ahead by itself, and may delete again.
  Set<String> get early => _early;
  Set<String> _early = <String>{};

  /// The person wants [videos] themselves now: they stay.
  Future<void> keep(Iterable<Video> videos) => _setEarly(_early.difference(<String>{for (final Video v in videos) v.id}));

  Future<void> _setEarly(Set<String> next) async {
    if (next.length == _early.length && next.containsAll(_early)) return;
    _early = next;
    await _saveEarly?.call(next.join('\n'));
    _notify(force: true);
  }

  /// The voice-over from the settings, for downloads chosen without a sheet.
  final String Function()? spokenLanguage;

  /// Called (throttled with notifications) when download state changes, so
  /// Riverpod providers can refresh derived lists.
  final void Function()? onChanged;

  final SourceManager _sourceManager;
  final DownloadDao _dao;
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      // Bounds stalls between chunks so a hung CDN connection fails into
      // the retryable error state instead of spinning forever.
      receiveTimeout: const Duration(seconds: 20),
      followRedirects: true,
      maxRedirects: 6,
    ),
  );

  List<DownloadRecord> _records = <DownloadRecord>[];
  bool _initialized = false;
  bool _processing = false;
  CancelToken? _activeToken;
  String? _activeId;
  bool _cancelRequested = false;
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  List<DownloadRecord> get records => List<DownloadRecord>.unmodifiable(_records);

  bool get hasActive => _records.any((DownloadRecord r) => r.isActive);

  DownloadRecord? recordFor(String id) {
    for (final DownloadRecord r in _records) {
      if (r.id == id) return r;
    }
    return null;
  }

  bool hasCompleted(String videoId) =>
      _records.any((DownloadRecord r) => r.videoId == videoId && r.isCompleted);

  int get totalBytes => _records.fold<int>(0, (int sum, DownloadRecord r) => sum + r.sizeBytes);

  Future<Directory> _rootDir() async {
    final Directory support = await appDataFolder();
    final Directory dir = Directory(p.join(support.path, 'Zentro', 'downloads'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    // Growable copy: DAO lists are fixed-length, but _replace inserts.
    _records = <DownloadRecord>[...await _dao.all()];
    _early = <String>{
      for (final String id in (await _loadEarly?.call() ?? '').split('\n'))
        if (_records.any((DownloadRecord r) => r.videoId == id)) id,
    };
    // Anything left mid-download by a killed process becomes paused.
    for (int i = 0; i < _records.length; i++) {
      if (_records[i].status == 'downloading') {
        _records[i] = _records[i].copyWith(status: 'paused', clearError: true);
        await _dao.upsert(_records[i]);
      }
    }
    _notify(force: true);
  }

  void _notify({bool force = false}) {
    final DateTime now = DateTime.now();
    if (!force && now.difference(_lastNotify) < const Duration(milliseconds: 150)) return;
    _lastNotify = now;
    notifyListeners();
    onChanged?.call();
  }

  @override
  void dispose() {
    _dio.close(force: true);
    super.dispose();
  }

  void _replace(DownloadRecord record) {
    final int index = _records.indexWhere((DownloadRecord r) => r.id == record.id);
    if (index >= 0) {
      _records[index] = record;
    } else {
      _records.insert(0, record);
    }
  }

  String _extensionFor(PlaybackQuality quality, String url) {
    final String container = (quality.container ?? '').toLowerCase();
    if (container.contains('webm')) return '.webm';
    if (container.contains('mp4')) return '.mp4';
    final String path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    if (path.endsWith('.webm')) return '.webm';
    if (path.endsWith('.m4a') || path.endsWith('.aac')) return '.m4a';
    return '.mp4';
  }

  static String _languageMark(PlaybackAudioTrack track) =>
      RegExp(r'^[a-z0-9-]{2,12}$').hasMatch(track.language) ? '.${track.language}' : '';

  /// The language in the name of a saved sound file, or `original` in the names
  /// that older versions gave.
  static String _languageOf(String audioPath) {
    final List<String> parts = p.basename(audioPath).split('.');
    return parts.length > 2 ? parts[1] : originalAudio;
  }

  /// Enqueues [quality] of [video]. Audio is downloaded too when the quality
  /// is video-only, or when [audioTrack] is a voice-over to hear instead of
  /// the sound inside it.
  Future<DownloadRecord> enqueue({
    required Video video,
    required PlaybackQuality quality,
    PlaybackAudioTrack? audioTrack,
  }) async {
    await init();
    await keep(<Video>[video]);
    final String id = '${video.id}@${quality.label}';
    final DownloadRecord? existing = recordFor(id);
    if (existing != null && existing.isCompleted) return existing;

    final Directory root = await _rootDir();
    if (!isMediaId(video.id)) throw ArgumentError.value(video.id, 'video.id');
    final Directory dir = Directory(p.join(root.path, '${video.id}@${quality.label.replaceAll(' ', '_')}'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final String videoPath = p.join(dir.path, 'video${_extensionFor(quality, quality.url)}');
    // The language is part of the name: whoever resumes after a restart gets
    // the rest of the same voice-over.
    final String? audioPath = audioTrack != null
        ? p.join(dir.path, 'audio${_languageMark(audioTrack)}${_extensionFor(quality, audioTrack.url)}')
        : null;

    final DownloadRecord record = (existing ?? DownloadRecord(
      id: id,
      videoId: video.id,
      title: video.title,
      channelId: video.channelId,
      channelTitle: video.channelTitle,
      thumbnailUrl: video.thumbnailUrl,
      durationSeconds: video.duration.inSeconds,
      qualityLabel: quality.label,
      videoPath: videoPath,
      audioPath: audioPath,
      status: 'queued',
      createdAt: DateTime.now(),
    )).copyWith(
      videoPath: videoPath,
      audioPath: audioPath,
      status: 'queued',
      clearError: true,
    );
    // Remember where to fetch from without persisting expiring URLs.
    _pendingUrls[id] = (quality.url, audioTrack?.url);
    _pendingAudio[id] = audioTrack;
    _replace(record);
    await _dao.upsert(record);
    _notify(force: true);
    unawaited(_processQueue());
    return record;
  }

  static const String _upTo = '≤';

  /// Queues many videos at once. The addresses of streams expire, so each video
  /// is asked for its qualities only when its turn comes, and then the best one
  /// of up to [maxLines] is taken. Returns how many were added.
  Future<int> enqueueAll(List<Video> videos, {required int maxLines, bool early = false}) async {
    await init();
    final Directory root = await _rootDir();
    final DateTime now = DateTime.now();
    final List<Video> wanted = missing(videos);
    if (early) {
      await _setEarly(<String>{..._early, for (final Video v in wanted) v.id});
    } else {
      await keep(videos);
    }
    // The newest record goes first, so the first video is added last.
    for (final (int i, Video video) in wanted.reversed.indexed) {
      final DownloadRecord record = DownloadRecord(
        id: '${video.id}@$_upTo${maxLines}p',
        videoId: video.id,
        title: video.title,
        channelId: video.channelId,
        channelTitle: video.channelTitle,
        thumbnailUrl: video.thumbnailUrl,
        durationSeconds: video.duration.inSeconds,
        qualityLabel: '$_upTo${maxLines}p',
        videoPath: p.join(root.path, '${video.id}@auto', 'video'),
        status: 'queued',
        createdAt: now.add(Duration(milliseconds: i)),
      );
      _replace(record);
      await _dao.upsert(record);
    }
    _notify(force: true);
    unawaited(_processQueue());
    return wanted.length;
  }

  /// Those of [videos] that can be downloaded and are neither here nor on the way.
  List<Video> missing(List<Video> videos) => <Video>[
    for (final Video v in videos)
      if (!v.isLive && !v.isUpcoming && isMediaId(v.id) && !_records.any((DownloadRecord r) => r.videoId == v.id && (r.isCompleted || r.isActive)))
        v,
  ];

  /// Chooses the quality of a record made by [enqueueAll], and puts a usual
  /// record in its place. Null when that one is already here.
  Future<DownloadRecord?> _choose(DownloadRecord record, PlaybackSourceResult result) async {
    final int most = int.parse(record.qualityLabel.replaceAll(RegExp('[^0-9]'), ''));
    final List<PlaybackQuality> known = <PlaybackQuality>[
      for (final PlaybackQuality q in result.qualities)
        if (q.lines > 0) q,
    ];
    final List<PlaybackQuality> fitting = known.where((PlaybackQuality q) => q.lines <= most).toList();
    PlaybackQuality best = fitting.firstOrNull ?? known.firstOrNull ?? result.qualities.first;
    for (final PlaybackQuality q in fitting.isEmpty ? known : fitting) {
      if (fitting.isEmpty ? q.lines < best.lines : q.lines > best.lines) best = q;
    }
    final PlaybackAudioTrack? audio = result.trackBeside(best, spokenLanguage?.call() ?? originalAudio);
    final String id = '${record.videoId}@${best.label}';
    final DownloadRecord? there = recordFor(id);
    final Directory root = await _rootDir();
    final String folder = p.join(root.path, '${record.videoId}@${best.label.replaceAll(' ', '_')}');
    final DownloadRecord chosen = DownloadRecord(
      id: id,
      videoId: record.videoId,
      title: record.title,
      channelId: record.channelId,
      channelTitle: record.channelTitle,
      thumbnailUrl: record.thumbnailUrl,
      durationSeconds: record.durationSeconds,
      qualityLabel: best.label,
      videoPath: p.join(folder, 'video${_extensionFor(best, best.url)}'),
      audioPath: audio == null ? null : p.join(folder, 'audio${_languageMark(audio)}${_extensionFor(best, audio.url)}'),
      status: 'queued',
      createdAt: record.createdAt,
    );
    final int place = _records.indexWhere((DownloadRecord r) => r.id == record.id);
    await _dao.delete(record.id);
    if (there != null && there.isCompleted) {
      _records.removeAt(place);
      return null;
    }
    _records[place] = chosen;
    if (there != null) _records.remove(there);
    await _dao.upsert(chosen);
    _pendingUrls[id] = (best.url, audio?.url);
    _pendingAudio[id] = audio;
    return chosen;
  }

  /// Stream addresses for [record]: the ones it was queued with, or new ones.
  /// Null when there is nothing left to do.
  Future<(DownloadRecord, String, String?)?> _prepare(DownloadRecord record) async {
    (String, String?)? urls = _pendingUrls[record.id];
    if (urls == null) {
      final PlaybackSourceResult result = await _sourceManager.resolve(record.videoId);
      if (_activeToken?.isCancelled ?? false) return null;
      if (record.qualityLabel.startsWith(_upTo)) {
        final DownloadRecord? chosen = await _choose(record, result);
        if (chosen == null) return null;
        urls = _pendingUrls[chosen.id]!;
        return (chosen, urls.$1, urls.$2);
      }
      // Resumed after a restart: stream URLs expire.
      final PlaybackQuality quality =
          result.qualities.where((PlaybackQuality q) => q.label == record.qualityLabel).firstOrNull ??
          result.qualities.first;
      final String? savedAudio = record.audioPath;
      urls = (quality.url, savedAudio == null ? null : result.audioTrackFor(_languageOf(savedAudio))?.url);
      _pendingUrls[record.id] = urls;
    }
    return (record, urls.$1, urls.$2);
  }

  final Map<String, (String, String?)> _pendingUrls = <String, (String, String?)>{};
  final Map<String, PlaybackAudioTrack?> _pendingAudio = <String, PlaybackAudioTrack?>{};

  Future<void> resume(String id) async {
    final DownloadRecord? record = recordFor(id);
    if (record == null || record.isCompleted) return;
    _replace(record.copyWith(status: 'queued', clearError: true));
    await _dao.upsert(recordFor(id)!);
    _notify(force: true);
    unawaited(_processQueue());
  }

  Future<void> pause(String id) async {
    final DownloadRecord? record = recordFor(id);
    if (record == null || !record.isActive) return;
    if (_activeId == id) {
      _activeToken?.cancel('paused');
      // The worker flips the record to paused when the cancel lands.
    } else {
      _replace(record.copyWith(status: 'paused'));
      await _dao.upsert(recordFor(id)!);
      _notify(force: true);
    }
  }

  Future<void> delete(String id) async {
    if (_activeId == id) {
      _cancelRequested = true;
      _activeToken?.cancel('deleted');
      // Give the worker a moment to unwind before removing files.
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    final DownloadRecord? record = recordFor(id);
    _records.removeWhere((DownloadRecord r) => r.id == id);
    _pendingUrls.remove(id);
    _pendingAudio.remove(id);
    await _dao.delete(id);
    if (record != null && !_records.any((DownloadRecord r) => r.videoId == record.videoId)) {
      await _setEarly(_early.difference(<String>{record.videoId}));
    }
    if (record != null) {
      final Directory dir = Directory(p.dirname(record.videoPath));
      if (await dir.exists()) await dir.delete(recursive: true).catchError((Object _) => dir);
    }
    _notify(force: true);
    unawaited(_processQueue());
  }

  Future<void> deleteAll() async {
    for (final DownloadRecord record in List<DownloadRecord>.from(_records)) {
      await delete(record.id);
    }
  }

  Future<void> _processQueue() async {
    if (_processing) return;
    _processing = true;
    try {
      while (true) {
        DownloadRecord? next;
        for (final DownloadRecord r in _records) {
          if (r.status == 'queued') {
            next = r;
            break;
          }
        }
        if (next == null) break;
        await _runJob(next);
      }
    } finally {
      _processing = false;
      _notify();
    }
  }

  /// Probes Range support with a one-byte GET. Returns 0 = resumable (206),
  /// 1 = already complete (416: offset at/past EOF), -1 = cannot resume.
  Future<int> _probeRange(String url, int offset) async {
    if (offset <= 0) return -1;
    try {
      final Response<List<int>> response = await _dio.get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          headers: <String, String>{'Range': 'bytes=$offset-$offset'},
          validateStatus: (_) => true,
        ),
      );
      if (response.statusCode == 206) return 0;
      if (response.statusCode == 416) return 1;
      return -1;
    } catch (_) {
      return -1;
    }
  }

  Future<void> _persistThrottled(DownloadRecord record) async {
    final DateTime now = DateTime.now();
    final DateTime? last = _statusPersistAt[record.id];
    if (last != null && now.difference(last) < const Duration(seconds: 2)) {
      return;
    }
    _statusPersistAt[record.id] = now;
    await _dao.upsert(record);
  }

  Future<void> _runJob(DownloadRecord queued) async {
    DownloadRecord record = queued;
    final String videoUrl;
    final String? audioUrl;
    _activeId = record.id;
    _cancelRequested = false;
    final CancelToken token = CancelToken();
    _activeToken = token;
    try {
      final (DownloadRecord, String, String?)? ready = await _prepare(record);
      if (ready == null) {
        // Deleted, paused, or here already.
        if (token.isCancelled && !_cancelRequested) await _put(record.copyWith(status: 'paused'));
        _release(record.id);
        return;
      }
      (record, videoUrl, audioUrl) = ready;
      _activeId = record.id;
    } catch (error) {
      // One video that is gone must not hold up the ones behind it.
      if (!_cancelRequested) await _put(record.copyWith(status: 'error', error: '$error'));
      _release(record.id);
      return;
    }

    DownloadRecord current = record.copyWith(status: 'downloading', clearError: true);
    _replace(current);
    await _dao.upsert(current);
    _notify(force: true);

    try {
      final int videoTotal = await _downloadFile(
        url: videoUrl,
        path: current.videoPath,
        token: token,
        onProgress: (int received, int? total) async {
          current = current.copyWith(
            receivedBytes: received,
            totalBytes: total ?? current.totalBytes,
          );
          _replace(current);
          _notify();
          await _persistThrottled(current);
        },
      );
      int audioTotal = 0;
      final String? audioPath = current.audioPath;
      if (audioPath != null && audioUrl != null) {
        audioTotal = await _downloadFile(
          url: audioUrl,
          path: audioPath,
          token: token,
          onProgress: (int received, int? total) async {
            current = current.copyWith(
              receivedBytes: videoTotal + received,
              totalBytes: total == null ? current.totalBytes : total + videoTotal,
            );
            _replace(current);
            _notify();
            await _persistThrottled(current);
          },
        );
      }
      final String? thumb = await _downloadThumb(current);
      final int size = videoTotal + audioTotal;
      current = current.copyWith(
        status: 'completed',
        sizeBytes: size,
        receivedBytes: size,
        totalBytes: size,
        thumbPath: thumb,
        completedAt: DateTime.now(),
        clearError: true,
      );
      _replace(current);
      await _dao.upsert(current);
    } on DioException catch (error) {
      if (error.type == DioExceptionType.cancel && token.isCancelled) {
        if (_cancelRequested) {
          current = current.copyWith(status: 'cancelled');
        } else {
          current = current.copyWith(status: 'paused');
        }
        _replace(current);
        await _dao.upsert(current);
      } else {
        current = current.copyWith(status: 'error', error: _describeError(error));
        _replace(current);
        await _dao.upsert(current);
      }
    } catch (error) {
      current = current.copyWith(status: 'error', error: '$error');
      _replace(current);
      await _dao.upsert(current);
    } finally {
      _release(record.id);
    }
  }

  Future<void> _put(DownloadRecord record) async {
    _replace(record);
    await _dao.upsert(record);
  }

  void _release(String id) {
    _activeId = null;
    _activeToken = null;
    _statusPersistAt.remove(id);
    _notify(force: true);
  }

  final Map<String, DateTime> _statusPersistAt = <String, DateTime>{};

  static const int _piece = 8 * 1024 * 1024;

  /// Downloads one file (resuming when the server honors Range). Returns
  /// bytes stored. Dio errors (including cancellation) propagate to _runJob.
  Future<int> _downloadFile({
    required String url,
    required String path,
    required CancelToken token,
    required Future<void> Function(int received, int? total) onProgress,
  }) async {
    final File file = File(path);
    if (!await file.parent.exists()) await file.parent.create(recursive: true);
    int existing = 0;
    try {
      existing = await file.length();
    } on FileSystemException {
      existing = 0;
    }
    final int probe = existing > 0 ? await _probeRange(url, existing) : -1;
    if (probe == 1) return existing; // Already fully on disk.
    final bool canResume = probe == 0;
    if (existing > 0 && !canResume) {
      await file.writeAsBytes(const <int>[], flush: true);
      existing = 0;
    }

    // In pieces: YouTube sends one of up to 10 MB some fifty times faster than
    // the whole file at once.
    int? total;
    while (total == null || existing < total) {
      final int start = existing;
      final Response<dynamic> response = await _dio.download(
        url,
        path,
        cancelToken: token,
        deleteOnError: false,
        fileAccessMode: start > 0 ? FileAccessMode.append : FileAccessMode.write,
        options: Options(
          headers: <String, String>{'Range': 'bytes=$start-${start + _piece - 1}'},
          responseType: ResponseType.bytes,
        ),
        onReceiveProgress: (int received, int fetched) =>
            unawaited(onProgress(start + received, total ?? (fetched > 0 && fetched < _piece ? start + fetched : null))),
      );
      // The server knows no ranges, and this was the whole file.
      if (response.statusCode != 206) {
        if (start == 0) break;
        await file.delete();
        throw const FileSystemException('The server started over in the middle of the file');
      }
      total = int.tryParse(response.headers.value('content-range')?.split('/').last ?? '');
      existing = await file.length();
      if (existing == start) throw const FileSystemException('The server sent nothing');
      if (total == null && existing - start < _piece) break;
    }
    return file.length();
  }

  Future<String?> _downloadThumb(DownloadRecord record) async {
    if (record.thumbnailUrl.isEmpty) return null;
    try {
      final File file = File(p.join(p.dirname(record.videoPath), 'thumb.jpg'));
      await _dio.download(record.thumbnailUrl, file.path);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  String _describeError(DioException error) {
    final int? status = error.response?.statusCode;
    if (status != null) return 'HTTP $status';
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout) {
      return 'Connection timed out';
    }
    return error.type.name;
  }
}

/// App-wide download manager (single sequential worker).
final downloadManagerProvider = Provider<DownloadManager>((Ref ref) {
  final AppDatabase database = ref.watch(databaseProvider);
  final DownloadManager manager = DownloadManager(
    // Its own: every question put to the one of the player ends the search for
    // the video that somebody has just opened.
    sourceManager: ref.watch(quietSourcesProvider),
    dao: database.downloads,
    loadEarly: () => database.settings.get('tunnel.videos'),
    saveEarly: (String ids) => database.settings.set('tunnel.videos', ids),
    spokenLanguage: () => ref.read(settingsControllerProvider).spokenLanguage,
    onChanged: () {
      try {
        ref.read(downloadsRevisionProvider.notifier).state++;
      } catch (_) {
        // Provider scope may already be disposing; the manager also
        // notifies its own listeners directly.
      }
    },
  );
  ref.onDispose(manager.dispose);
  unawaited(manager.init());
  return manager;
});

/// Bumped on download state changes so lists can refresh from the DAO.
final downloadsRevisionProvider = StateProvider<int>((Ref ref) => 0);

/// Completed downloads keyed by video id (for badges / local playback).
final downloadedIdsProvider = FutureProvider.autoDispose<Set<String>>((Ref ref) async {
  ref.watch(downloadsRevisionProvider);
  final DownloadManager manager = ref.watch(downloadManagerProvider);
  await manager.init();
  return manager.records.where((DownloadRecord r) => r.isCompleted).map((DownloadRecord r) => r.videoId).toSet();
});
