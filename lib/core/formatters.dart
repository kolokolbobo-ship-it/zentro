import 'package:intl/intl.dart';

import 'l10n/app_strings.dart';

/// Parses an ISO-8601 duration as returned by YouTube (`PT1H2M3S`).
/// Returns [Duration.zero] for unparseable input rather than throwing, because
/// live streams and premieres sometimes carry unusual values.
Duration parseIsoDuration(String? value) {
  if (value == null || value.isEmpty) return Duration.zero;
  final RegExpMatch? match = RegExp(
    r'^(-)?P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+(?:\.\d+)?)S)?)?$',
  ).firstMatch(value.trim());
  if (match == null) return Duration.zero;
  final bool negative = match.group(1) != null;
  final int days = int.tryParse(match.group(2) ?? '') ?? 0;
  final int hours = int.tryParse(match.group(3) ?? '') ?? 0;
  final int minutes = int.tryParse(match.group(4) ?? '') ?? 0;
  final double seconds = double.tryParse(match.group(5) ?? '') ?? 0;
  final Duration duration = Duration(
    days: days,
    hours: hours,
    minutes: minutes,
    milliseconds: (seconds * 1000).round(),
  );
  return negative ? -duration : duration;
}

String formatDuration(Duration duration) {
  if (duration <= Duration.zero) return '';
  final int totalSeconds = duration.inSeconds;
  final int hours = totalSeconds ~/ 3600;
  final int minutes = (totalSeconds % 3600) ~/ 60;
  final int seconds = totalSeconds % 60;
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

String formatClock(Duration duration) {
  if (duration <= Duration.zero) return '0:00';
  return formatDuration(duration);
}

/// `1.5×`, or `1,5×` where the language writes a comma.
String formatSpeed(double rate, String locale) => '${NumberFormat('0.##', locale).format(rate)}×';

String compactCount(int? value, {String locale = 'en'}) {
  if (value == null) return '';
  if (value < 1000) return '$value';
  return NumberFormat.compact(locale: locale).format(value);
}

/// "1.5K views" in the interface language, or nothing when unknown.
String viewLabel(AppStrings strings, int? value) {
  if (value == null) return '';
  return strings.views(value, shown: compactCount(value, locale: strings.languageCode));
}

String subscriberLabel(AppStrings strings, {required int? count, required bool hidden}) {
  if (hidden) return strings.subscribersHidden;
  if (count == null) return '';
  return strings.subscribersCount(count, shown: compactCount(count, locale: strings.languageCode));
}

String videoCountLabel(AppStrings strings, int? count) {
  if (count == null) return '';
  return strings.videosCount(count, shown: compactCount(count, locale: strings.languageCode));
}

String relativeTime(AppStrings strings, DateTime? date, {DateTime? now}) {
  if (date == null) return '';
  final Duration diff = (now ?? DateTime.now()).difference(date.toLocal());
  if (diff.inSeconds < 60) return strings.justNow;
  if (diff.inMinutes < 60) return strings.minutesAgo(diff.inMinutes);
  if (diff.inHours < 24) return strings.hoursAgo(diff.inHours);
  if (diff.inDays < 7) return strings.daysAgo(diff.inDays);
  if (diff.inDays < 30) return strings.weeksAgo(diff.inDays ~/ 7);
  if (diff.inDays < 365) return strings.monthsAgo(diff.inDays ~/ 30);
  return strings.yearsAgo(diff.inDays ~/ 365);
}

String greetingFor(AppStrings strings) {
  final int hour = DateTime.now().hour;
  if (hour < 5) return strings.greetingNight;
  if (hour < 12) return strings.greetingMorning;
  if (hour < 18) return strings.greetingAfternoon;
  return strings.greetingEvening;
}

String formatBytes(AppStrings strings, int bytes) {
  final List<String> units = strings.byteUnits;
  double value = bytes.toDouble();
  int unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final NumberFormat format = NumberFormat.decimalPatternDigits(
    locale: strings.languageCode,
    decimalDigits: unit == 0 ? 0 : 1,
  );
  return '${format.format(value)} ${units[unit]}';
}
