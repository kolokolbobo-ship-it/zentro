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

String compactCount(int? value) {
  if (value == null) return '';
  if (value < 1000) return '$value';
  return NumberFormat.compact(locale: 'en').format(value);
}

String viewLabel(int? value) {
  if (value == null) return 'Views unavailable';
  final String count = compactCount(value);
  return value == 1 ? '1 view' : '$count views';
}

String relativeTime(DateTime? date, {DateTime? now}) {
  if (date == null) return '';
  final DateTime current = now ?? DateTime.now();
  final Duration diff = current.difference(date.toLocal());
  if (diff.isNegative) return 'just now';
  if (diff.inSeconds < 60) return 'just now';
  if (diff.inMinutes < 60) {
    final int m = diff.inMinutes;
    return '$m minute${m == 1 ? '' : 's'} ago';
  }
  if (diff.inHours < 24) {
    final int h = diff.inHours;
    return '$h hour${h == 1 ? '' : 's'} ago';
  }
  if (diff.inDays < 7) {
    final int d = diff.inDays;
    return '$d day${d == 1 ? '' : 's'} ago';
  }
  if (diff.inDays < 30) {
    final int w = diff.inDays ~/ 7;
    return '$w week${w == 1 ? '' : 's'} ago';
  }
  if (diff.inDays < 365) {
    final int m = diff.inDays ~/ 30;
    return '$m month${m == 1 ? '' : 's'} ago';
  }
  final int y = diff.inDays ~/ 365;
  return '$y year${y == 1 ? '' : 's'} ago';
}

String fullDate(DateTime? date) {
  if (date == null) return '';
  return DateFormat.yMMMMd('en').format(date.toLocal());
}

String shortDate(DateTime? date) {
  if (date == null) return '';
  return DateFormat.yMMMd('en').format(date.toLocal());
}

String greetingFor(AppStrings strings) {
  final int hour = DateTime.now().hour;
  if (hour < 5) return strings.greetingNight;
  if (hour < 12) return strings.greetingMorning;
  if (hour < 18) return strings.greetingAfternoon;
  return strings.greetingEvening;
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}
