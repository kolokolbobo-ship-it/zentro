import '../playback_models.dart';

/// Contract implemented by every video source. The player controller and UI
/// only know this interface, never a concrete extractor.
abstract class VideoSource {
  /// Stable identifier used in diagnostics and UI.
  String get id;

  /// Human readable name shown in the source picker and error messages.
  String get label;

  /// Whether this source can run on the current platform. NewPipe, for
  /// example, would be Android-only and would override this to `false` on
  /// Windows.
  bool get supportedOnCurrentPlatform;

  /// Resolves normalized playback data for [videoId].
  ///
  /// Implementations must throw [PlaybackSourceException] on a recoverable
  /// failure so the source manager can try the next source.
  Future<PlaybackSourceResult> resolve(String videoId, {bool live = false});
}
