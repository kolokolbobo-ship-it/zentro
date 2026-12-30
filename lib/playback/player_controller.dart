import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../engine/zentro_engine.dart';
import 'playback_diagnostics.dart';
import 'engine_limits.dart';
import 'playback_models.dart';
import 'preloader.dart';
import 'source_manager.dart';

/// Set from `main()` before `runApp` when the Android device channel reports
/// an emulator. On emulators the default `vo=gpu` path fails to create an EGL
/// context (`EGL_BAD_ATTRIBUTE` in logcat) and the video surface stays black
/// while audio/position advance — see media-kit#1343. Emulator playback
/// therefore uses `mediacodec_embed`, which renders straight into the
/// Surface and never touches EGL/GL. Trade-off on that path: mpv cannot burn
/// subtitles/filters into the video. Physical devices keep the default
/// configuration untouched.
bool androidEmulatorPlayback = false;

VideoControllerConfiguration _videoControllerConfiguration() {
  if (Platform.isAndroid && androidEmulatorPlayback) {
    return const VideoControllerConfiguration(
      vo: 'mediacodec_embed',
      hwdec: 'mediacodec',
    );
  }
  return const VideoControllerConfiguration();
}

/// Owns the libmpv player and maps its streams into a small, UI friendly
/// snapshot. The widget layer never touches `media_kit` types.
///
/// One controller owns exactly one [Player] and one [VideoController]; loading
/// a different video reuses them, which avoids leaking native decoders when the
/// user moves between videos and into the mini player.
class PlaybackController extends ChangeNotifier {
  PlaybackController({required this._sourceManager, this.autoplay = true, this._audioLanguage = originalAudio}) {
    _player = Player();
    _limited = Future.wait(<Future<void>>[
      limitEngine(_player),
      ZentroEngine.attach(_player).then((bool attached) => _attached = attached),
    ]);
    // Whoever opens a video waits for it, and hears of a failure there.
    _limited.ignore();
    _videoController = VideoController(
      _player,
      configuration: _videoControllerConfiguration(),
    );
    _bindStreams();
  }

  static const Map<String, String> _headers = <String, String>{
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36',
    'Referer': 'https://www.youtube.com/',
  };

  final SourceManager _sourceManager;

  /// Whether a video starts by itself. Follows the setting while the app runs.
  bool autoplay;

  /// The quality a video opens in has at most so many lines; null is no limit.
  int? maxLines = 1080;

  /// The voice-over to take where a video has one: `original` or a language.
  String _audioLanguage;
  String get audioLanguage => _audioLanguage;
  set audioLanguage(String value) {
    if (value == _audioLanguage) return;
    _audioLanguage = value;
    // A video that is already playing follows, unless its viewer chose.
    if (_ready && _selectedAudioId == null && _audioTracks.length > 1) unawaited(selectAudio(null));
  }

  late final Player _player;
  late final Future<void> _limited;
  bool _attached = false;

  /// What the viewer wants, whatever the engine is doing at the moment: a
  /// stream that dies before its first frame must not turn into a pause, or
  /// lose the place where the video should continue.
  bool _wantsToPlay = false;
  bool get wantsToPlay => _wantsToPlay;
  Duration _resumeAt = Duration.zero;

  Duration get _resumePoint => _position > Duration.zero ? _position : _resumeAt;

  /// Where this stream had to begin, until it is safely past that. On Android
  /// MediaKit jumps to zero whenever the picture gets a surface of another
  /// size, which is at every change of quality and at every resumed video.
  Duration? _heldStart;
  DateTime _lastHold = DateTime(0);

  /// True when [value] comes from such a jump, and undoes it.
  bool _undoesJump(Duration value) {
    final Duration? start = _heldStart;
    if (start == null) return false;
    if (value > start + const Duration(seconds: 4)) _heldStart = null;
    if (value >= start - const Duration(seconds: 2)) return false;
    final DateTime now = DateTime.now();
    if (now.difference(_lastHold) > const Duration(milliseconds: 500)) {
      _lastHold = now;
      unawaited(_player.seek(start));
    }
    return true;
  }

  late final VideoController _videoController;
  final List<StreamSubscription<dynamic>> _subscriptions = <StreamSubscription<dynamic>>[];

  String? _videoId;
  bool _liveHint = false;
  PlaybackSourceResult? _result;
  bool _disposed = false;
  int _generation = 0;

