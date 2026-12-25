import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/cancellation.dart';
import '../../core/peertube_ids.dart';
import 'playback_diagnostics.dart';
import 'playback_models.dart';
import 'sources/engine_source.dart';
import 'sources/explode_source.dart';
import 'sources/piped_source.dart';
import 'sources/video_source.dart';

/// Coordinates the registered [VideoSource]s.
///
/// Resolution is a race: the first source starts, the other healthy ones follow
/// after [headStart] or as soon as it fails, and the first result whose stream
/// URL passes validation wins; the losers are cancelled through their tokens. Cooling-down sources (recently failed) are only
/// tried when every healthy source has already failed fast — never after a
/// full-budget timeout, so worst-case latency stays bounded by
/// [attemptTimeout] per phase. A new resolve for a different video cancels
/// the previous one’s in-flight requests instead of letting them run on.
class SourceManager {
  SourceManager({
    List<VideoSource>? sources,
    this.cacheTtl = const Duration(minutes: 10),
    this.failureCooldown = const Duration(minutes: 2),
    this.attemptTimeout = const Duration(seconds: 25),
    this.betterWithin = const Duration(seconds: 3),
    this.probeUrls = true,
    this.urlProbe,
    Duration? headStart,
  }) : headStart = headStart ?? (sources == null ? const Duration(milliseconds: 1500) : Duration.zero),
       sources = List<VideoSource>.unmodifiable(
         sources ??
             <VideoSource>[
               const EngineSource.youtube(),
               const EngineSource.peertube(),
               const EngineSource.invidious(),
               const ExplodeSource(),
               PipedSource(),
             ],
       );

  /// Sources that take no part, by their ids. Piped is an old companion whose
  /// servers rarely work; the settings switch it on.
  Set<String> disabled = const <String>{'piped'};

  /// How long the first source is alone. It nearly always answers in that time,
  /// and then nobody else is asked for nothing.
  final Duration headStart;

  final List<VideoSource> sources;
  final Duration cacheTtl;
  final Duration failureCooldown;
  final Duration attemptTimeout;

  /// How long a result with nothing but a small picture waits for a better one.
  final Duration betterWithin;

  /// Range-probe resolved stream URLs before handing them to the player.
  /// Public instances routinely return expired/IP-bound googlevideo URLs
  /// that mpv then fails to open ("Failed to open …"); probing lets the
  /// manager reject such a candidate immediately and keep racing others.
  final bool probeUrls;

  /// Injectable URL validator (defaults to a real Range probe). Tests use
  /// this to simulate rejected URLs without network access.
  final Future<bool> Function(String url)? urlProbe;

  final Map<String, _CachedResult> _cache = <String, _CachedResult>{};
  final Map<String, DateTime> _coolingUntil = <String, DateTime>{};
  final Map<String, Future<PlaybackSourceResult>> _inFlight = <String, Future<PlaybackSourceResult>>{};
  final Set<String> _ahead = <String>{};
  final Map<String, List<RequestCanceller>> _activeCancellers = <String, List<RequestCanceller>>{};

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

