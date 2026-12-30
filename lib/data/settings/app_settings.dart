import 'package:flutter/foundation.dart';

enum ThemePreference { system, dark, light }

/// Typed application settings. Only options that change real behavior live
/// here; there are no decorative toggles.
@immutable
class AppSettings {
  const AppSettings({
    this.theme = ThemePreference.dark,
    this.regionCode = 'US',
    this.languageCode = 'en',
    this.recordHistory = true,
    this.autoplay = true,
    this.resumePlayback = true,
    this.personalization = true,
    this.backgroundPlayback = true,
    this.zettiSound = true,
    this.audioLanguage = 'original',
    this.recommendationResetAtMs = 0,
    this.bestQualityAtStart = false,
    this.preload = true,
    this.usePiped = false,
    this.defaultSpeed = 1,
    this.invidiousServers = const <String>[],
  });

  final ThemePreference theme;
  final String regionCode;
  final String languageCode;
  final bool recordHistory;
  final bool autoplay;
  final bool resumePlayback;

  /// Personalized home feed from on-device watching only. When off, Home is
  /// plain trending and no interest signals are computed.
  final bool personalization;

  /// Android: keep playing (audio + MediaSession notification) with the
  /// screen off / app backgrounded. Ignored on desktop.
  final bool backgroundPlayback;

  /// Zetti mascot music and sound effects while a video loads.
  final bool zettiSound;

  /// Which voice-over to play where a video has several: `original`,
  /// `interface` for the language of the app, or a language code.
  final String audioLanguage;

  /// [audioLanguage] with `interface` resolved.
  String get spokenLanguage => audioLanguage == 'interface' ? languageCode : audioLanguage;

  /// Epoch ms of the last recommendation-profile reset. Signals older than
  /// this are ignored by the recommendation engine.
  final int recommendationResetAtMs;

  /// Open videos in the best quality there is, or else in Full HD.
  final bool bestQualityAtStart;

  int? get maxStartLines => bestQualityAtStart ? null : 1080;

  /// Load the beginning of a video when somebody points at it.
  final bool preload;

  /// The speed for channels without one of their own.
  final double defaultSpeed;

  /// Whether Piped takes part as a source.
  final bool usePiped;

  /// Addresses of Invidious servers; empty for those Zentro knows.
  final List<String> invidiousServers;

  AppSettings copyWith({
    ThemePreference? theme,
    String? regionCode,
    String? languageCode,
    bool? recordHistory,
    bool? autoplay,
    bool? resumePlayback,
    bool? personalization,
    bool? backgroundPlayback,
    bool? zettiSound,
    String? audioLanguage,
    int? recommendationResetAtMs,
    bool? bestQualityAtStart,
    bool? preload,
    bool? usePiped,
    double? defaultSpeed,
    List<String>? invidiousServers,
  }) {
    return AppSettings(
      theme: theme ?? this.theme,
      regionCode: regionCode ?? this.regionCode,
      languageCode: languageCode ?? this.languageCode,
      recordHistory: recordHistory ?? this.recordHistory,
      autoplay: autoplay ?? this.autoplay,
      resumePlayback: resumePlayback ?? this.resumePlayback,
      personalization: personalization ?? this.personalization,
      backgroundPlayback: backgroundPlayback ?? this.backgroundPlayback,
      zettiSound: zettiSound ?? this.zettiSound,
      audioLanguage: audioLanguage ?? this.audioLanguage,
      recommendationResetAtMs: recommendationResetAtMs ?? this.recommendationResetAtMs,
      bestQualityAtStart: bestQualityAtStart ?? this.bestQualityAtStart,
      preload: preload ?? this.preload,
      usePiped: usePiped ?? this.usePiped,
      defaultSpeed: defaultSpeed ?? this.defaultSpeed,
      invidiousServers: invidiousServers ?? this.invidiousServers,
    );
  }
}