  bool _loading = false;
  bool _ready = false;
  bool _playing = false;
  bool _buffering = false;
  bool _completed = false;
  int _recoveryAttempts = 0;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _buffered = Duration.zero;
  double _volume = 100;
  double _volumeBeforeMute = 100;
  bool _muted = false;
  double _rate = 1;
  bool _boost = false;

  /// How much of the chosen volume is heard; less than 1 while the sleep timer
  /// makes the sound go quiet.
  double _fade = 1;
  PlayerFit _fit = PlayerFit.contain;

  List<PlaybackQuality> _qualities = const <PlaybackQuality>[];
  List<PlaybackAudioTrack> _audioTracks = const <PlaybackAudioTrack>[];
  List<PlaybackSubtitle> _subtitles = const <PlaybackSubtitle>[];
  String? _selectedQualityId;
  String? _selectedAudioId;
  String? _selectedSubtitleId;

  PlaybackError? _error;
  String? _errorDetail;
  DateTime _lastPositionNotify = DateTime.fromMillisecondsSinceEpoch(0);

  int _diagnosticSeq = 0;
  int? _diagnosticRequestId;
  Stopwatch? _diagnosticClock;
  bool _diagnosticActive = false;
  bool _firstFrameLogged = false;
  bool _metadataLogged = false;

  VideoController get videoController => _videoController;

  String? get videoId => _videoId;

  PlaybackSnapshot get snapshot => PlaybackSnapshot(
        status: _status,
        videoId: _videoId,
        position: _position,
        duration: _duration,
        buffered: _buffered,
        volume: _volume,
        muted: _muted,
        rate: _rate,
        boosted: _boost,
        isLive: _result?.isLive ?? _liveHint,
        qualities: _qualities,
        selectedQualityId: _selectedQualityId,
        audioTracks: _audioTracks,
        selectedAudioId: _selectedAudioId,
        activeAudio: _activeAudio,
        subtitles: _subtitles,
        selectedSubtitleId: _selectedSubtitleId,
        fit: _fit,
        sourceId: _result?.sourceId,
        sourceLabel: _result?.sourceLabel,
        error: _error,
        errorDetail: _errorDetail,
      );

  PlaybackStatus get _status {
    if (_error != null) return PlaybackStatus.error;
    if (_loading || !_ready) return PlaybackStatus.loading;
    if (_completed) return PlaybackStatus.ended;
    if (_buffering) return PlaybackStatus.buffering;
    return _playing ? PlaybackStatus.playing : PlaybackStatus.paused;
  }

  void _bindStreams() {
    _subscriptions.addAll(<StreamSubscription<dynamic>>[
      _player.stream.playing.listen((bool value) {
        _playing = value;
        if (value) {
          _ready = true;
          _completed = false;
        }
        _notify();
      }),
      _player.stream.completed.listen((bool value) {
        if (_loading) return;
        if (value && _brokeOff) {
          _onEngineError('The stream ended before the video did.');
          return;
        }
        if (value) {
          _completed = true;
          _playing = false;
          _wantsToPlay = false;
          _position = _duration;
        }
        _notify();
      }),
      _player.stream.position.listen((Duration value) {
        if (_undoesJump(value)) return;
        _position = value;
        final DateTime now = DateTime.now();
        if (now.difference(_lastPositionNotify) >= const Duration(milliseconds: 180)) {
          _lastPositionNotify = now;
          _notify();
        }
      }),
      _player.stream.duration.listen((Duration value) {
        if (value > Duration.zero) {
          _duration = value;
          _ready = true;
          if (_diagnosticActive && !_firstFrameLogged) {
            _firstFrameLogged = true;
            _diag('first_frame_rendered', sourceId: _result?.sourceId);
          }
        }
        _notify();
      }),
      _player.stream.buffer.listen((Duration value) {
        _buffered = value;
        _notify();
      }),
      _player.stream.buffering.listen((bool value) {
        _buffering = value;
        _notify();
      }),
      _player.stream.error.listen(_onEngineError),
    ]);
  }

  /// A server that stops sending looks to libmpv like the end of the file.
  bool get _brokeOff =>
      !(_result?.isLive ?? false) && _duration > Duration.zero && _duration - _position > const Duration(seconds: 10);

