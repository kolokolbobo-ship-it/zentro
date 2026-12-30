import 'dart:io';

import 'package:flutter/foundation.dart';

const String appName = 'Zentro';
const String appVersion = '1.5.0';

bool get isDesktop =>
    !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
bool get isWindows => !kIsWeb && Platform.isWindows;
bool get isLinux => !kIsWeb && Platform.isLinux;
bool get isAndroid => !kIsWeb && Platform.isAndroid;

/// Regions offered in settings. Their names are in the translations, in the
/// same order.
const List<String> supportedRegions = <String>[
  'US', 'GB', 'DE', 'FR', 'ES', 'IT', 'NL', 'PL', 'RU', 'UA', 'KZ', 'TR', 'BR', 'IN', 'JP', 'KR', 'CA', 'AU',
];

/// Languages that YouTube's authors dub their videos into, for the setting.
const List<String> audioLanguages = <String>[
  'en', 'ru', 'uk', 'de', 'fr', 'es', 'it', 'pt', 'pl', 'tr', 'nl', 'ro', 'cs', 'hu', 'el', 'sv',
  'hi', 'bn', 'mr', 'pa', 'ta', 'te', 'ml', 'ur', 'ar', 'fa', 'he', 'uz', 'kk',
  'id', 'ms', 'vi', 'th', 'ja', 'ko', 'zh-Hans', 'zh-Hant', //
];

const Map<String, String> supportedLanguages = <String, String>{
  'en': 'English',
  'ru': 'Русский',
  'de': 'Deutsch',
  'fr': 'Français',
  'es': 'Español',
  'it': 'Italiano',
  'pl': 'Polski',
  'uk': 'Українська',
  'tr': 'Türkçe',
  'pt': 'Português',
  'hi': 'हिन्दी',
  'ja': '日本語',
  'ko': '한국어',
};
