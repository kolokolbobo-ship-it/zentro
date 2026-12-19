import 'dart:io';

import 'package:flutter/foundation.dart';

const String appName = 'Zentro';
const String appVersion = '1.2.0';

bool get isDesktop =>
    !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
bool get isWindows => !kIsWeb && Platform.isWindows;
bool get isAndroid => !kIsWeb && Platform.isAndroid;

/// Regions offered in settings. Their names are in the translations, in the
/// same order.
const List<String> supportedRegions = <String>[
  'US', 'GB', 'DE', 'FR', 'ES', 'IT', 'NL', 'PL', 'RU', 'UA', 'KZ', 'TR', 'BR', 'IN', 'JP', 'KR', 'CA', 'AU',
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