  /// Resolves and opens [videoId]. Safe to call again when the user navigates
  /// between videos; the previous stream is stopped first. [play] is for a
  /// video somebody has already asked to play; otherwise [autoplay] decides.
  Future<void> load(
    String videoId, {
    bool live = false,
    bool force = false,
    Duration startAt = Duration.zero,
    bool? play,
  }) async {
    if (_videoId == videoId &&
        _result != null &&
        !force &&
        _error == null &&
        _liveHint == live) {
      return;
    }
    final int generation = ++_generation;
    _beginDiagnostic();
    _wantsToPlay = play ?? autoplay;
    _resumeAt = startAt;
    _videoId = videoId;
    _liveHint = live;
    _result = null;
    _error = null;
    _errorDetail = null;
    _recoveryAttempts = 0;
    _loading = true;
    _ready = false;
    _playing = false;
    _buffering = false;
    _completed = false;
    _boost = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    _buffered = Duration.zero;
    _qualities = const <PlaybackQuality>[];
    _audioTracks = const <PlaybackAudioTrack>[];
    _subtitles = const <PlaybackSubtitle>[];
    _selectedQualityId = null;
    _selectedAudioId = null;
    _selectedSubtitleId = null;
    _notify();

    try {
      await _player.stop();
      final PlaybackSourceResult result = await _sourceManager.resolve(
        videoId,
        live: live,
        force: force,
        diagnosticRequestId: _diagnosticRequestId,
      );
      if (_disposed || generation != _generation) return;
      _applyResult(result);
      await _open(generation: generation, startAt: startAt);
    } catch (error) {
      if (_disposed || generation != _generation) return;
      _fail(error);
    }
  }

  /// Opens a downloaded file from private storage, bypassing all sources.
  /// [audioPath] is used when the download stored video and audio separately.
  Future<void> loadLocalFile(
    String videoId,
    String videoPath, {
    String? audioPath,
    Duration startAt = Duration.zero,
    bool? play,
  }) async {
    final int generation = ++_generation;
    _beginDiagnostic();
    _wantsToPlay = play ?? autoplay;
    _resumeAt = startAt;
    _heldStart = null;
    _videoId = videoId;
    _liveHint = false;
    _error = null;
    _errorDetail = null;
    _recoveryAttempts = 0;
    _loading = true;
    _ready = false;
    _playing = false;
    _buffering = false;
    _completed = false;
    _boost = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    _buffered = Duration.zero;
    _qualities = const <PlaybackQuality>[];
    _audioTracks = const <PlaybackAudioTrack>[];
    _subtitles = const <PlaybackSubtitle>[];
    _selectedQualityId = null;
    _selectedAudioId = null;
    _selectedSubtitleId = null;
    _notify();

    try {
      await _player.stop();
      if (_disposed || generation != _generation) return;
      final String videoUri = Uri.file(videoPath).toString();
      _applyResult(
        PlaybackSourceResult(
          sourceId: 'local',
          sourceLabel: 'local',
          videoUrl: videoUri,
          qualities: <PlaybackQuality>[
            PlaybackQuality(
              id: 'local',
              label: '',
              height: 0,
              url: videoUri,
              hasAudio: audioPath == null,
            ),
          ],
          audioTracks: audioPath == null
              ? const <PlaybackAudioTrack>[]
              : <PlaybackAudioTrack>[
                  PlaybackAudioTrack(
                    id: 'local-audio',
                    label: '',
                    url: Uri.file(audioPath).toString(),
                    isDefault: true,
                  ),
                ],
        ),
      );
      await _open(generation: generation, startAt: startAt);
    } catch (error) {
      if (_disposed || generation != _generation) return;
      _fail(error);
    }
  }

  void _applyResult(PlaybackSourceResult result) {
    // The voice-over chosen for this video outlives a change of source.
    final PlaybackAudioTrack? chosen = _selectedAudioTrack;
    final bool silent = _selectedAudioId == 'off';
    _result = result;
    _diag('source_selected', sourceId: result.sourceId);
    _qualities = result.qualities;
    _audioTracks = result.audioTracks;
    _subtitles = result.subtitles;
    _selectedQualityId = result.startQuality(maxLines)?.id;
    _selectedAudioId = silent ? 'off' : (chosen == null ? null : result.matching(chosen)?.id);
    _selectedSubtitleId = null;
    _duration = Duration.zero;
    _position = Duration.zero;
    _completed = false;
  }

