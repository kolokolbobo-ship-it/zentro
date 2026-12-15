import 'dart:async';

import 'package:audio_service/audio_service.dart';

import '../../data/youtube/models.dart';
import 'playback_models.dart';
import 'player_controller.dart';

/// The handler created by `AudioService.init` on Android, if any. Settings
/// use it to enable/disable background playback at runtime.
PlaybackAudioHandler? activeAudioHandler;

/// Bridges the app-wide [PlaybackController] to the Android MediaSession:
/// lock-screen controls, media notification (which also serves as the
/// compact playback indicator near the clock), and background audio.
/// Android-only; never constructed on desktop.
class PlaybackAudioHandler extends BaseAudioHandler {
  PlaybackAudioHandler(this._controller, {this.enabled = true}) {
    activeAudioHandler = this;
    _controller.addListener(_sync);
    _sync();
  }

  final PlaybackController _controller;

  bool enabled;
  Video? _metadata;
  String? _mediaId;
  DateTime _lastSync = DateTime.fromMillisecondsSinceEpoch(0);

  void setEnabled(bool value) {
    enabled = value;
    if (!value) {
      playbackState.add(
        playbackState.value.copyWith(
          playing: false,
          processingState: AudioProcessingState.idle,
          controls: const <MediaControl>[],
        ),
      );
      unawaited(stop());
    } else {
      _sync(force: true);
    }
  }

  void updateMetadata(Video video) {
    _metadata = video;
    if (_mediaId == video.id) {
      mediaItem.add(_itemFor(video, _controller.snapshot));
    }
  }

  MediaItem _itemFor(Video video, PlaybackSnapshot snapshot) {
    final Uri? art = video.thumbnailUrl.isEmpty ? null : Uri.tryParse(video.thumbnailUrl);
    return MediaItem(
      id: video.id,
      title: video.title.isEmpty ? 'Zentro' : video.title,
      artist: video.channelTitle.isEmpty ? null : video.channelTitle,
      duration: snapshot.duration > Duration.zero
          ? snapshot.duration
          : (video.duration > Duration.zero ? video.duration : null),
      artUri: art,
    );
  }

  void _sync({bool force = false}) {
    if (!enabled) return;
    final DateTime now = DateTime.now();
    if (!force && now.difference(_lastSync) < const Duration(milliseconds: 250)) return;
    _lastSync = now;

    final PlaybackSnapshot snapshot = _controller.snapshot;
    final String? videoId = snapshot.videoId;
    if (videoId != _mediaId) {
      _mediaId = videoId;
      if (videoId == null) {
        mediaItem.add(null);
      } else if (_metadata?.id == videoId) {
        mediaItem.add(_itemFor(_metadata!, snapshot));
      } else {
        mediaItem.add(
          MediaItem(id: videoId, title: 'Zentro', duration: snapshot.duration > Duration.zero ? snapshot.duration : null),
        );
      }
    }

    final AudioProcessingState processing = switch (snapshot.status) {
      PlaybackStatus.error => AudioProcessingState.error,
      PlaybackStatus.loading => AudioProcessingState.loading,
      PlaybackStatus.buffering => AudioProcessingState.buffering,
      PlaybackStatus.ended => AudioProcessingState.completed,
      _ => AudioProcessingState.ready,
    };
    final bool playing = snapshot.isPlaying;
    playbackState.add(
      playbackState.value.copyWith(
        processingState: processing,
        playing: playing,
        controls: videoId == null
            ? const <MediaControl>[]
            : <MediaControl>[
                MediaControl.skipToPrevious,
                playing ? MediaControl.pause : MediaControl.play,
                MediaControl.stop,
                MediaControl.skipToNext,
              ],
        androidCompactActionIndices: const <int>[1],
        systemActions: const <MediaAction>{
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.play,
          MediaAction.pause,
          MediaAction.stop,
        },
        updatePosition: snapshot.position,
        bufferedPosition: snapshot.buffered,
        speed: snapshot.rate,
        errorCode: snapshot.hasError ? 1 : null,
        errorMessage: snapshot.errorMessage,
      ),
    );
  }

  @override
  Future<void> play() => _controller.play();

  @override
  Future<void> pause() => _controller.pause();

  @override
  Future<void> seek(Duration position) => _controller.seek(position);

  @override
  Future<void> seekForward(bool begin) async {
    if (begin) await _controller.seekBy(const Duration(seconds: 10));
  }

  @override
  Future<void> seekBackward(bool begin) async {
    if (begin) await _controller.seekBy(const Duration(seconds: -10));
  }

  @override
  Future<void> skipToPrevious() => _controller.seekBy(const Duration(seconds: -10));

  @override
  Future<void> skipToNext() => _controller.seekBy(const Duration(seconds: 10));

  @override
  Future<void> stop() async {
    await _controller.stopAndClear();
    _mediaId = null;
    mediaItem.add(null);
    await super.stop();
  }

  @override
  Future<void> onTaskRemoved() async {
    await _controller.pause();
  }

  void dispose() {
    _controller.removeListener(_sync);
    if (identical(activeAudioHandler, this)) activeAudioHandler = null;
  }
}