  /// Resolves [videoId] with first-success-wins racing.
  ///
  /// A valid cache entry wins unless [force] is true. Concurrent calls for
  /// the same video share one future so a UI rebuild cannot start duplicate
  /// network requests. Starting a resolve for another key cancels the
  /// previous in-flight requests.
  Future<PlaybackSourceResult> resolve(
    String videoId, {
    bool live = false,
    bool force = false,
    int? diagnosticRequestId,
    bool ahead = false,
  }) {
    if (videoId.trim().isEmpty) {
      return Future<PlaybackSourceResult>.error(
        PlaybackException('No video id was supplied.'),
      );
    }
    final String key = _key(videoId, live);
    // From now on somebody waits for it.
    if (!ahead) _ahead.remove(key);
    if (!force) {
      final PlaybackSourceResult? hit = cached(videoId, live: live);
      if (hit != null) return Future<PlaybackSourceResult>.value(hit);
      final Future<PlaybackSourceResult>? pending = _inFlight[key];
      if (pending != null) return pending;
    }
    if (ahead) {
      cancelAhead();
      _ahead.add(key);
    } else {
      _cancelInFlight(_activeCancellers.keys);
    }
    final List<RequestCanceller> cancellers = <RequestCanceller>[];
    _activeCancellers[key] = cancellers;
    final Future<PlaybackSourceResult> future = _resolveInternal(
      videoId,
      live: live,
      diagnosticRequestId: diagnosticRequestId,
      activeCancellers: cancellers,
    );
    _inFlight[key] = future;
    return future.whenComplete(() {
      if (identical(_inFlight[key], future)) {
        _inFlight.remove(key);
        _ahead.remove(key);
      }
      if (identical(_activeCancellers[key], cancellers)) _activeCancellers.remove(key);
    });
  }

  /// Ends the searches begun with `ahead` that nobody waits for.
  void cancelAhead() {
    _cancelInFlight(_ahead);
    // The next one to ask for the same video must not get the cancelled search.
    _ahead
      ..forEach(_inFlight.remove)
      ..clear();
  }

  void _cancelInFlight(Iterable<String> keys) {
    for (final String key in keys) {
      for (final RequestCanceller canceller in List<RequestCanceller>.of(_activeCancellers[key] ?? const <RequestCanceller>[])) {
        canceller.cancel('superseded');
      }
    }
  }

  Future<PlaybackSourceResult> _resolveInternal(
    String videoId, {
    required bool live,
    required int? diagnosticRequestId,
    required List<RequestCanceller> activeCancellers,
  }) async {
    final DateTime now = DateTime.now();
    final List<VideoSource> supported =
        sources
            .where(
              (VideoSource source) =>
                  source.supportedOnCurrentPlatform &&
                  !disabled.contains(source.id) &&
                  // Never a video of one site in place of one of the other.
                  (source.id == EngineSource.peertubeId) == isPeerTubeId(videoId),
            )
            .toList(growable: false);
    final List<VideoSource> ready = supported
        .where((VideoSource source) => !isCoolingDown(source.id, now: now))
        .toList(growable: false);
    final List<VideoSource> cooling = supported
        .where((VideoSource source) => isCoolingDown(source.id, now: now))
        .toList(growable: false);

    final List<SourceAttempt> attempts = <SourceAttempt>[];
    if (ready.isNotEmpty) {
      try {
        return await _race(
          ready,
          videoId,
          live: live,
          diagnosticRequestId: diagnosticRequestId,
          activeCancellers: activeCancellers,
        );
      } on _RaceFailure catch (failure) {
        attempts.addAll(failure.attempts);
        if (failure.timedOut) {
          throw PlaybackException('Zentro could not find a playable stream.', attempts: attempts);
        }
        // Healthy sources failed fast: cooling sources get their chance.
      }
    }
    if (cooling.isNotEmpty) {
      try {
        return await _race(
          cooling,
          videoId,
          live: live,
          diagnosticRequestId: diagnosticRequestId,
          activeCancellers: activeCancellers,
        );
      } on _RaceFailure catch (failure) {
        attempts.addAll(failure.attempts);
      }
    }
    throw PlaybackException(
      supported.isEmpty
          ? 'No video source is available on this platform.'
          : 'Zentro could not find a playable stream.',
      attempts: attempts,
    );
  }