  /// What is heard: the choice for this video, or else the setting.
  PlaybackAudioTrack? get _activeAudio =>
      _selectedAudioId == 'off' ? null : _selectedAudioTrack ?? _result?.audioTrackFor(_audioLanguage);

  Future<void> _open({
    required int generation,
    required Duration startAt,
  }) async {
    final PlaybackSourceResult? result = _result;
    if (result == null) return;

    _loading = true;
    _ready = false;
    _completed = false;
    _error = null;
    _errorDetail = null;
    _heldStart = null;
    _notify();

    final PlaybackQuality? quality = _selectedQuality;
    _diag('media_open_started', sourceId: result.sourceId);
    try {
      await _limited;
      // Both files at once, while the engine is still opening the first.
      if (_attached) {
        Preloader.load(quality, _separateSound(quality), started: startAt > Duration.zero).ignore();
      }
      final String url = await _addressOf(quality?.url ?? result.videoUrl, quality?.file);
      await ZentroEngine.admit(_player, url);
      if (_disposed || generation != _generation) return;
      // The start is part of the request: a seek sent before the stream has
      // loaded is lost, and the video would begin from zero.
      await _player.open(
        Media(url, httpHeaders: _headers, start: startAt > Duration.zero ? startAt : null),
        play: false,
      );
      if (_disposed || generation != _generation) return;

      await _applyAudioTrack(quality, wait: true, at: startAt);
      await _applySubtitle();
      if (startAt > Duration.zero) {
        _position = startAt;
        if (Platform.isAndroid && !result.isLive) _heldStart = startAt;
      }
      await _player.setRate(_effectiveRate);
      await _player.setVolume(_heardVolume);
      if (_disposed || generation != _generation) return;

      _ready = true;
      _loading = false;
      _notify();
      if (_wantsToPlay) await _player.play();
    } catch (error) {
      if (_disposed || generation != _generation) return;
      // Let the caller decide: load() shows the error, _recover() moves on
      // to the next source instead of surfacing a dead stream URL.
      rethrow;
    }
  }

  Future<String> _addressOf(String url, EngineFile? file) async =>
      file == null || !_attached ? url : await ZentroEngine.addressOf(file);

  /// The sound that has a file of its own beside [quality].
  PlaybackAudioTrack? _separateSound(PlaybackQuality? quality) {
    final PlaybackAudioTrack? track = _activeAudio;
    return track == null || (quality?.hasAudio ?? false) && !(_result?.isVoiceOver(track) ?? false) ? null : track;
  }

  Future<void> _applyAudioTrack(PlaybackQuality? quality, {required bool wait, required Duration at}) async {
    final PlaybackSourceResult? result = _result;
    if (result == null) return;

    if (_selectedAudioId == 'off') {
      await _player.setAudioTrack(AudioTrack.no());
      return;
    }

    final PlaybackAudioTrack? track = _activeAudio;
    // The sound inside the picture's stream is the original. After a voice-over
    // (no [wait]) the original comes from its own stream: the engine's automatic
    // choice could stay with the track that was added.
    if (quality != null && quality.hasAudio && (track == null || wait && !result.isVoiceOver(track))) {
      await _player.setAudioTrack(AudioTrack.auto());
      return;
    }
    if (track == null) return;
    if (wait) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    final int generation = _generation;
    await _player.setAudioTrack(AudioTrack.uri(await _addressOf(track.url, track.file), title: track.label));
    // A sound stream added in the middle is read from its beginning, at the
    // slow pace YouTube gives to such requests: the picture would wait for
    // minutes, or go on in silence. Going to the same place once more moves the
    // sound there at once.
    if (at > Duration.zero && !_disposed && generation == _generation && !result.isLive) await _player.seek(at);
  }

  Future<void> _applySubtitle() async {
    final PlaybackSubtitle? subtitle = _selectedSubtitle;
    if (subtitle == null) {
      await _player.setSubtitleTrack(SubtitleTrack.no());
    } else {
      await _player.setSubtitleTrack(SubtitleTrack.uri(subtitle.url, title: subtitle.label));
    }
  }

  PlaybackQuality? get _selectedQuality {
    for (final PlaybackQuality quality in _qualities) {
      if (quality.id == _selectedQualityId) return quality;
    }
    return _qualities.isEmpty ? null : _qualities.first;
  }

