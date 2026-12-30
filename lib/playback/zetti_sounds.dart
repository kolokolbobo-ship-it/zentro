import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:media_kit/media_kit.dart' show Media, Player, PlaylistMode;

/// Plays one sound at a time from the assets.
abstract class _Speaker {
  /// On Linux `audioplayers` needs GStreamer and the right set of its plugins,
  /// which many systems do not have. The player of the videos is there anyway.
  /// Tests have neither, and answer for `audioplayers` only.
  factory _Speaker() => Platform.isLinux && !Platform.environment.containsKey('FLUTTER_TEST')
      ? _MpvSpeaker()
      : _PlainSpeaker();

  Future<void> play(String asset, {required double volume, bool loop = false});
  Future<void> stop();
}

class _PlainSpeaker implements _Speaker {
  final AudioPlayer _player = AudioPlayer();

  @override
  Future<void> play(String asset, {required double volume, bool loop = false}) async {
    if (loop) await _player.setReleaseMode(ReleaseMode.loop);
    await _player.setVolume(volume);
    await _player.play(AssetSource(asset));
  }

  @override
  Future<void> stop() => _player.stop();
}

class _MpvSpeaker implements _Speaker {
  /// Made for the first sound: a player is not free.
  Player? _player;

  @override
  Future<void> play(String asset, {required double volume, bool loop = false}) async {
    final Player player = _player ??= Player();
    await player.setPlaylistMode(loop ? PlaylistMode.single : PlaylistMode.none);
    // The scale of mpv is cubic, the one of `audioplayers` is linear.
    await player.setVolume(100 * math.pow(volume, 1 / 3).toDouble());
    await player.open(Media('asset:///assets/$asset'));
  }

  @override
  Future<void> stop() async => _player?.stop();
}

/// Zetti's sound service: one looping dance tune plus one-shot effects,
/// all synthesized assets bundled with the app (see
/// `tool/generate_zetti_audio.mjs`). A single music player and a single
/// effects player are reused for the app's lifetime, so a second melody
/// can never stack on itself and everything stops together when the
/// loading overlay goes away (first frame, error, or player closed).
class ZettiSounds {
  ZettiSounds._();

  static final ZettiSounds instance = ZettiSounds._();

  final _Speaker _music = _Speaker();
  final _Speaker _sfx = _Speaker();
  _Speaker? _voice;

  bool enabled = true;

  bool _musicOn = false;
  int _turn = 0;

  Future<void> setEnabled(bool value) async {
    enabled = value;
    if (!value) await stopAll();
  }

  Future<void> startDanceMusic() async {
    if (!enabled || _musicOn) return;
    _musicOn = true;
    try {
      await _music.play('audio/dance-melody.wav', volume: 0.22, loop: true);
    } catch (_) {
      _musicOn = false;
    }
  }

  Future<void> stopMusic() async {
    if (!_musicOn) return;
    _musicOn = false;
    try {
      await _music.stop();
    } catch (_) {}
  }

  Future<void> playKick() => _oneShot('audio/kick.wav', 0.5);
  Future<void> playPunch() => _oneShot('audio/punch.wav', 0.6);
  Future<void> playCrack() => _oneShot('audio/crack.wav', 0.4);
  Future<void> playJump() => _oneShot('audio/jump.wav', 0.4);
  Future<void> playLand() => _oneShot('audio/land.wav', 0.35);
  Future<void> playSuccess() => _oneShot('audio/success.wav', 0.55);
  Future<void> playSad() => _oneShot('audio/sad.wav', 0.5);

  /// Zetti's own voice. He speaks Russian to Russian speakers and English to
  /// everyone else, where the screen shows the line in their language.
  Future<void> say(ZettiLine line, {required String languageCode}) async {
    if (!enabled) return;
    final int turn = ++_turn;
    final String voice = languageCode == 'ru' ? 'ru' : 'en';
    try {
      final _Speaker player = _voice ??= _Speaker();
      await player.stop();
      // Stopped, or asked for another line, while the player was getting ready.
      if (turn != _turn) return;
      await player.play('audio/${line.asset}_$voice.wav', volume: 0.9);
    } catch (_) {
      // As above: the line is on the screen too.
    }
  }

  Future<void> _oneShot(String asset, double volume) async {
    if (!enabled) return;
    try {
      await _sfx.stop();
      await _sfx.play(asset, volume: volume);
    } catch (_) {
      // Audio is best-effort decoration; never surface failures.
    }
  }

  Future<void> stopAll() async {
    _musicOn = false;
    _turn++;
    try {
      await _music.stop();
    } catch (_) {}
    try {
      await _sfx.stop();
    } catch (_) {}
    try {
      await _voice?.stop();
    } catch (_) {}
  }
}

/// Recorded lines, each as `assets/audio/<asset>_{ru,en}.wav`.
enum ZettiLine {
  welcome('zetti_welcome'),
  welcomeChoice('zetti_welcome_choice');

  const ZettiLine(this.asset);

  final String asset;
}
