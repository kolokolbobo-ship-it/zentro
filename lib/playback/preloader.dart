import 'dart:async';

import '../core/cancellation.dart';
import '../engine/zentro_engine.dart';
import 'playback_models.dart';
import 'source_manager.dart';

/// Loads the beginning of the one video that somebody is about to open: its
/// streams, and then two seconds of the picture in the starting quality and of
/// the sound in the chosen language. Nothing else, and never two at a time.
class Preloader {
  Preloader(this._sources, {required this._enabled, required this._maxLines, required this._language});

  /// What the player opens with, see [ZentroEngine.addressOf].
  static const Duration beginning = Duration(seconds: 2);

  final SourceManager _sources;
  final bool Function() _enabled;
  final int? Function() _maxLines;
  final String Function() _language;

  Timer? _pause;
  RequestCanceller? _canceller;

  /// Somebody points at [videoId]. Waits [after], so that a mouse on its way
  /// across the page loads nothing. [started] videos go on from a later place,
  /// and of them only the header is of use.
  void hint(String videoId, {Duration after = const Duration(milliseconds: 250), bool started = false}) {
    stop();
    if (!_enabled()) return;
    _pause = Timer(after, () => unawaited(_load(videoId, started)));
  }

  /// The attention went elsewhere. What a player already uses stays.
  void stop() {
    _pause?.cancel();
    _canceller?.cancel();
    _canceller = null;
    _sources.cancelAhead();
  }

  Future<void> _load(String videoId, bool started) async {
    final RequestCanceller canceller = _canceller = RequestCanceller();
    try {
      final PlaybackSourceResult result = await _sources.resolve(videoId, ahead: true);
      if (canceller.isCancelled || result.isLive) return;
      final PlaybackQuality? quality = result.startQuality(_maxLines());
      await load(quality, result.trackBeside(quality, _language()), started: started, canceller: canceller);
    } catch (_) {
      // Only ahead of time: the player asks again and tells what is wrong.
    }
  }

  /// Loads the beginnings of the two files at once.
  static Future<void> load(
    PlaybackQuality? quality,
    PlaybackAudioTrack? track, {
    bool started = false,
    RequestCanceller? canceller,
  }) => Future.wait(<Future<void>>[
    for (final EngineFile? file in <EngineFile?>[quality?.file, track?.file])
      if (file != null) ZentroEngine.preload(file, length: started ? Duration.zero : beginning, canceller: canceller),
  ]);
}
