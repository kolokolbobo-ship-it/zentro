import '../playback_models.dart';

/// Small parsing helpers shared by the three source implementations. They are
/// deliberately tolerant: public Piped/Invidious instances routinely change
/// field types between versions.

int? asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

String? asString(Object? value) {
  if (value is String && value.trim().isNotEmpty) return value.trim();
  if (value is num) return value.toString();
  return null;
}

/// An address from a public instance, or null when it is not one of a web page.
///
/// The player opens far more than that: files of this device, `edl://`, and on
/// Windows `\\server\share`, which hands the server a hash of the person's
/// password. None of it may be chosen by whoever runs the instance.
String? webAddress(String? url, String root) {
  if (url == null || url.isEmpty || url.contains(RegExp(r'[\s\\\x00-\x1f]'))) return null;
  final String full = url.startsWith('/') && !url.startsWith('//') ? '$root$url' : url;
  final Uri? uri = Uri.tryParse(full);
  // Returned as it came: writing it anew could break the signature in it.
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty && uri.userInfo.isEmpty ? full : null;
}

bool asBool(Object? value) {
  if (value is bool) return value;
  if (value is String) return value.toLowerCase() == 'true';
  if (value is num) return value != 0;
  return false;
}

int heightFromQuality(String? quality, int? height) {
  if (height != null && height > 0) return height;
  final RegExpMatch? match = RegExp(r'(\d{3,4})').firstMatch(quality ?? '');
  return match == null ? 0 : int.tryParse(match.group(1)!) ?? 0;
}

int? fpsFromQuality(String? quality, int? fps) {
  if (fps != null && fps > 0) return fps;
  final RegExpMatch? match = RegExp(r'(\d{2,3})\s*fps', caseSensitive: false).firstMatch(quality ?? '');
  if (match != null) return int.tryParse(match.group(1)!);
  final RegExpMatch? suffix = RegExp(r'p(\d{2,3})$').firstMatch(quality ?? '');
  if (suffix != null) {
    final int value = int.parse(suffix.group(1)!);
    if (value >= 30 && value <= 120) return value;
  }
  return null;
}

String qualityLabel(int height, int? fps) {
  final String base = height > 0 ? '${height}p' : 'Auto';
  if (fps != null && fps > 30) return '$base$fps';
  return base;
}

int codecRank(String? codec, String? container) {
  final String value = (codec ?? '').toLowerCase();
  if (value.contains('avc1') || value.contains('avc3') || value.contains('h264') || value.contains('mpeg_4')) {
    return 0;
  }
  if (value.contains('vp9') || value.contains('vp09')) return 1;
  if (value.contains('av01') || value.contains('av1')) return 2;
  final String box = (container ?? '').toLowerCase();
  if (box == 'mp4' || box == 'mpeg_4') return 0;
  if (box == 'webm') return 1;
  return 3;
}

/// Collapses duplicate resolution/framerate entries (sources usually expose
/// several codecs and bitrates for the same label) and sorts the result from
/// best to worst.
///
/// When separate audio is available, video-only variants are preferred because
/// they can be paired with a higher quality audio stream. Otherwise muxed
/// streams are required.
List<PlaybackQuality> dedupeQualities(
  Iterable<PlaybackQuality> input, {
  required bool hasSeparateAudio,
}) {
  final Iterable<PlaybackQuality> usable =
      hasSeparateAudio ? input : input.where((PlaybackQuality q) => q.hasAudio);
  final Map<String, PlaybackQuality> best = <String, PlaybackQuality>{};

  for (final PlaybackQuality candidate in usable) {
    if (candidate.url.isEmpty || candidate.height <= 0) continue;
    final String key = '${candidate.height}|${(candidate.fps ?? 30) >= 50 ? 60 : 30}';
    final PlaybackQuality? current = best[key];
    best[key] = current == null ? candidate : _better(current, candidate, hasSeparateAudio);
  }

  final List<PlaybackQuality> result = best.values.toList(growable: false)
    ..sort((PlaybackQuality a, PlaybackQuality b) {
      if (a.height != b.height) return b.height.compareTo(a.height);
      return (b.fps ?? 0).compareTo(a.fps ?? 0);
    });
  return result;
}

PlaybackQuality _better(PlaybackQuality a, PlaybackQuality b, bool hasSeparateAudio) {
  if (hasSeparateAudio && a.hasAudio != b.hasAudio) {
    return a.hasAudio ? b : a;
  }
  final int aRank = codecRank(a.codec, a.container);
  final int bRank = codecRank(b.codec, b.container);
  if (aRank != bRank) return aRank < bRank ? a : b;
  final int aBitrate = a.bitrate ?? 0;
  final int bBitrate = b.bitrate ?? 0;
  if (aBitrate != bBitrate) return aBitrate > bBitrate ? a : b;
  return a;
}

/// The language's own name, which reads the same in every interface language.
/// Empty when [code] is missing.
String languageName(String? code) {
  final String value = (code ?? '').toLowerCase().split('-').first;
  const Map<String, String> names = <String, String>{
    'zh-hans': '简体中文',
    'zh-hant': '繁體中文',
    'en': 'English',
    'ru': 'Русский',
    'de': 'Deutsch',
    'fr': 'Français',
    'es': 'Español',
    'it': 'Italiano',
    'pt': 'Português',
    'pl': 'Polski',
    'uk': 'Українська',
    'tr': 'Türkçe',
    'nl': 'Nederlands',
    'sv': 'Svenska',
    'ja': '日本語',
    'ko': '한국어',
    'zh': '中文',
    'hi': 'हिन्दी',
    'ar': 'العربية',
    'id': 'Bahasa Indonesia',
    'vi': 'Tiếng Việt',
    'th': 'ไทย',
    'bn': 'বাংলা',
    'cs': 'Čeština',
    'el': 'Ελληνικά',
    'fa': 'فارسی',
    'fil': 'Filipino',
    'he': 'עברית',
    'iw': 'עברית',
    'hu': 'Magyar',
    'kk': 'Қазақша',
    'ml': 'മലയാളം',
    'mr': 'मराठी',
    'ms': 'Bahasa Melayu',
    'pa': 'ਪੰਜਾਬੀ',
    'ro': 'Română',
    'ta': 'தமிழ்',
    'te': 'తెలుగు',
    'ur': 'اردو',
    'uz': 'Oʻzbekcha',
  };
  return names[(code ?? '').toLowerCase()] ?? names[value] ?? value.toUpperCase();
}

/// What YouTube writes into the address of a sound stream: its language and
/// whether it is `original`, `dubbed`, `dubbed-auto` or `descriptive`. Not every
/// source repeats that beside the address.
({String? language, String? kind}) audioTags(String url) {
  final String tags = Uri.tryParse(url)?.queryParameters['xtags'] ?? '';
  final Map<String, String> found = <String, String>{
    for (final String tag in tags.split(':'))
      if (tag.contains('=')) tag.substring(0, tag.indexOf('=')): tag.substring(tag.indexOf('=') + 1),
  };
  return (language: found['lang'], kind: found['acont']);
}

String subtitleId(String label, String? languageCode, bool autoGenerated) {
  return '${languageCode ?? label}|${autoGenerated ? 'auto' : 'manual'}';
}
