import 'dart:async';

import 'package:dio/dio.dart';

import '../../core/cancellation.dart';
import '../playback_models.dart';
import 'source_utils.dart';
import 'video_source.dart';

/// Resolves streams through a public Invidious API instance.
///
/// Invidious exposes muxed `formatStreams`, adaptive `adaptiveFormats`, and
/// captions. Like Piped it is community hosted, so the source walks a short
/// list of known instances with a hard timeout and never retries forever.
class InvidiousSource implements VideoSource {
  InvidiousSource({
    List<String>? instances,
    this._instanceTimeout = const Duration(seconds: 5),
  }) : _instances = instances ?? _defaultInstances;

  /// Ordered by observed health. Invidious instances come and go, so this list
  /// is a hint rather than a guarantee; every entry is tried at most once.
  ///
  /// Only instances that expose the `/api/v1` JSON API can serve this source.
  /// Front-end-only instances answer the API with HTML or 403 and are skipped
  /// by the parser.
  static const List<String> _defaultInstances = <String>[
    'https://yt.chocolatemoo53.com',
    'https://inv.nadeko.net',
    'https://invidious.nerdvpn.de',
    'https://yewtu.be',
  ];

  final List<String> _instances;
  final Duration _instanceTimeout;

  @override
  String get id => 'invidious';

  @override
  String get label => 'Invidious';

  @override
  bool get supportedOnCurrentPlatform => true;

  @override
  Future<PlaybackSourceResult> resolve(String videoId, {bool live = false, RequestCanceller? canceller}) async {
    if (_instances.isEmpty) {
      throw PlaybackSourceException('No Invidious instance is configured.');
    }
    // Instances are tried in parallel, first success wins: a dead primary
    // instance must not serially burn its timeout before the healthy one
    // is attempted. Losers are cancelled through the shared token.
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
            '$root/api/v1/videos/$videoId',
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
    final bool live = liveHint || asBool(data['liveNow']);
    if (live) {
      final String? manifest = _absolute(
        asString(data['hlsUrl']) ?? asString(data['dashUrl']),
        root,
      );
      if (manifest == null) {
        throw PlaybackSourceException('This instance has no live manifest.');
      }
      return PlaybackSourceResult(
        sourceId: id,
        sourceLabel: label,
        videoUrl: manifest,
        isLive: true,
        isHls: asString(data['hlsUrl']) != null,
      );
    }

    final List<PlaybackQuality> candidates = <PlaybackQuality>[];
    final List<dynamic> muxed = data['formatStreams'] is List ? data['formatStreams'] as List<dynamic> : const <dynamic>[];
    final List<dynamic> adaptive =
        data['adaptiveFormats'] is List ? data['adaptiveFormats'] as List<dynamic> : const <dynamic>[];

    for (final dynamic entry in muxed) {
      if (entry is! Map) continue;
      final Map<String, dynamic> stream = entry.cast<String, dynamic>();
      final String? url = _absolute(asString(stream['url']), root);
      if (url == null) continue;
      final int height = _height(stream);
      final int? fps = asInt(stream['fps']);
      candidates.add(
        PlaybackQuality(
          id: '${qualityLabel(height, fps)}-muxed',
          label: qualityLabel(height, fps),
          height: height,
          width: _width(stream),
          fps: fps,
          container: asString(stream['container']),
          codec: asString(stream['encoding']),
          bitrate: asInt(stream['bitrate']),
          url: url,
          hasAudio: true,
        ),
      );
    }

    final List<PlaybackAudioTrack> audioTracks = <PlaybackAudioTrack>[];
    Map<String, dynamic>? bestAudio;
    for (final dynamic entry in adaptive) {
      if (entry is! Map) continue;
      final Map<String, dynamic> stream = entry.cast<String, dynamic>();
      final String? url = _absolute(asString(stream['url']), root);
      if (url == null) continue;
      final String type = (asString(stream['type']) ?? '').toLowerCase();
      if (type.startsWith('video/')) {
        final int height = _height(stream);
        final int? fps = asInt(stream['fps']);
        candidates.add(
          PlaybackQuality(
            id: '${qualityLabel(height, fps)}-video',
            label: qualityLabel(height, fps),
            height: height,
            width: _width(stream),
            fps: fps,
            container: asString(stream['container']),
            codec: asString(stream['encoding']),
            bitrate: asInt(stream['bitrate']),
            url: url,
            hasAudio: false,
          ),
        );
      } else if (type.startsWith('audio/')) {
        final Map<String, dynamic> candidate = Map<String, dynamic>.from(stream)..['url'] = url;
        if (bestAudio == null || _audioScore(candidate) > _audioScore(bestAudio)) {
          bestAudio = candidate;
        }
      }
    }

    if (bestAudio != null) {
      final int? bitrate = asInt(bestAudio['bitrate']);
      audioTracks.add(
        PlaybackAudioTrack(
          id: 'default',
          label: asString(bestAudio['audioQuality']) ??
              (bitrate != null ? '${(bitrate / 1000).round()} kbps' : 'Default audio'),
          url: bestAudio['url'] as String,
          bitrate: bitrate,
          isDefault: true,
        ),
      );
    }

    final List<PlaybackQuality> qualities = dedupeQualities(
      candidates,
      hasSeparateAudio: audioTracks.isNotEmpty,
    );
    if (qualities.isEmpty) {
      throw PlaybackSourceException('This Invidious instance returned no video streams.');
    }

    return PlaybackSourceResult(
      sourceId: id,
      sourceLabel: label,
      videoUrl: qualities.first.url,
      qualities: qualities,
      audioTracks: audioTracks,
      subtitles: _subtitles(data['captions'], root),
    );
  }

  int _audioScore(Map<String, dynamic> stream) {
    final int bitrate = asInt(stream['bitrate']) ?? 0;
    final String container = (asString(stream['container']) ?? '').toLowerCase();
    final int preference = container == 'mp4' ? 2 : (container == 'webm' ? 1 : 0);
    return bitrate * 10 + preference;
  }

  int _height(Map<String, dynamic> stream) {
    final String? resolution = asString(stream['resolution']);
    if (resolution != null && resolution.contains('x')) {
      final List<String> parts = resolution.split('x');
      if (parts.length == 2) {
        final int? value = int.tryParse(parts[1]);
        if (value != null) return value;
      }
    }
    final String? size = asString(stream['size']);
    if (size != null && size.contains('x')) {
      final List<String> parts = size.split('x');
      if (parts.length == 2) {
        final int? value = int.tryParse(parts[1]);
        if (value != null) return value;
      }
    }
    return heightFromQuality(asString(stream['qualityLabel']) ?? asString(stream['quality']), null);
  }

  int? _width(Map<String, dynamic> stream) {
    final String? resolution = asString(stream['resolution']) ?? asString(stream['size']);
    if (resolution == null || !resolution.contains('x')) return null;
    return int.tryParse(resolution.split('x').first);
  }

  List<PlaybackSubtitle> _subtitles(Object? raw, String root) {
    if (raw is! List) return const <PlaybackSubtitle>[];
    final List<PlaybackSubtitle> result = <PlaybackSubtitle>[];
    for (final dynamic entry in raw) {
      if (entry is! Map) continue;
      final Map<String, dynamic> track = entry.cast<String, dynamic>();
      final String? url = _absolute(asString(track['url']), root);
      if (url == null) continue;
      final String? code = asString(track['language_code']) ?? asString(track['languageCode']);
      final String label = asString(track['label']) ?? languageName(code);
      result.add(
        PlaybackSubtitle(
          id: subtitleId(label, code, false),
          label: label,
          languageCode: code,
          url: url,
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
