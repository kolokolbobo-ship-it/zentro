import 'dart:async';

import 'package:dio/dio.dart';

import 'playback_models.dart';
import 'sources/explode_source.dart';
import 'sources/invidious_source.dart';
import 'sources/piped_source.dart';
import 'sources/video_source.dart';

/// Coordinates the registered [VideoSource]s: ordered fallback, per-source
/// timeout, short-lived result cache, and failure cooldowns.
///
/// The manager never retries a source in a loop. Each resolve attempts every
/// compatible source at most once, then returns a single error that explains
/// what each source said.
class SourceManager {
  SourceManager({
    List<VideoSource>? sources,
    this.cacheTtl = const Duration(minutes: 10),
    this.failureCooldown = const Duration(minutes: 2),
    this.attemptTimeout = const Duration(seconds: 25),
    this.probeUrls = true,
  }) : sources = List<VideoSource>.unmodifiable(sources ??
            <VideoSource>[
              InvidiousSource(),
              PipedSource(),
              const ExplodeSource(),
            ]);

  final List<VideoSource> sources;
  final Duration cacheTtl;
  final Duration failureCooldown;
  final Duration attemptTimeout;

  /// Range-probe resolved stream URLs before handing them to the player.
  /// Public instances routinely return expired/IP-bound googlevideo URLs
  /// that mpv then fails to open ("Failed to open …"); probing lets the
  /// manager skip such a source immediately and fall through to the next.
  final bool probeUrls;

  final Map<String, _CachedResult> _cache = <String, _CachedResult>{};
  final Map<String, DateTime> _coolingUntil = <String, DateTime>{};
  final Map<String, Future<PlaybackSourceResult>> _inFlight = <String, Future<PlaybackSourceResult>>{};

  bool isCoolingDown(String sourceId, {DateTime? now}) {
    final DateTime? until = _coolingUntil[sourceId];
    if (until == null) return false;
    return until.isAfter(now ?? DateTime.now());
  }

  /// Called by the controller when the engine fails to open a stream that a
  /// source successfully resolved. The next retry will prefer another source.
  void reportEngineFailure(String sourceId) {
    _coolingUntil[sourceId] = DateTime.now().add(failureCooldown);
    _cache.removeWhere((String _, _CachedResult value) => value.result.sourceId == sourceId);
  }

  /// Returns the cached result for [videoId] if it is still fresh.
  PlaybackSourceResult? cached(String videoId, {bool live = false, DateTime? now}) {
    final String key = _key(videoId, live);
    final _CachedResult? entry = _cache[key];
    if (entry == null) return null;
    if ((now ?? DateTime.now()).difference(entry.createdAt) > cacheTtl) {
      _cache.remove(key);
      return null;
    }
    return entry.result;
  }

  /// Resolves [videoId] with ordered fallback.
  ///
  /// A valid cache entry wins unless [force] is true. Concurrent calls for the
  /// same video share one future so a UI rebuild cannot start duplicate
  /// network requests.
  Future<PlaybackSourceResult> resolve(
    String videoId, {
    bool live = false,
    bool force = false,
  }) {
    if (videoId.trim().isEmpty) {
      return Future<PlaybackSourceResult>.error(
        PlaybackException('No video id was supplied.'),
      );
    }
    final String key = _key(videoId, live);
    if (!force) {
      final PlaybackSourceResult? hit = cached(videoId, live: live);
      if (hit != null) return Future<PlaybackSourceResult>.value(hit);
      final Future<PlaybackSourceResult>? pending = _inFlight[key];
      if (pending != null) return pending;
    }

    final Future<PlaybackSourceResult> future = _resolveInternal(videoId, live: live);
    _inFlight[key] = future;
    return future.whenComplete(() {
      if (identical(_inFlight[key], future)) _inFlight.remove(key);
    });
  }

