import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../playback/play_queue.dart';
import '../../playback/player_controller.dart';
import '../local/daos/download_dao.dart';
import '../settings/app_settings.dart';
import '../youtube/models.dart';
import 'download_manager.dart';

/// What the device is connected through.
enum Connection { none, mobile, free }

/// Keeps the next videos of the queue on the device, so that the watching does
/// not end where the connection does. What it brought it also takes away again,
/// once watched; downloads made by the person are not its business.
class Tunnel {
  Tunnel({
    required this._queue,
    required this._downloads,
    required this._player,
    required this._settings,
    required this._connection,
  }) {
    _queue.addListener(_later);
    _downloads.addListener(_onDownloads);
    _player.addListener(_onPlayer);
    _later();
  }

  /// So many of the next videos.
  static const int ahead = 6;
  static const int lines = 720;

  /// About what a second of video takes at [lines], rather too much.
  static const int _bytesPerSecond = 210000;

  final PlayQueue _queue;
  final DownloadManager _downloads;
  final PlaybackController _player;
  final AppSettings Function() _settings;
  final Connection Function() _connection;

  final Set<String> _watched = <String>{};

  /// Stopped here for want of a good connection, not by the person.
  final Set<String> _waiting = <String>{};
  String? _playing;
  int _finished = -1;
  Timer? _timer;
  bool _busy = false;
  bool _again = false;
  bool _disposed = false;

  /// Settings or the connection have changed.
  void refresh() => _later();

  void _later() {
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 400), () => unawaited(sync()));
  }

  void _onDownloads() {
    // Progress says nothing new, a finished one does.
    final int finished = _downloads.records.where((DownloadRecord r) => r.isCompleted).length;
    if (finished == _finished) return;
    _finished = finished;
    _later();
  }

  void _onPlayer() {
    final String? id = _player.videoId;
    if (id != null && _player.snapshot.isEnded) _watched.add(id);
    if (id == _playing) return;
    _playing = id;
    _later();
  }

  static int _needed(Video v) =>
      (v.duration > Duration.zero ? v.duration.inSeconds : const Duration(minutes: 15).inSeconds) * _bytesPerSecond;

  static int _size(DownloadRecord r) => r.isCompleted ? r.sizeBytes : (r.totalBytes ?? r.durationSeconds * _bytesPerSecond);

  Future<void> sync() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        _again = false;
        await _sync();
      } while (_again && !_disposed);
    } catch (_) {
      // Without room or a connection everything plays as it did before.
    } finally {
      _busy = false;
    }
  }

  Iterable<DownloadRecord> get _mine => _downloads.records.where((DownloadRecord r) => _downloads.early.contains(r.videoId));

  Future<void> _sync() async {
    await _downloads.init();
    final AppSettings settings = _settings();
    final String? playing = _player.videoId;

    for (final DownloadRecord r in _mine.toList()) {
      if (_watched.contains(r.videoId) && r.videoId != playing && !_queue.items.any((Video v) => v.id == r.videoId)) {
        await _downloads.delete(r.id);
      }
    }
    _watched.removeWhere((String id) => id != playing);

    if (!settings.tunnel) {
      // What is here already may still be watched; the rest is not needed.
      for (final DownloadRecord r in _mine.toList()) {
        if (!r.isCompleted) await _downloads.delete(r.id);
      }
      return;
    }

    final Connection connection = _connection();
    if (connection == Connection.none || connection == Connection.mobile && !settings.tunnelOnMobile) {
      for (final DownloadRecord r in _mine.toList()) {
        if (!r.isActive) continue;
        _waiting.add(r.id);
        await _downloads.pause(r.id);
      }
      return;
    }
    // Cut off in the middle counts the same as stopped here.
    for (final DownloadRecord r in _mine.toList()) {
      if (_waiting.remove(r.id) || r.status == 'paused') await _downloads.resume(r.id);
    }

    final List<Video> wanted = _queue.items.take(ahead).toList();
    final int limit = settings.tunnelLimitMb * 1024 * 1024;
    int used = _mine.fold(0, (int sum, DownloadRecord r) => sum + _size(r));
    for (final Video video in wanted) {
      if (_downloads.missing(<Video>[video]).isEmpty) continue;
      if (_downloads.records.any((DownloadRecord r) => r.videoId == video.id && !r.isCompleted)) continue; // tried, or paused by hand
      final int needed = _needed(video);
      while (used + needed > limit) {
        final DownloadRecord? old = _mine
            .where((DownloadRecord r) => r.videoId != playing && !wanted.any((Video v) => v.id == r.videoId))
            .lastOrNull;
        if (old == null) break;
        used -= _size(old);
        await _downloads.delete(old.id);
      }
      if (used + needed > limit) break;
      used += needed;
      await _downloads.enqueueAll(<Video>[video], maxLines: lines, early: true);
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _queue.removeListener(_later);
    _downloads.removeListener(_onDownloads);
    _player.removeListener(_onPlayer);
  }
}

final Provider<Connection> connectionProvider = Provider<Connection>((Ref ref) {
  if (!ref.watch(isOnlineProvider)) return Connection.none;
  final List<ConnectivityResult> through = ref.watch(connectivityProvider).valueOrNull ?? const <ConnectivityResult>[];
  final bool mobile = through.contains(ConnectivityResult.mobile);
  return mobile && !through.contains(ConnectivityResult.wifi) && !through.contains(ConnectivityResult.ethernet)
      ? Connection.mobile
      : Connection.free;
});

final Provider<Tunnel> tunnelProvider = Provider<Tunnel>((Ref ref) {
  final Tunnel tunnel = Tunnel(
    queue: ref.watch(playQueueProvider),
    downloads: ref.watch(downloadManagerProvider),
    player: ref.watch(playbackControllerProvider),
    settings: () => ref.read(settingsControllerProvider),
    connection: () => ref.read(connectionProvider),
  );
  ref
    ..listen(connectionProvider, (_, _) => tunnel.refresh())
    ..listen(
      settingsControllerProvider.select((AppSettings s) => (s.tunnel, s.tunnelOnMobile, s.tunnelLimitMb)),
      (_, _) => tunnel.refresh(),
    )
    ..onDispose(tunnel.dispose);
  return tunnel;
});
