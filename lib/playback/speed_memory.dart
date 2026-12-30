import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/local/daos/speed_dao.dart';
import '../data/youtube/models.dart';
import 'player_controller.dart';

/// Plays every channel at the speed chosen for it, and all others at the speed
/// from Settings.
class SpeedMemory extends ChangeNotifier {
  SpeedMemory({
    required this._player,
    required this._speeds,
    required this._channelOf,
    required this._defaultSpeed,
  }) {
    _player.addListener(_onPlayer);
    _onPlayer();
  }

  final PlaybackController _player;
  final SpeedDao _speeds;

  /// The channel of a video Zentro has seen before, or null.
  final Future<String?> Function(String videoId) _channelOf;
  final double Function() _defaultSpeed;

  String? _videoId;
  String? _channelId;
  bool _remembered = false;

  /// A speed chosen before the channel of the video was known.
  double? _waiting;
  bool _disposed = false;

  /// Whether the speed that plays belongs to this channel.
  bool get isRemembered => _remembered;

  void _onPlayer() {
    final String? id = _player.videoId;
    if (id == _videoId) return;
    _videoId = id;
    _channelId = null;
    _remembered = false;
    _waiting = null;
    notifyListeners();
    if (id == null) return;
    unawaited(_player.setRate(_defaultSpeed()));
    unawaited(_lookUp(id));
  }

  Future<void> _lookUp(String videoId) async {
    try {
      await _setChannel(videoId, await _channelOf(videoId));
    } catch (_) {
      // Without the database the video goes on at the usual speed.
    }
  }

  /// The page of the video has loaded, and with it the name of the channel.
  void learn(Video video) => unawaited(_setChannel(video.id, video.channelId).catchError((Object _) {}));

  Future<void> _setChannel(String videoId, String? channelId) async {
    if (_disposed || videoId != _videoId || channelId == null || channelId.isEmpty || channelId == _channelId) return;
    _channelId = channelId;
    final double? waiting = _waiting;
    if (waiting != null) {
      await choose(waiting);
      return;
    }
    final double? rate = await _speeds.of(channelId);
    // The viewer may have moved the slider in the meantime.
    if (_disposed || videoId != _videoId || _remembered || rate == null) return;
    _remembered = true;
    notifyListeners();
    await _player.setRate(rate);
  }

  /// Plays at [rate] now and whenever this channel is watched.
  Future<void> choose(double rate) async {
    if (_player.snapshot.isLive) return;
    final String? channel = _channelId;
    _waiting = channel == null ? rate : null;
    _remembered = channel != null;
    notifyListeners();
    await _player.setRate(rate);
    if (channel != null) await _speeds.remember(channel, rate);
  }

  /// Back to the speed from Settings.
  Future<void> forget() async {
    final String? channel = _channelId;
    _waiting = null;
    _remembered = false;
    notifyListeners();
    await _player.setRate(_defaultSpeed());
    if (channel != null) await _speeds.forget(channel);
  }

  void defaultChanged() {
    if (_videoId == null || _remembered || _waiting != null) return;
    unawaited(_player.setRate(_defaultSpeed()));
  }

  @override
  void dispose() {
    _disposed = true;
    _player.removeListener(_onPlayer);
    super.dispose();
  }
}
