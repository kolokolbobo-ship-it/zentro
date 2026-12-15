import 'dart:async';

import 'package:dio/dio.dart';

import '../../core/cancellation.dart';
import '../playback_models.dart';
import 'source_utils.dart';
import 'video_source.dart';

/// Resolves streams through a public Piped API instance.
///
/// Piped returns muxed and video-only streams plus separate audio streams and
/// captions. Instances are community-run and can disappear, so several known
/// endpoints are tried in order with a hard per-instance timeout.
class PipedSource implements VideoSource {
  PipedSource({
    List<String>? instances,
    this._instanceTimeout = const Duration(seconds: 4),
  }) : _instances = instances ?? _defaultInstances;

  static const List<String> _defaultInstances = <String>[
    'https://pipedapi.kavin.rocks',
    'https://pipedapi.adminforge.de',
    'https://api.piped.private.coffee',
  ];

  final List<String> _instances;
  final Duration _instanceTimeout;

  @override
  String get id => 'piped';

  @override
  String get label => 'Piped';

  @override
  bool get supportedOnCurrentPlatform => true;

  @override
  Future<PlaybackSourceResult> resolve(String videoId, {bool live = false, RequestCanceller? canceller}) async {
    if (_instances.isEmpty) {
      throw PlaybackSourceException('No Piped instance is configured.');
    }
    // Parallel first-success-wins across instances (see InvidiousSource):
    // dead instances fail fast instead of serially consuming timeouts.
    final RequestCanceller token = canceller ?? RequestCanceller();
    final Completer<PlaybackSourceResult> completer = Completer<PlaybackSourceResult>();
    final List<String> failures = <String>[];
    int pending = _instances.length;
    bool settled = false;

    void onFailure(String host, String message) {
      if (settled) return;
      failures.add('$host: $message');
      pending--;
      if (pending == 0 && !completer.isCompleted) {
        completer.completeError(PlaybackSourceException(failures.join('; ')));
      }
    }

    for (final String base in _instances) {
      unawaited(() async {
        final Dio client = Dio(
          BaseOptions(
            connectTimeout: _instanceTimeout,
            receiveTimeout: _instanceTimeout,
            sendTimeout: _instanceTimeout,
            responseType: ResponseType.json,
            headers: const <String, String>{'Accept': 'application/json'},
          ),
        );
        try {
          final String root = base.replaceAll(RegExp(r'/+$'), '');
          final Response<Map<String, dynamic>> response = await client.get<Map<String, dynamic>>(
            '$root/streams/$videoId',
            cancelToken: token.dioToken,
          );
          if (settled) return;
          final Map<String, dynamic>? data = response.data;
          if (data == null) throw const FormatException('Empty response.');
          final PlaybackSourceResult result = _parse(data, root, live);
          if (settled) return;
          settled = true;
          token.cancel('instance-selected');
          completer.complete(result);
        } catch (error) {
          if (token.isCancelled && settled) return;
          onFailure(_host(base), _describe(error));
        } finally {
          client.close(force: true);
        }
      }());
    }
    try {
      return await completer.future;
    } finally {
      if (!settled) token.cancel('done');
    }
  }

  PlaybackSourceResult _parse(Map<String, dynamic> data, String root, bool liveHint) {
    final bool live = liveHint || asBool(data['livestream']);
    if (live) {
      final String? hls = _absolute(asString(data['hls']), root);
      if (hls == null) throw PlaybackSourceException('This instance has no live HLS stream.');
      return PlaybackSourceResult(
        sourceId: id,
        sourceLabel: label,
        videoUrl: hls,
        isLive: true,
        isHls: true,
      );
    }

    final List<dynamic> rawVideo = data['videoStreams'] is List ? data['videoStreams'] as List<dynamic> : const <dynamic>[];
    final List<dynamic> rawAudio = data['audioStreams'] is List ? data['audioStreams'] as List<dynamic> : const <dynamic>[];

    final List<PlaybackAudioTrack> audioTracks = _audioTracks(rawAudio, root);
    final bool hasSeparateAudio = audioTracks.isNotEmpty;

    final List<PlaybackQuality> candidates = <PlaybackQuality>[];
    for (final dynamic entry in rawVideo) {
      if (entry is! Map) continue;
      final Map<String, dynamic> stream = entry.cast<String, dynamic>();
      final String? url = _absolute(asString(stream['url']), root);
      if (url == null) continue;
      final String? quality = asString(stream['quality']);
      final int height = heightFromQuality(quality, asInt(stream['height']));
      final int? fps = fpsFromQuality(quality, asInt(stream['fps']));
      final bool videoOnly = asBool(stream['videoOnly']);
      candidates.add(
        PlaybackQuality(
          id: '${qualityLabel(height, fps)}-${videoOnly ? 'video' : 'muxed'}',
          label: qualityLabel(height, fps),
          height: height,
          width: asInt(stream['width']),
          fps: fps,
          container: asString(stream['format']),
          codec: asString(stream['codec']),
          bitrate: asInt(stream['bitrate']),
          url: url,
          hasAudio: !videoOnly,
        ),
      );
    }

    final List<PlaybackQuality> qualities = dedupeQualities(candidates, hasSeparateAudio: hasSeparateAudio);
    if (qualities.isEmpty) {
      throw PlaybackSourceException('This Piped instance returned no video streams.');
    }

    final List<PlaybackSubtitle> subtitles = _subtitles(data['subtitles'], root);

    return PlaybackSourceResult(
      sourceId: id,
      sourceLabel: label,
      videoUrl: qualities.first.url,
      qualities: qualities,
      audioTracks: audioTracks,
      subtitles: subtitles,
    );
  }

