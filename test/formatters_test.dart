import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/core/formatters.dart';

void main() {
  group('parseIsoDuration', () {
    test('parses hours, minutes and seconds', () {
      expect(parseIsoDuration('PT1H2M3S'), const Duration(hours: 1, minutes: 2, seconds: 3));
    });

    test('parses seconds only', () {
      expect(parseIsoDuration('PT45S'), const Duration(seconds: 45));
    });

    test('parses days and hours', () {
      expect(parseIsoDuration('P1DT2H'), const Duration(days: 1, hours: 2));
    });

    test('parses fractional seconds', () {
      expect(parseIsoDuration('PT1M2.5S'), const Duration(minutes: 1, seconds: 2, milliseconds: 500));
    });

    test('returns zero for live and malformed values', () {
      expect(parseIsoDuration(null), Duration.zero);
      expect(parseIsoDuration(''), Duration.zero);
      expect(parseIsoDuration('P0D'), Duration.zero);
      expect(parseIsoDuration('not-a-duration'), Duration.zero);
    });

    test('handles negative durations', () {
      expect(parseIsoDuration('-PT10S'), const Duration(seconds: -10));
    });
  });

  group('formatDuration', () {
    test('omits zero durations', () {
      expect(formatDuration(Duration.zero), '');
    });

    test('formats under an hour', () {
      expect(formatDuration(const Duration(seconds: 65)), '1:05');
    });

    test('formats hours', () {
      expect(formatDuration(const Duration(hours: 1, minutes: 1, seconds: 1)), '1:01:01');
    });

    test('clock never hides a zero', () {
      expect(formatClock(Duration.zero), '0:00');
    });
  });

  group('counts', () {
    test('compacts large counts', () {
      expect(compactCount(999), '999');
      expect(compactCount(1500), '1.5K');
      expect(compactCount(2500000), '2.5M');
      expect(compactCount(null), '');
    });

    test('labels views', () {
      expect(viewLabel(null), 'Views unavailable');
      expect(viewLabel(1), '1 view');
      expect(viewLabel(1500), '1.5K views');
    });
  });

  group('relativeTime', () {
    final DateTime now = DateTime.utc(2026, 12, 14, 12);

    test('describes recent instants', () {
      expect(relativeTime(now, now: now), 'just now');
      expect(relativeTime(now.subtract(const Duration(minutes: 1)), now: now), '1 minute ago');
      expect(relativeTime(now.subtract(const Duration(hours: 2)), now: now), '2 hours ago');
      expect(relativeTime(now.subtract(const Duration(days: 3)), now: now), '3 days ago');
      expect(relativeTime(now.subtract(const Duration(days: 14)), now: now), '2 weeks ago');
      expect(relativeTime(now.subtract(const Duration(days: 60)), now: now), '2 months ago');
      expect(relativeTime(now.subtract(const Duration(days: 365)), now: now), '1 year ago');
    });

    test('treats future timestamps as just now', () {
      expect(relativeTime(now.add(const Duration(days: 1)), now: now), 'just now');
    });
  });

  test('formatBytes uses binary units', () {
    expect(formatBytes(512), '512 B');
    expect(formatBytes(2048), '2.0 KB');
    expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
    expect(formatBytes(3 * 1024 * 1024 * 1024), '3.0 GB');
  });
}