  PlaybackAudioTrack? get _selectedAudioTrack {
    for (final PlaybackAudioTrack track in _audioTracks) {
      if (track.id == _selectedAudioId) return track;
    }
    return null;
  }

  PlaybackSubtitle? get _selectedSubtitle {
    for (final PlaybackSubtitle track in _subtitles) {
      if (track.id == _selectedSubtitleId) return track;
    }
    return null;
  }

  /// Switches quality without creating a new Player. Position and play state
  /// are preserved.
  Future<void> selectQuality(String qualityId) async {
    if (qualityId == _selectedQualityId) return;
    PlaybackQuality? next;
    for (final PlaybackQuality quality in _qualities) {
      if (quality.id == qualityId) {
        next = quality;
        break;
      }
    }
    if (next == null) return;
    final int generation = ++_generation;
    final Duration position = _resumePoint;
    _selectedQualityId = qualityId;
    try {
      await _open(generation: generation, startAt: position);
    } catch (error) {
      if (_disposed || generation != _generation) return;
      _onEngineError('$error');
    }
  }

  /// `null` means automatic, `'off'` disables audio, any other value selects an
  /// explicit audio track from the current source.
  Future<void> selectAudio(String? audioId) async {
    _selectedAudioId = audioId;
    _notify();
    try {
      await _applyAudioTrack(_selectedQuality, wait: false, at: _position);
    } catch (error) {
      _errorDetail = error.toString();
      _notify();
    }
  }

  /// `null` turns subtitles off.
  Future<void> selectSubtitle(String? subtitleId) async {
    _selectedSubtitleId = subtitleId;
    _notify();
    try {
      await _applySubtitle();
    } catch (error) {
      _errorDetail = error.toString();
      _notify();
    }
  }

  void setFit(PlayerFit fit) {
    if (_fit == fit) return;
    _fit = fit;
    _notify();
  }

  void cycleFit() {
    const List<PlayerFit> order = <PlayerFit>[PlayerFit.contain, PlayerFit.cover, PlayerFit.fill];
    setFit(order[(order.indexOf(_fit) + 1) % order.length]);
  }

  Future<void> togglePlay() async {
    _wantsToPlay = _completed || !_playing;
    if (_completed) {
      await _player.seek(Duration.zero);
      _completed = false;
      await _player.play();
      return;
    }
    await _player.playOrPause();
  }

  Future<void> play() {
    _wantsToPlay = true;
    return _player.play();
  }

  Future<void> pause() {
    _wantsToPlay = false;
    return _player.pause();
  }

  Future<void> seek(Duration position) async {
    Duration next = position;
    if (next < Duration.zero) next = Duration.zero;
    if (_duration > Duration.zero && next > _duration) next = _duration;
    _heldStart = null;
    _position = next;
    _resumeAt = next;
    _completed = false;
    _notify();
    await _player.seek(next);
  }

  Future<void> seekBy(Duration delta) => seek(_position + delta);

  Future<void> setVolume(double volume) async {
    final double next = volume.clamp(0, 100).toDouble();
    if (next > 0) {
      _muted = false;
      _volumeBeforeMute = next;
    }
    _volume = next;
    _notify();
    await _player.setVolume(_heardVolume);
  }

  Future<void> setMuted(bool muted) async {
    if (muted == _muted) return;
    if (muted) {
      _volumeBeforeMute = _volume > 0 ? _volume : _volumeBeforeMute;
      _muted = true;
      _volume = 0;
      _notify();
      await _player.setVolume(0);
    } else {
      _muted = false;
      _volume = _volumeBeforeMute <= 0 ? 60 : _volumeBeforeMute;
      _notify();
      await _player.setVolume(_heardVolume);
    }
  }

  double get _heardVolume => _muted ? 0 : _volume * _fade;

  /// 1 is the chosen volume, 0 is silence. The chosen volume stays what it was.
  Future<void> setFade(double fade) async {
    final double next = fade.clamp(0, 1).toDouble();
    if (next == _fade) return;
    final double before = _heardVolume;
    _fade = next;
    if (_heardVolume != before) await _player.setVolume(_heardVolume);
  }

  /// The speed for this and the next videos. A broadcast always goes at 1×.
  Future<void> setRate(double rate) async {
    final double next = rate.clamp(0.25, 4).toDouble();
    if (next == _rate) return;
    _rate = next;
    _notify();
    await _player.setRate(_effectiveRate);
  }