  List<PlaybackAudioTrack> _audioTracks(List<dynamic> raw, String root) {
    final Map<String, Map<String, dynamic>> best = <String, Map<String, dynamic>>{};
    for (final dynamic entry in raw) {
      if (entry is! Map) continue;
      final Map<String, dynamic> stream = entry.cast<String, dynamic>();
      final String? url = _absolute(asString(stream['url']), root);
      if (url == null) continue;
      final String key = asString(stream['audioTrackId']) ??
          asString(stream['audioTrackLocale']) ??
          'default';
      final Map<String, dynamic> candidate = Map<String, dynamic>.from(stream)..['url'] = url;
      final Map<String, dynamic>? current = best[key];
      if (current == null || (asInt(candidate['bitrate']) ?? 0) > (asInt(current['bitrate']) ?? 0)) {
        best[key] = candidate;
      }
    }

    bool defaultAssigned = false;
    final List<PlaybackAudioTrack> tracks = <PlaybackAudioTrack>[];
    for (final MapEntry<String, Map<String, dynamic>> entry in best.entries) {
      final String? type = asString(entry.value['audioTrackType'])?.toLowerCase();
      final bool isOriginal = (type ?? '').contains('original');
      final bool isDescriptive = (type ?? '').contains('descriptive');
      final String? locale = asString(entry.value['audioTrackLocale']);
      final String? name = asString(entry.value['audioTrackName']);
      final bool isDefault = !defaultAssigned && (isOriginal || best.length == 1);
      if (isDefault) defaultAssigned = true;
      tracks.add(
        PlaybackAudioTrack(
          id: entry.key,
          label: name ?? (locale != null ? languageName(locale) : (isOriginal ? 'Original' : 'Default audio')),
          languageCode: locale ?? (entry.key == 'default' ? null : entry.key),
          url: entry.value['url'] as String,
          bitrate: asInt(entry.value['bitrate']),
          isDefault: isDefault,
          isDescriptive: isDescriptive,
        ),
      );
    }
    tracks.sort((PlaybackAudioTrack a, PlaybackAudioTrack b) {
      if (a.isDescriptive != b.isDescriptive) return a.isDescriptive ? 1 : -1;
      if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
      return a.label.compareTo(b.label);
    });
    return tracks;
  }

  List<PlaybackSubtitle> _subtitles(Object? raw, String root) {
    if (raw is! List) return const <PlaybackSubtitle>[];
    final List<PlaybackSubtitle> result = <PlaybackSubtitle>[];
    for (final dynamic entry in raw) {
      if (entry is! Map) continue;
      final Map<String, dynamic> track = entry.cast<String, dynamic>();
      final String? url = _absolute(asString(track['url']), root);
      if (url == null) continue;
      final String? code = asString(track['code']);
      final String label = asString(track['name']) ?? languageName(code);
      final bool auto = asBool(track['autoGenerated']);
      result.add(
        PlaybackSubtitle(
          id: subtitleId(label, code, auto),
          label: label,
          languageCode: code,
          url: url,
          isAutoGenerated: auto,
        ),
      );
    }
    return result;
  }

  String? _absolute(String? url, String root) {
    if (url == null || url.isEmpty) return null;
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
    if (url.startsWith('/')) return '$root$url';
    return url;
  }

  String _host(String url) {
    try {
      return Uri.parse(url).host;
    } catch (_) {
      return url;
    }
  }

  String _describe(Object error) {
    if (error is DioException) {
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout) {
        return 'timeout';
      }
      final int? status = error.response?.statusCode;
      if (status != null) return 'HTTP $status';
      return error.type.name;
    }
    if (error is FormatException) return 'invalid response';
    return error.toString();
  }
}
