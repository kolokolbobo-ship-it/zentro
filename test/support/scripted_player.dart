import 'package:flutter/foundation.dart';
import 'package:zentro/playback/playback_models.dart';
import 'package:zentro/playback/player_controller.dart';

/// A player that does what a test tells it and writes down what it was asked.
class ScriptedPlayer extends ChangeNotifier implements PlaybackController {
  @override
  String? videoId;

  double rate = 1;
  double fade = 1;
  bool boosted = false;
  bool live = false;
  PlaybackStatus status = PlaybackStatus.idle;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;

  /// `pause`, `fade 0.5` and so on, in order.
  final List<String> calls = <String>[];

  void open(String? id, {bool live = false, Duration duration = const Duration(minutes: 10)}) {
    videoId = id;
    this.live = live;
    this.duration = duration;
    position = Duration.zero;
    status = id == null ? PlaybackStatus.idle : PlaybackStatus.playing;
    notifyListeners();
  }

  @override
  Future<void> stopAndClear() async => open(null);

  void at(Duration value) {
    position = value;
    notifyListeners();
  }

  void end() {
    position = duration;
    status = PlaybackStatus.ended;
    notifyListeners();
  }

  /// Videos asked for, each with the place to start from.
  final List<(String, Duration)> loads = <(String, Duration)>[];

  @override
  bool autoplay = true;

  @override
  bool wantsToPlay = true;

  /// Videos nobody can play.
  final Set<String> broken = <String>{};

  /// Leaves a video loading until the test calls [open].
  bool holdLoads = false;

  @override
  Future<void> load(String videoId, {bool live = false, bool force = false, Duration startAt = Duration.zero, bool? play}) async {
    loads.add((videoId, startAt));
    wantsToPlay = play ?? autoplay;
    if (broken.contains(videoId)) {
      this.videoId = videoId;
      status = PlaybackStatus.error;
      notifyListeners();
      return;
    }
    if (holdLoads) {
      this.videoId = videoId;
      status = PlaybackStatus.loading;
      notifyListeners();
      return;
    }
    open(videoId, live: live);
  }

  @override
  Future<void> seek(Duration position) async => at(position);

  @override
  Future<void> seekBy(Duration delta) => seek(position + delta);

  @override
  void markMetadataReceived() {}

  @override
  Future<void> setRate(double rate) async {
    this.rate = rate;
    notifyListeners();
  }

  @override
  Future<void> setBoost(bool on) async {
    boosted = on;
    notifyListeners();
  }

  @override
  Future<void> setFade(double fade) async {
    this.fade = fade;
    calls.add('fade ${fade.toStringAsFixed(2)}');
  }

  bool muted = false;
  bool disposed = false;

  @override
  Future<void> setMuted(bool muted) async => this.muted = muted;

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    wantsToPlay = false;
    if (status == PlaybackStatus.playing) status = PlaybackStatus.paused;
    notifyListeners();
  }

  @override
  Future<void> play() async {
    calls.add('play');
    wantsToPlay = true;
    status = PlaybackStatus.playing;
    notifyListeners();
  }

  @override
  PlaybackSnapshot get snapshot => PlaybackSnapshot(
    status: status,
    videoId: videoId,
    position: position,
    duration: duration,
    buffered: Duration.zero,
    volume: 100,
    muted: muted,
    rate: rate,
    boosted: boosted,
    isLive: live,
    qualities: const <PlaybackQuality>[],
    audioTracks: const <PlaybackAudioTrack>[],
    subtitles: const <PlaybackSubtitle>[],
    fit: PlayerFit.contain,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}