  Future<PlaybackSourceResult> _race(
    List<VideoSource> candidates,
    String videoId, {
    required bool live,
    required int? diagnosticRequestId,
    required List<RequestCanceller> activeCancellers,
  }) async {
    final List<SourceAttempt> raceAttempts = <SourceAttempt>[];
    final Completer<PlaybackSourceResult> completer = Completer<PlaybackSourceResult>();
    final Map<String, RequestCanceller> cancellers = <String, RequestCanceller>{};
    final Set<String> pendingIds = candidates.map((VideoSource s) => s.id).toSet();
    bool settled = false;
    final Completer<void> leaderFailed = Completer<void>();
    final Stopwatch clock = Stopwatch()..start();

    void log(String event, {String? sourceId, String? detail}) {
      final int? id = diagnosticRequestId;
      if (id == null) return;
      PlaybackDiagnostics.instance.log(id, event, sourceId: sourceId, elapsed: clock.elapsed, detail: detail);
    }

    late final Timer timer;
    Timer? patience;
    ({VideoSource source, PlaybackSourceResult result})? spare;

    void settle(VideoSource source, PlaybackSourceResult result) {
      if (settled) return;
      settled = true;
      timer.cancel();
      patience?.cancel();
      _cache[_key(videoId, live)] = _CachedResult(result, DateTime.now());
      _trimCache();
      _coolingUntil.remove(source.id);
      for (final RequestCanceller other in cancellers.values) {
        other.cancel('superseded');
      }
      completer.complete(result);
    }

    void settleWithError(_RaceFailure failure) {
      if (settled) return;
      final ({VideoSource source, PlaybackSourceResult result})? kept = spare;
      if (kept != null) return settle(kept.source, kept.result);
      settled = true;
      timer.cancel();
      for (final RequestCanceller canceller in cancellers.values) {
        canceller.cancel('done');
      }
      completer.completeError(failure);
    }

    void onFailure(VideoSource source, String message, {bool cooldown = true}) {
      if (settled) return;
      pendingIds.remove(source.id);
      if (source == candidates.first) leaderFailed.complete();
      raceAttempts.add(SourceAttempt(sourceId: source.id, sourceLabel: source.label, message: message));
      if (cooldown) {
        _coolingUntil[source.id] = DateTime.now().add(failureCooldown);
      }
      log('source_failed', sourceId: source.id, detail: 'kind=${_classify(message)}');
      if (pendingIds.isEmpty) {
        settleWithError(_RaceFailure(timedOut: false, attempts: List<SourceAttempt>.of(raceAttempts)));
      }
    }

    timer = Timer(attemptTimeout, () {
      if (settled) return;
      for (final VideoSource source in candidates) {
        if (pendingIds.remove(source.id)) {
          raceAttempts.add(SourceAttempt(sourceId: source.id, sourceLabel: source.label, message: 'timed out after ${attemptTimeout.inSeconds}s'));
        }
      }
      settleWithError(_RaceFailure(timedOut: true, attempts: List<SourceAttempt>.of(raceAttempts)));
    });

    for (final VideoSource source in candidates) {
      final RequestCanceller canceller = RequestCanceller();
      cancellers[source.id] = canceller;
      activeCancellers.add(canceller);
      unawaited(() async {
        try {
          if (source != candidates.first && headStart > Duration.zero) {
            await Future.any(<Future<void>>[leaderFailed.future, canceller.dioToken.whenCancel, Future<void>.delayed(headStart)]);
            if (settled) return;
            if (canceller.isCancelled) throw PlaybackSourceException('cancelled');
          }
          log('source_resolution_started', sourceId: source.id);
          final PlaybackSourceResult result =
              await source.resolve(videoId, live: live, canceller: canceller);
          if (settled) return;
          if (result.videoUrl.trim().isEmpty) {
            throw PlaybackSourceException('The source returned an empty stream URL.');
          }
          // The engine has already loaded a byte of what it hands out.
          if (probeUrls && !result.isLive && !result.isHls && result.qualities.every((PlaybackQuality q) => q.file == null)) {
            final Future<bool> Function(String) probe = urlProbe ?? _probeUrl;
            // Video and separate-audio probes run concurrently; awaiting
            // them serially would add a full round-trip to startup.
            final List<bool> results = await Future.wait(<Future<bool>>[
              probe(result.videoUrl),
              if (result.audioTracks.isNotEmpty) probe(result.audioTracks.first.url),
            ]);
            if (settled) return;
            if (results.any((bool ok) => !ok)) {
              throw PlaybackSourceException('The source returned a stream URL the server rejects.');
            }
            log('stream_url_validated', sourceId: source.id);
          }
          if (settled) return;
          pendingIds.remove(source.id);
          if (_onlySmall(result) && pendingIds.isNotEmpty && spare == null) {
            spare = (source: source, result: result);
            patience = Timer(betterWithin, () => settle(source, result));
            return;
          }
          settle(source, result);
        } catch (error) {
          if (settled) return;
          // A source with several servers cancels the rest itself once one has
          // answered: what goes wrong after that has a reason of its own.
          final bool reasoned = error is PlaybackSourceException && error.message != 'cancelled';
          if (canceller.isCancelled && !reasoned) {
            onFailure(source, 'cancelled', cooldown: false);
          } else if (error is TimeoutException) {
            onFailure(source, 'timed out after ${attemptTimeout.inSeconds}s');
          } else if (error is PlaybackSourceException) {
            onFailure(source, error.message);
          } else {
            onFailure(source, _short(error.toString()));
          }
        }
      }());
    }

    try {
      return await completer.future;
    } finally {
      timer.cancel();
      patience?.cancel();
      activeCancellers.removeWhere(cancellers.values.contains);
    }
  }

