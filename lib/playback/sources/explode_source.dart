import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../../core/cancellation.dart';
import '../playback_models.dart';
import 'source_utils.dart';
import 'video_source.dart';

/// Direct extraction through `youtube_explode_dart`. This is the primary
/// source because it does not depend on a third-party instance staying online.
///
/// It requests the same public stream manifest that YouTube serves to its web
/// player. It does not authenticate, decrypt DRM-protected media, or remove
/// advertising. Availability can change whenever YouTube changes its player.
class ExplodeSource implements VideoSource {
  const ExplodeSource();

  static const Duration _timeout = Duration(seconds: 18);

  @override
  String get id => 'explode';

  @override
  String get label => 'YouTube (direct)';

  @override
  bool get supportedOnCurrentPlatform => true;

  @override
  Future<PlaybackSourceResult> resolve(String videoId, {bool live = false, RequestCanceller? canceller}) async {
    final YoutubeExplode yt = YoutubeExplode();
    // youtube_explode has no token API; closing its HTTP client is the
    // cancellation mechanism. When the manager cancels us (a faster source
    // won, attempt timeout, user navigated away), close immediately so the
    // in-flight manifest request aborts instead of running to completion.
    canceller?.dioToken.whenCancel.then((_) {
      try {
        yt.close();
      } catch (_) {}
    }).catchError((_) {
      try {
        yt.close();
      } catch (_) {}
      return null;
    });
    try {
      if (canceller?.isCancelled ?? false) {
        throw PlaybackSourceException('cancelled');
      }
      // Captions are optional and must never gate the first frame: fetch
      // them concurrently with the manifest and cap the wait afterwards.
      final Future<List<PlaybackSubtitle>> subtitlesFuture =
          live ? Future<List<PlaybackSubtitle>>.value(const <PlaybackSubtitle>[]) : _subtitles(yt, videoId);
      final StreamManifest manifest =
          await yt.videos.streamsClient.getManifest(videoId).timeout(_timeout);
      if (canceller?.isCancelled ?? false) {
        throw PlaybackSourceException('cancelled');
      }

      if (live) {
        final List<HlsMuxedStreamInfo> muxed =
            manifest.hls.whereType<HlsMuxedStreamInfo>().toList(growable: false);
        if (manifest.hls.isEmpty) {
          throw PlaybackSourceException('Live stream has no HLS manifest.');
        }
        final String url = muxed.isNotEmpty
            ? muxed.withHighestBitrate().url.toString()
            : manifest.hls.withHighestBitrate().url.toString();
        return PlaybackSourceResult(
          sourceId: id,
          sourceLabel: label,
          videoUrl: url,
          isLive: true,
          isHls: true,
        );
      }

      final List<PlaybackAudioTrack> audioTracks = _audioTracks(manifest.audioOnly);
      final bool hasSeparateAudio = audioTracks.isNotEmpty;

      final List<PlaybackQuality> qualities = dedupeQualities(
        <PlaybackQuality>[
          for (final VideoOnlyStreamInfo stream in manifest.videoOnly)
            PlaybackQuality(
              id: '${qualityLabel(stream.videoResolution.height, stream.framerate.framesPerSecond.round())}-video',
              label: qualityLabel(stream.videoResolution.height, stream.framerate.framesPerSecond.round()),
              height: stream.videoResolution.height,
              width: stream.videoResolution.width,
              fps: stream.framerate.framesPerSecond.round(),
              container: stream.container.name,
              codec: stream.videoCodec,
              bitrate: stream.bitrate.bitsPerSecond,
              url: stream.url.toString(),
              hasAudio: false,
            ),
          for (final MuxedStreamInfo stream in manifest.muxed)
            PlaybackQuality(
              id: '${qualityLabel(stream.videoResolution.height, stream.framerate.framesPerSecond.round())}-muxed',
              label: qualityLabel(stream.videoResolution.height, stream.framerate.framesPerSecond.round()),
              height: stream.videoResolution.height,
              width: stream.videoResolution.width,
              fps: stream.framerate.framesPerSecond.round(),
              container: stream.container.name,
              codec: stream.videoCodec,
              bitrate: stream.bitrate.bitsPerSecond,
              url: stream.url.toString(),
              hasAudio: true,
            ),
        ],
        hasSeparateAudio: hasSeparateAudio,
      );

      if (qualities.isEmpty) {
        throw PlaybackSourceException('No progressive or adaptive streams were returned.');
      }

      final List<PlaybackSubtitle> subtitles = await subtitlesFuture.timeout(
        const Duration(seconds: 2),
        onTimeout: () => const <PlaybackSubtitle>[],
      );

      return PlaybackSourceResult(
        sourceId: id,
        sourceLabel: label,
        videoUrl: qualities.first.url,
        qualities: qualities,
        audioTracks: audioTracks,
        subtitles: subtitles,
      );
    } on PlaybackSourceException {
      rethrow;
    } catch (error) {
      if (canceller?.isCancelled ?? false) {
        throw PlaybackSourceException('cancelled');
      }
      throw PlaybackSourceException(_describe(error));
    } finally {
      yt.close();
    }
  }

