import 'dart:async';
import 'dart:io';

import '../data/local/daos/download_dao.dart';
import '../data/repositories/library_repository.dart';
import 'player_controller.dart';

/// Puts a video into the player: a finished download from the device before
/// anything from the network, and from the place where it was left.
class VideoOpener {
  VideoOpener({required this._player, required this._library, required this._downloads});

  final PlaybackController _player;
  final LibraryRepository _library;
  final DownloadDao _downloads;

  int _last = 0;

  /// Returns once the player has the video, not once it has loaded.
  /// [wanted] is asked again after every wait: the page may be gone by then.
  Future<void> open(String videoId, {bool? play, bool Function()? wanted, Duration? startAt}) async {
    final int turn = ++_last;
    bool stale() => turn != _last || !(wanted?.call() ?? true);
    final Duration from = startAt ?? await _library.resumePosition(videoId) ?? Duration.zero;
    if (stale()) return;
    for (final DownloadRecord record in await _downloads.completedForVideo(videoId)) {
      if (stale()) return;
      if (!await File(record.videoPath).exists()) continue;
      if (stale()) return;
      unawaited(
        _player.loadLocalFile(videoId, record.videoPath, audioPath: record.audioPath, startAt: from, play: play),
      );
      return;
    }
    if (stale()) return;
    unawaited(_player.load(videoId, startAt: from, play: play));
  }
}
