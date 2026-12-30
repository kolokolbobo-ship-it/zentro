import 'dart:io';

import '../local/daos/settings_dao.dart';
import '../settings/app_settings.dart';
import '../../core/constants.dart';

/// Reads and writes the typed settings contract on top of [SettingsDao].
class SettingsRepository {
  SettingsRepository(this._dao);

  final SettingsDao _dao;

  static const String themeKey = 'ui.theme';
  static const String regionKey = 'catalog.region';
  static const String languageKey = 'catalog.language';
  static const String recordHistoryKey = 'privacy.record_history';
  static const String autoplayKey = 'player.autoplay';
  static const String resumeKey = 'player.resume';
  static const String personalizationKey = 'privacy.personalization';
  static const String backgroundPlaybackKey = 'player.background';
  static const String zettiSoundKey = 'player.zetti_sound';
  static const String audioLanguageKey = 'player.audio_language';
  static const String recommendationResetKey = 'recommendations.reset_at';

  static const String bestQualityKey = 'player.best_quality_at_start';
  static const String preloadKey = 'player.preload';
  static const String speedKey = 'player.speed';
  static const String pipedKey = 'sources.piped';
  static const String invidiousKey = 'sources.invidious_servers';
  static const String tunnelKey = 'tunnel.on';
  static const String tunnelMobileKey = 'tunnel.on_mobile';
  static const String tunnelLimitKey = 'tunnel.limit_mb';
  static const String captionsKey = 'phrases.keep';
  static const String verticalKey = 'vertical.on';
  static const String verticalMobileKey = 'vertical.ahead_on_mobile';
  static const String verticalReminderKey = 'vertical.reminder_minutes';

  Future<AppSettings> load() async {
    final Map<String, String> values = await _dao.all();
    return AppSettings(
      theme: _theme(values[themeKey]),
      regionCode: _code(values[regionKey], 'US'),
      languageCode: _code(values[languageKey], _deviceLanguage()),
      recordHistory: values[recordHistoryKey] != 'false',
      autoplay: values[autoplayKey] != 'false',
      resumePlayback: values[resumeKey] != 'false',
      personalization: values[personalizationKey] != 'false',
      backgroundPlayback: values[backgroundPlaybackKey] != 'false',
      zettiSound: values[zettiSoundKey] != 'false',
      audioLanguage: _code(values[audioLanguageKey], 'original'),
      recommendationResetAtMs: int.tryParse(values[recommendationResetKey] ?? '') ?? 0,
      bestQualityAtStart: values[bestQualityKey] == 'true',
      preload: values[preloadKey] != 'false',
      usePiped: values[pipedKey] == 'true',
      defaultSpeed: _speed(values[speedKey]),
      invidiousServers: (values[invidiousKey] ?? '').split('\n').where((String s) => s.isNotEmpty).toList(growable: false),
      vertical: values[verticalKey] != 'false',
      verticalAheadOnMobile: values[verticalMobileKey] == 'true',
      verticalReminderMinutes: (int.tryParse(values[verticalReminderKey] ?? '') ?? 0).clamp(0, 240),
      tunnel: values[tunnelKey] == 'true',
      tunnelOnMobile: values[tunnelMobileKey] == 'true',
      tunnelLimitMb: (int.tryParse(values[tunnelLimitKey] ?? '') ?? 1000).clamp(100, 100000),
      keepCaptions: values[captionsKey] != 'false',
    );
  }

  Future<void> save(AppSettings settings) async {
    await _dao.set(themeKey, settings.theme.name);
    await _dao.set(regionKey, settings.regionCode);
    await _dao.set(languageKey, settings.languageCode);
    await _dao.set(recordHistoryKey, '${settings.recordHistory}');
    await _dao.set(autoplayKey, '${settings.autoplay}');
    await _dao.set(resumeKey, '${settings.resumePlayback}');
    await _dao.set(personalizationKey, '${settings.personalization}');
    await _dao.set(backgroundPlaybackKey, '${settings.backgroundPlayback}');
    await _dao.set(zettiSoundKey, '${settings.zettiSound}');
    await _dao.set(audioLanguageKey, settings.audioLanguage);
    await _dao.set(recommendationResetKey, '${settings.recommendationResetAtMs}');
    await _dao.set(bestQualityKey, '${settings.bestQualityAtStart}');
    await _dao.set(preloadKey, '${settings.preload}');
    await _dao.set(speedKey, '${settings.defaultSpeed}');
    await _dao.set(pipedKey, '${settings.usePiped}');
    await _dao.set(invidiousKey, settings.invidiousServers.join('\n'));
    await _dao.set(tunnelKey, '${settings.tunnel}');
    await _dao.set(tunnelMobileKey, '${settings.tunnelOnMobile}');
    await _dao.set(tunnelLimitKey, '${settings.tunnelLimitMb}');
    await _dao.set(captionsKey, '${settings.keepCaptions}');
    await _dao.set(verticalKey, '${settings.vertical}');
    await _dao.set(verticalMobileKey, '${settings.verticalAheadOnMobile}');
    await _dao.set(verticalReminderKey, '${settings.verticalReminderMinutes}');
  }

  ThemePreference _theme(String? value) {
    for (final ThemePreference preference in ThemePreference.values) {
      if (preference.name == value) return preference;
    }
    return ThemePreference.dark;
  }

  double _speed(String? value) {
    final double speed = double.tryParse(value ?? '') ?? 1;
    return speed.isFinite && speed >= 0.25 && speed <= 4 ? speed : 1;
  }

  String _code(String? value, String fallback) {
    if (value == null || value.trim().isEmpty) return fallback;
    return value.trim();
  }

  /// First launch follows the device language when it is one we offer;
  /// the interface itself currently ships in English and Russian, other
  /// languages still localize catalog metadata.
  String _deviceLanguage() {
    final String code = Platform.localeName.split('_').first.toLowerCase();
    return supportedLanguages.containsKey(code) ? code : 'en';
  }
}