  /// Twice as fast while a finger stays on the picture.
  Future<void> setBoost(bool on) async {
    if (on == _boost) return;
    _boost = on;
    _notify();
    await _player.setRate(_effectiveRate);
  }

  double get _effectiveRate => effectiveRate(_rate, live: _result?.isLive ?? _liveHint, boosted: _boost);

  /// Re-resolves the current video, ignoring cache and cooldowns.
  Future<void> retry() async {
    final String? id = _videoId;
    if (id == null) return;
    await load(id, live: _liveHint, force: true, startAt: _resumePoint);
  }

  /// Stops playback and forgets the current video (mini player close).
  Future<void> stopAndClear() async {
    _diag('request_cancelled', sourceId: _result?.sourceId);
    _diagnosticActive = false;
    _generation++;
    _heldStart = null;
    _videoId = null;
    _result = null;
    _error = null;
    _errorDetail = null;
    _recoveryAttempts = 0;
    _loading = false;
    _ready = false;
    _playing = false;
    _buffering = false;
    _completed = false;
    _boost = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    _buffered = Duration.zero;
    _qualities = const <PlaybackQuality>[];
    _audioTracks = const <PlaybackAudioTrack>[];
    _subtitles = const <PlaybackSubtitle>[];
    _selectedQualityId = null;
    _selectedAudioId = null;
    _selectedSubtitleId = null;
    _notify();
    await _player.stop();
  }

  void _onEngineError(String message) {
    if (_disposed || message.trim().isEmpty) return;
    final String? current = _videoId;
    if (current == null) return;
    // A stream URL that mpv cannot open (403 from a dead instance, expired
    // token, unreachable edge) must not end playback: report the source and
    // re-resolve through the next one, up to three recoveries per load.
    if (_result != null && _result!.sourceId != 'local' && _recoveryAttempts < 3) {
      _recoveryAttempts++;
      final Duration position = _resumePoint;
      _sourceManager.reportEngineFailure(_result!.sourceId);
      _loading = true;
      _ready = false;
      _error = null;
      _errorDetail = null;
      _notify();
      unawaited(_recover(current, position));
      return;
    }
    _error = _classifyError(message);
    _errorDetail = message;
    _loading = false;
    _ready = false;
    _diag('playback_failed', sourceId: _result?.sourceId, detail: 'kind=engine_error');
    _diagnosticActive = false;
    _notify();
  }

  Future<void> _recover(String videoId, Duration position) async {
    while (!_disposed) {
      final int generation = ++_generation;
      try {
        final PlaybackSourceResult result = await _sourceManager.resolve(
          videoId,
          live: _liveHint,
          force: true,
          diagnosticRequestId: _diagnosticRequestId,
        );
        if (_disposed || generation != _generation) return;
        _applyResult(result);
        await _open(generation: generation, startAt: position);
        return;
      } catch (error) {
        if (_disposed || generation != _generation) return;
        final String? failedSource = _result?.sourceId;
        if (failedSource != null) _sourceManager.reportEngineFailure(failedSource);
        if (_recoveryAttempts >= 3) {
          _fail(error);
          return;
        }
        _recoveryAttempts++;
        _error = null;
        _errorDetail = null;
        _loading = true;
        _notify();
      }
    }
  }

  void _fail(Object error) {
    _loading = false;
    _ready = false;
    final String kind = error is PlaybackException
        ? 'all_sources_failed'
        : error is PlaybackSourceException
            ? 'source_error'
            : 'engine_error';
    _diag('playback_failed', sourceId: _result?.sourceId, detail: 'kind=$kind');
    _diagnosticActive = false;
    if (error is PlaybackException) {
      _error = error.allTimedOut ? PlaybackError.timeout : PlaybackError.noStream;
      _errorDetail = error.detail;
    } else if (error is PlaybackSourceException) {
      _error = PlaybackError.noStream;
      _errorDetail = error.message;
    } else {
      _error = _classifyError(error.toString());
      _errorDetail = error.toString();
    }
    _notify();
  }

  PlaybackError _classifyError(String message) {
    final String value = message.toLowerCase();
    if (value.contains('403') || value.contains('forbidden')) return PlaybackError.rejected;
    if (value.contains('404')) return PlaybackError.noStream;
    if (value.contains('timed out') || value.contains('timeout')) return PlaybackError.timeout;
    return PlaybackError.failed;
  }

