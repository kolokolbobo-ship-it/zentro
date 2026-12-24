import 'dart:convert';

import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../../core/cancellation.dart';
import '../playback_models.dart';
import 'source_utils.dart';
import 'video_source.dart';

/// What the direct extraction asks YouTube as, best first.
///
/// The client the package uses by itself gets addresses that YouTube then
/// answers with 403, for most videos. Its own way out, the `tv` client, gets
/// streams without an address and hides that behind "No host specified in URI".
/// `VISIONOS` is what yt-dlp uses where it cannot run YouTube's scripts:
/// https://github.com/yt-dlp/yt-dlp/blob/master/yt_dlp/extractor/youtube/_base.py
const List<YoutubeApiClient> kYoutubeClients = <YoutubeApiClient>[
  YoutubeApiClient(<String, dynamic>{
    'context': <String, dynamic>{
      'client': <String, dynamic>{
        'clientName': 'VISIONOS',
        'clientVersion': '1.02',
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice17,1',
        'userAgent':
            'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15',
        'osName': 'visionOS',
        'osVersion': '26.5.23O471',
        'hl': 'en',
        'timeZone': 'UTC',
        'utcOffsetMinutes': 0,
      },
    },
  }, 'https://www.youtube.com/youtubei/v1/player?prettyPrint=false'),
  YoutubeApiClient.androidSdkless,
];

/// Remembers the live playlist named in YouTube's answer about a video, which
/// the package does not hand out.
class PlayerAnswers extends YoutubeHttpClient {
  String? hlsManifestUrl;

  @override
  Future<String> postString(
    dynamic url, {
    Map<String, dynamic>? body,
    Map<String, String> headers = const <String, String>{},
    bool validate = true,
  }) async {
    final String answer = await super.postString(url, body: body, headers: headers, validate: validate);
    remember(answer);
    return answer;
  }

  void remember(String answer) {
    if (jsonDecode(answer) case {'streamingData': {'hlsManifestUrl': final String url}}) hlsManifestUrl = url;
  }
}

/// The address of the best stream in a live [playlist], or null when its sound
/// comes separately and the player needs the whole playlist. Given the whole,
/// libmpv also opens the subtitles, and on a running broadcast waits for them
/// for good.
String? bestVariant(String playlist) {
  final List<String> lines = playlist.split('\n').map((String line) => line.trim()).toList();
  String? best;
  int most = -1;
  for (int i = 0; i + 1 < lines.length; i++) {
    if (!lines[i].startsWith('#EXT-X-STREAM-INF:')) continue;
    if (lines[i].contains(RegExp('[:,]AUDIO='))) return null;
    final int rate = int.tryParse(RegExp(r'[:,]BANDWIDTH=(\d+)').firstMatch(lines[i])?.group(1) ?? '') ?? 0;
    final String? url = webAddress(lines[i + 1], '');
    if (url != null && rate > most) (best, most) = (url, rate);
  }
  return best;
}

typedef ManifestLoader = Future<StreamManifest> Function(YoutubeExplode yt, PlayerAnswers http, String videoId, YoutubeApiClient client);

Future<StreamManifest> _load(YoutubeExplode yt, PlayerAnswers http, String videoId, YoutubeApiClient client) =>
    yt.videos.streamsClient.getManifest(videoId, ytClients: <YoutubeApiClient>[client]);

/// Direct extraction through `youtube_explode_dart`. This is the primary
/// source because it does not depend on a third-party instance staying online.
///
/// It requests the same public stream manifest that YouTube serves to its web
/// player. It does not authenticate, decrypt DRM-protected media, or remove
/// advertising. Availability can change whenever YouTube changes its player.
class ExplodeSource implements VideoSource {
  const ExplodeSource({this.load = _load});

  final ManifestLoader load;

  static const Duration _timeout = Duration(seconds: 18);

  @override
  String get id => 'explode';

  @override
  String get label => 'YouTube (direct)';

  @override
  bool get supportedOnCurrentPlatform => true;

  @override
  Future<PlaybackSourceResult> resolve(String videoId, {bool live = false, RequestCanceller? canceller}) async {
    final PlayerAnswers http = PlayerAnswers();
    final YoutubeExplode yt = YoutubeExplode(httpClient: http);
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
      if (live) {
        return PlaybackSourceResult(
          sourceId: id,
          sourceLabel: label,
          videoUrl: await _broadcast(yt, http, videoId, canceller).timeout(_timeout),
          isLive: true,
          isHls: true,
        );
      }

      final StreamManifest manifest = await _manifest(yt, http, videoId, canceller).timeout(_timeout);
      if (canceller?.isCancelled ?? false) {
        throw PlaybackSourceException('cancelled');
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

  /// The first client that gets streams. When none does, the first failure is
  /// the one to tell: the later clients are only second best.
  Future<StreamManifest> _manifest(YoutubeExplode yt, PlayerAnswers http, String videoId, RequestCanceller? canceller) async {
    Object? failure;
    StackTrace? trace;
    for (final YoutubeApiClient client in kYoutubeClients) {
      if (canceller?.isCancelled ?? false) throw PlaybackSourceException('cancelled');
      try {
        return await load(yt, http, videoId, client);
      } catch (error, stack) {
        failure ??= error;
        trace ??= stack;
      }
    }
    Error.throwWithStackTrace(failure!, trace!);
  }

  /// The best stream of a broadcast.
  Future<String> _broadcast(YoutubeExplode yt, PlayerAnswers http, String videoId, RequestCanceller? canceller) async {
    try {
      await _manifest(yt, http, videoId, canceller);
    } catch (_) {
      // The package looks for the length of every stream, and a broadcast that
      // is still going on has none. The address came before that.
      if (http.hlsManifestUrl == null) rethrow;
    }
    final String? url = webAddress(http.hlsManifestUrl, '');
    if (url == null) throw PlaybackSourceException('Live stream has no HLS manifest.');
    try {
      return bestVariant(await http.getString(url)) ?? url;
    } catch (_) {
      return url;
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
        _audioTrack(entry.key, entry.value),
    ];
  }

  PlaybackAudioTrack _audioTrack(String key, AudioOnlyStreamInfo stream) {
    final String name = stream.audioTrack?.displayName ?? '';
    final String? kind = audioTags(stream.url.toString()).kind;
    return PlaybackAudioTrack(
      id: key,
      label: name.isNotEmpty ? name : (key == 'default' ? '' : languageName(key.split('.').first)),
      languageCode: stream.audioTrack?.id,
      url: stream.url.toString(),
      bitrate: stream.bitrate.bitsPerSecond,
      isDefault: stream.audioTrack?.audioIsDefault ?? key == 'default',
      // The clients above ask in English.
      isOriginal: kind == 'original' || name.toLowerCase().contains('original'),
      isDescriptive: kind == 'descriptive' || name.toLowerCase().contains('descriptive'),
    );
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