  List<PlaybackAudioTrack> _audioTracks(List<AudioOnlyStreamInfo> streams) {
    final Map<String, AudioOnlyStreamInfo> best = <String, AudioOnlyStreamInfo>{};
    for (final AudioOnlyStreamInfo stream in streams) {
      final String key = stream.audioTrack?.id ?? 'default';
      final AudioOnlyStreamInfo? current = best[key];
      if (current == null || stream.bitrate.bitsPerSecond > current.bitrate.bitsPerSecond) {
        best[key] = stream;
      }
    }
    return <PlaybackAudioTrack>[
      for (final MapEntry<String, AudioOnlyStreamInfo> entry in best.entries)
        PlaybackAudioTrack(
          id: entry.key,
          label: entry.value.audioTrack?.displayName.isNotEmpty == true
              ? entry.value.audioTrack!.displayName
              : (entry.key == 'default' ? 'Default audio' : languageName(entry.key)),
          languageCode: entry.value.audioTrack?.id,
          url: entry.value.url.toString(),
          bitrate: entry.value.bitrate.bitsPerSecond,
          isDefault: entry.value.audioTrack?.audioIsDefault ?? entry.key == 'default',
        ),
    ];
  }

  Future<List<PlaybackSubtitle>> _subtitles(YoutubeExplode yt, String videoId) async {
    try {
      final ClosedCaptionManifest manifest = await yt.videos.closedCaptions
          .getManifest(videoId, formats: const <ClosedCaptionFormat>[ClosedCaptionFormat.vtt])
          .timeout(const Duration(seconds: 8));
      final Map<String, ClosedCaptionTrackInfo> tracks = <String, ClosedCaptionTrackInfo>{};
      for (final ClosedCaptionTrackInfo track in manifest.tracks) {
        final String key = '${track.language.code}|${track.isAutoGenerated ? 'auto' : 'manual'}';
        tracks.putIfAbsent(key, () => track);
      }
      return <PlaybackSubtitle>[
        for (final ClosedCaptionTrackInfo track in tracks.values)
          PlaybackSubtitle(
            id: subtitleId(track.language.name, track.language.code, track.isAutoGenerated),
            label: track.language.name.isEmpty ? languageName(track.language.code) : track.language.name,
            languageCode: track.language.code,
            url: track.url.toString(),
            isAutoGenerated: track.isAutoGenerated,
          ),
      ];
    } catch (_) {
      // Captions are optional; a failure must not make the video unplayable.
      return const <PlaybackSubtitle>[];
    }
  }

  String _describe(Object error) {
    final String text = error.toString();
    if (text.contains('VideoUnavailable')) {
      return 'The video is unavailable, private, or blocked in this region.';
    }
    if (text.contains('TimeoutException')) return 'The request timed out.';
    if (text.contains('SocketException')) return 'The network connection failed.';
    return text.length > 220 ? '${text.substring(0, 220)}…' : text;
  }
}