  /// Some instances have only the one file with sound, 360 lines high, and
  /// are the first to say so. A video that is small in itself comes with a
  /// separate sound track, as every other does.
  bool _onlySmall(PlaybackSourceResult result) =>
      !result.isLive && result.audioTracks.isEmpty && result.qualities.isNotEmpty && result.qualities.every((PlaybackQuality q) => q.height < 720);

  String _classify(String message) {
    final String value = message.toLowerCase();
    if (value.contains('timed out') || value.contains('timeout')) return 'timeout';
    if (value.contains('cancelled')) return 'cancelled';
    if (value.contains('rejects')) return 'probe_rejected';
    if (value.contains('403') || value.contains('forbidden')) return 'http_403';
    if (value.contains('404')) return 'http_404';
    return 'source_error';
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

  /// Reserved `.invalid` / localhost URLs (tests, dev) always pass.
  Future<bool> _probeUrl(String url) async {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return true;
    final String host = uri.host.toLowerCase();
    if (host.endsWith('.invalid') || host == 'localhost' || host == '127.0.0.1') return true;
    return servesFromMiddle(url);
  }

  /// Whether the server at [url] sends the file from the middle when asked the
  /// way libmpv asks, without an end. Some Piped proxies honour only a range
  /// with an end and otherwise start over; the player cannot seek there, and on
  /// Android it has to as soon as the picture gets its surface.
  @visibleForTesting
  static Future<bool> servesFromMiddle(String url) async {
    final Dio client = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 6),
        receiveTimeout: const Duration(seconds: 6),
        // Only the headers matter; closing the client drops the rest.
        responseType: ResponseType.stream,
        validateStatus: (_) => true,
        headers: const <String, String>{
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36',
          'Referer': 'https://www.youtube.com/',
          'Range': 'bytes=1024-',
        },
      ),
    );
    try {
      final Response<dynamic> response = await client.get<dynamic>(url);
      return response.statusCode == 206;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  String _short(String value) => value.length > 180 ? '${value.substring(0, 180)}…' : value;
}

class _RaceFailure implements Exception {
  const _RaceFailure({required this.timedOut, required this.attempts});

  final bool timedOut;
  final List<SourceAttempt> attempts;
}

class _CachedResult {
  const _CachedResult(this.result, this.createdAt);

  final PlaybackSourceResult result;
  final DateTime createdAt;
}