  /// Called by the video screen when watch-page metadata first arrives, so
  /// diagnostics can separate metadata latency from source resolution.
  void markMetadataReceived() {
    if (_metadataLogged) return;
    _metadataLogged = true;
    _diag('metadata_received');
  }

  void _beginDiagnostic() {
    if (_diagnosticActive) {
      _diag('request_cancelled', sourceId: _result?.sourceId);
    }
    _diagnosticRequestId = ++_diagnosticSeq;
    _diagnosticClock = Stopwatch()..start();
    _diagnosticActive = true;
    _firstFrameLogged = false;
    _metadataLogged = false;
    _diag('request_started');
  }

  void _diag(String event, {String? sourceId, String? detail}) {
    final int? id = _diagnosticRequestId;
    if (id == null || !_diagnosticActive) return;
    PlaybackDiagnostics.instance.log(
      id,
      event,
      sourceId: sourceId,
      elapsed: _diagnosticClock?.elapsed,
      detail: detail,
    );
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    for (final StreamSubscription<dynamic> subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    unawaited(_player.dispose());
    super.dispose();
  }
}

/// What the engine is told: a broadcast cannot run ahead of itself, and a
/// finger on the picture never makes a video slower than it already is.
double effectiveRate(double chosen, {required bool live, required bool boosted}) {
  if (live) return 1;
  return boosted ? math.max(2, chosen) : chosen;
}

/// Immutable view of the controller for the widget layer.
@immutable
class PlaybackSnapshot {
  const PlaybackSnapshot({
    required this.status,
    required this.position,
    required this.duration,
    required this.buffered,
    required this.volume,
    required this.muted,
    required this.rate,
    required this.isLive,
    required this.qualities,
    required this.audioTracks,
    required this.subtitles,
    required this.fit,
    this.videoId,
    this.selectedQualityId,
    this.selectedAudioId,
    this.activeAudio,
    this.selectedSubtitleId,
    this.sourceId,
    this.sourceLabel,
    this.error,
    this.errorDetail,
    this.boosted = false,
  });

  final PlaybackStatus status;
  final String? videoId;
  final Duration position;
  final Duration duration;
  final Duration buffered;
  final double volume;
  final bool muted;
  /// The chosen speed; see [playingRate] for the one that is heard.
  final double rate;

  /// Held at 2× by a finger.
  final bool boosted;
  final bool isLive;
  final List<PlaybackQuality> qualities;
  final String? selectedQualityId;
  final List<PlaybackAudioTrack> audioTracks;
  final String? selectedAudioId;

  /// The voice-over that plays, chosen by the viewer or by the setting.
  final PlaybackAudioTrack? activeAudio;
  final List<PlaybackSubtitle> subtitles;
  final String? selectedSubtitleId;
  final PlayerFit fit;
  final String? sourceId;
  final String? sourceLabel;
  final PlaybackError? error;
  final String? errorDetail;

  bool get isPlaying => status == PlaybackStatus.playing;
  bool get isLoading => status == PlaybackStatus.loading || status == PlaybackStatus.buffering;
  bool get isBuffering => status == PlaybackStatus.buffering;
  bool get hasError => status == PlaybackStatus.error;
  bool get isEnded => status == PlaybackStatus.ended;
  bool get hasEnded => isEnded;

  double get progress {
    if (duration <= Duration.zero) return 0;
    return (position.inMilliseconds / duration.inMilliseconds).clamp(0, 1).toDouble();
  }

  double get bufferedProgress {
    if (duration <= Duration.zero) return 0;
    return (buffered.inMilliseconds / duration.inMilliseconds).clamp(0, 1).toDouble();
  }

  PlaybackQuality? get selectedQuality {
    for (final PlaybackQuality quality in qualities) {
      if (quality.id == selectedQualityId) return quality;
    }
    return qualities.isEmpty ? null : qualities.first;
  }

  PlaybackSubtitle? get selectedSubtitle {
    for (final PlaybackSubtitle subtitle in subtitles) {
      if (subtitle.id == selectedSubtitleId) return subtitle;
    }
    return null;
  }

  double get playingRate => effectiveRate(rate, live: isLive, boosted: boosted);
}
