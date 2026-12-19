import 'dart:io';

import 'package:flutter/foundation.dart';

const String appName = 'Zentro';
const String appTagline = 'A quieter way to watch.';
const String appVersion = '1.1.0';
const String privacyUrl = 'https://github.com/';
const String youtubeApiDocsUrl =
    'https://developers.google.com/youtube/v3/getting-started';
const String youtubeCloudConsoleUrl = 'https://console.cloud.google.com/apis/library/youtube.googleapis.com';

bool get isDesktop =>
    !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
bool get isWindows => !kIsWeb && Platform.isWindows;
bool get isAndroid => !kIsWeb && Platform.isAndroid;

/// Regions offered in settings. The API accepts any ISO 3166-1 alpha-2 code;
/// this list keeps the picker readable while still covering common locales.
const Map<String, String> supportedRegions = <String, String>{
  'US': 'United States',
  'GB': 'United Kingdom',
  'DE': 'Germany',
  'FR': 'France',
  'ES': 'Spain',
  'IT': 'Italy',
  'NL': 'Netherlands',
  'PL': 'Poland',
  'RU': 'Russia',
  'UA': 'Ukraine',
  'KZ': 'Kazakhstan',
  'TR': 'Türkiye',
  'BR': 'Brazil',
  'IN': 'India',
  'JP': 'Japan',
  'KR': 'South Korea',
  'CA': 'Canada',
  'AU': 'Australia',
};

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
