import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

/// Zetti's sound service: one looping dance tune plus one-shot effects,
/// all synthesized assets bundled with the app (see
/// `tool/generate_zetti_audio.mjs`). A single music player and a single
/// effects player are reused for the app's lifetime, so a second melody
/// can never stack on itself and everything stops together when the
/// loading overlay goes away (first frame, error, or player closed).
class ZettiSounds {
  ZettiSounds._();

  static final ZettiSounds instance = ZettiSounds._();

  final AudioPlayer _music = AudioPlayer();
  final AudioPlayer _sfx = AudioPlayer();
  AudioPlayer? _voice;

  bool enabled = true;

  @visibleForTesting
  AudioPlayer? get voice => _voice;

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
      await _music.setReleaseMode(ReleaseMode.loop);
      await _music.setVolume(0.22);
      await _music.play(AssetSource('audio/dance-melody.wav'));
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
      final AudioPlayer player = _voice ??= AudioPlayer();
      await player.stop();
      await player.setVolume(0.9);
      // Stopped, or asked for another line, while the player was getting ready.
      if (turn != _turn) return;
      await player.play(AssetSource('audio/${line.asset}_$voice.wav'));
    } catch (_) {
      // As above: the line is on the screen too.
    }
  }

  Future<void> _oneShot(String asset, double volume) async {
    if (!enabled) return;
    try {
      await _sfx.stop();
      await _sfx.setVolume(volume);
      await _sfx.play(AssetSource(asset));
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