  Future<PlaybackSourceResult> _resolveInternal(
    String videoId, {
    required bool live,
  }) async {
    final DateTime now = DateTime.now();
    final List<VideoSource> supported =
        sources.where((VideoSource source) => source.supportedOnCurrentPlatform).toList(growable: false);
    // Healthy sources go first, but a cooling source is only deprioritised, not
    // banned: if everything else fails (or every source is cooling down), the
    // user's explicit request still tries the full list once.
    final List<VideoSource> ready = supported
        .where((VideoSource source) => !isCoolingDown(source.id, now: now))
        .toList(growable: false);
    final List<VideoSource> cooling = supported
        .where((VideoSource source) => isCoolingDown(source.id, now: now))
        .toList(growable: false);
    final List<VideoSource> ordered = <VideoSource>[...ready, ...cooling];

    final List<SourceAttempt> attempts = <SourceAttempt>[];
    for (final VideoSource source in ordered) {
      try {
        final PlaybackSourceResult result =
            await source.resolve(videoId, live: live).timeout(attemptTimeout);
        if (result.videoUrl.trim().isEmpty) {
          throw PlaybackSourceException('The source returned an empty stream URL.');
        }
        if (probeUrls && !result.isLive && !result.isHls) {
          final bool videoOk = await _probeUrl(result.videoUrl);
          final bool audioOk = result.audioTracks.isEmpty ||
              await _probeUrl(result.audioTracks.first.url);
          if (!videoOk || !audioOk) {
            throw PlaybackSourceException('The source returned a stream URL the server rejects.');
          }
        }
        _cache[_key(videoId, live)] = _CachedResult(result, DateTime.now());
        _trimCache();
        _coolingUntil.remove(source.id);
        return result;
      } on TimeoutException {
        _coolingUntil[source.id] = DateTime.now().add(failureCooldown);
        attempts.add(
          SourceAttempt(
            sourceId: source.id,
            sourceLabel: source.label,
            message: 'timed out after ${attemptTimeout.inSeconds}s',
          ),
        );
      } on PlaybackSourceException catch (error) {
        _coolingUntil[source.id] = DateTime.now().add(failureCooldown);
        attempts.add(
          SourceAttempt(sourceId: source.id, sourceLabel: source.label, message: error.message),
        );
      } catch (error) {
        _coolingUntil[source.id] = DateTime.now().add(failureCooldown);
        attempts.add(
          SourceAttempt(
            sourceId: source.id,
            sourceLabel: source.label,
            message: _short(error.toString()),
          ),
        );
      }
    }

    throw PlaybackException(
      ordered.isEmpty
          ? 'No video source is available on this platform.'
          : 'Zentro could not find a playable stream.',
      attempts: attempts,
    );
  }

  void _trimCache() {
    if (_cache.length <= 20) return;
    final List<MapEntry<String, _CachedResult>> entries = _cache.entries.toList()
      ..sort((MapEntry<String, _CachedResult> a, MapEntry<String, _CachedResult> b) =>
          a.value.createdAt.compareTo(b.value.createdAt));
    while (_cache.length > 20 && entries.isNotEmpty) {
      _cache.remove(entries.removeAt(0).key);
    }
  }

  String _key(String videoId, bool live) => '${live ? 'live' : 'vod'}:$videoId';

  /// True when a 1 KiB Range request against [url] is accepted (200/206).
  /// Reserved `.invalid` / localhost URLs (tests, dev) always pass.
  Future<bool> _probeUrl(String url) async {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return true;
    final String host = uri.host.toLowerCase();
    if (host.endsWith('.invalid') || host == 'localhost' || host == '127.0.0.1') return true;
    final Dio client = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 6),
        receiveTimeout: const Duration(seconds: 6),
        responseType: ResponseType.bytes,
        validateStatus: (_) => true,
        headers: const <String, String>{
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36',
          'Referer': 'https://www.youtube.com/',
          'Range': 'bytes=0-1023',
        },
      ),
    );
    try {
      final Response<dynamic> response = await client.get<dynamic>(url);
      return response.statusCode == 200 || response.statusCode == 206;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  String _short(String value) => value.length > 180 ? '${value.substring(0, 180)}…' : value;
}

class _CachedResult {
  const _CachedResult(this.result, this.createdAt);

  final PlaybackSourceResult result;
  final DateTime createdAt;
}
