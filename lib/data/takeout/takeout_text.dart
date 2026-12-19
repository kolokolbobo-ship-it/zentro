/// Low-level readers for the text formats Takeout uses. Everything here works
/// from content, never from file or column names, because Google translates
/// both to the language of the account.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:intl/date_symbol_data_local.dart' show dateTimeSymbolMap;
import 'package:intl/date_symbols.dart';

/// Decodes [bytes] whatever the export or a re-saving editor left behind:
/// UTF-8 (with or without BOM), UTF-16, or Windows-1251 as the last resort.
String decodeTakeoutText(Uint8List bytes) {
  if (bytes.length >= 2) {
    if (bytes[0] == 0xFF && bytes[1] == 0xFE) return _utf16(bytes, Endian.little);
    if (bytes[0] == 0xFE && bytes[1] == 0xFF) return _utf16(bytes, Endian.big);
  }
  final bool bom = bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF;
  final Uint8List body = bom ? Uint8List.sublistView(bytes, 3) : bytes;
  try {
    return utf8.decode(body);
  } on FormatException {
    // A few bad bytes in an otherwise UTF-8 file are damage, not another
    // encoding: keep the file and lose only those characters.
    final String lenient = utf8.decode(body, allowMalformed: true);
    final int bad = '\uFFFD'.allMatches(lenient).length;
    final int nonAscii = body.where((int b) => b >= 0x80).length;
    return bad * 4 < nonAscii ? lenient : _windows1251(body);
  }
}

String _utf16(Uint8List bytes, Endian endian) {
  final ByteData data = ByteData.sublistView(bytes, 2);
  return String.fromCharCodes(<int>[
    for (int i = 0; i + 1 < data.lengthInBytes; i += 2) data.getUint16(i, endian),
  ]);
}

const String _cp1251High =
    'ЂЃ‚ѓ„…†‡€‰Љ‹ЊЌЋЏђ‘’“”•–—\uFFFD™љ›њќћџ\u00A0ЎўЈ¤Ґ¦§Ё©Є«¬\u00AD®Ї°±Ііґµ¶·ё№є»јЅѕї'
    'АБВГДЕЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯабвгдежзийклмнопрстуфхцчшщъыьэюя';

String _windows1251(Uint8List bytes) {
  final StringBuffer out = StringBuffer();
  for (final int b in bytes) {
    out.write(b < 0x80 ? String.fromCharCode(b) : _cp1251High[b - 0x80]);
  }
  return out.toString();
}

/// RFC 4180 reader that also accepts `;` and tab separated files, which
/// spreadsheet apps produce when an export is opened and saved again.
List<List<String>> parseTakeoutCsv(String text) {
  final String firstLine = text
      .split('\n')
      .firstWhere((String line) => line.trim().isNotEmpty, orElse: () => '');
  String separator = ',';
  for (final String candidate in <String>[';', '\t']) {
    if (candidate.allMatches(firstLine).length > separator.allMatches(firstLine).length) {
      separator = candidate;
    }
  }
  final List<List<String>> rows = <List<String>>[];
  List<String> row = <String>[];
  final StringBuffer cell = StringBuffer();
  bool quoted = false;

  void endCell() {
    row.add(cell.toString().trim());
    cell.clear();
  }

  void endRow() {
    endCell();
    if (row.any((String value) => value.isNotEmpty)) rows.add(row);
    row = <String>[];
  }

  for (int i = 0; i < text.length; i++) {
    final String ch = text[i];
    if (quoted) {
      if (ch != '"') {
        cell.write(ch);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (ch == '"' && cell.isEmpty) {
      quoted = true;
    } else if (ch == separator) {
      endCell();
    } else if (ch == '\n') {
      endRow();
    } else if (ch != '\r') {
      cell.write(ch);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}

String unescapeHtml(String value) {
  return value.replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|\w+);'), (Match m) {
    final String name = m.group(1)!;
    if (name.startsWith('#')) {
      final int? code = name.startsWith('#x')
          ? int.tryParse(name.substring(2), radix: 16)
          : int.tryParse(name.substring(1));
      return code == null || code > 0x10FFFF ? m.group(0)! : String.fromCharCode(code);
    }
    return switch (name) {
      'amp' => '&',
      'lt' => '<',
      'gt' => '>',
      'quot' => '"',
      'apos' => "'",
      'nbsp' || 'emsp' || 'ensp' => ' ',
      _ => m.group(0)!,
    };
  });
}

/// Reads the localized timestamps of HTML exports, for example
/// `Dec 1, 2023, 10:00:00 PM CET`, `1 дек. 2023 г., 22:00:00 MSK` or
/// `2023/12/01 22:00:00 JST`. Returns null rather than a guess when the parts
/// do not add up. The time zone name is ignored: hours do not matter here.
abstract final class TakeoutDateParser {
  static Map<String, int>? _cachedMonths;

  static Map<String, int> get _months => _cachedMonths ??= _buildMonths();

  static Map<String, int> _buildMonths() {
    final Map<String, int> out = <String, int>{};
    for (final String locale in <String>['en', 'ru', 'de', 'fr', 'es', 'it', 'pl', 'uk', 'tr', 'pt', 'hi']) {
      final DateSymbols? symbols = dateTimeSymbolMap()[locale];
      if (symbols == null) continue;
      for (final List<String> names in <List<String>>[
        symbols.MONTHS,
        symbols.STANDALONEMONTHS,
        symbols.SHORTMONTHS,
        symbols.STANDALONESHORTMONTHS,
      ]) {
        for (int i = 0; i < names.length && i < 12; i++) {
          final String name = names[i].toLowerCase().replaceAll('.', '');
          if (name.length >= 2 && int.tryParse(name) == null) out.putIfAbsent(name, () => i + 1);
        }
      }
    }
    return out;
  }

  static final RegExp _time = RegExp(r'(\d{1,2}):(\d{2})(?::(\d{2}))?');
  static final RegExp _pm = RegExp(r'(\bpm\b|p\.\s?m\.|오후|午後|अपराह्न)', caseSensitive: false);
  static final RegExp _am = RegExp(r'(\bam\b|a\.\s?m\.|오전|午前|पूर्वाह्न)', caseSensitive: false);

  static DateTime? parse(String input) {
    final String text = input.replaceAll(RegExp('[\u00A0\u202F\u2009]'), ' ').trim();
    final RegExpMatch? time = _time.firstMatch(text);
    if (time == null) return null;
    int hour = int.parse(time.group(1)!);
    final int minute = int.parse(time.group(2)!);
    final int second = int.tryParse(time.group(3) ?? '') ?? 0;
    if (_pm.hasMatch(text) && hour < 12) hour += 12;
    if (_am.hasMatch(text) && hour == 12) hour = 0;

    final String dateText = text.substring(0, time.start).toLowerCase();
    final List<int> numbers = RegExp(
      r'\d+',
    ).allMatches(dateText).map((RegExpMatch m) => int.parse(m.group(0)!)).toList(growable: false);
    final int yearAt = numbers.indexWhere((int n) => n >= 2005 && n <= 2100);
    if (yearAt < 0) return null;
    final int year = numbers[yearAt];
    final List<int> rest = <int>[...numbers]..removeAt(yearAt);

    int? month;
    for (final String word in dateText.split(RegExp(r'[^\p{L}\p{M}]+', unicode: true))) {
      month ??= _months[word];
    }
    int? day;
    if (month != null) {
      if (rest.length == 1) day = rest.first;
    } else if (rest.length == 2) {
      // Year first (ja, ko) means month then day; otherwise day.month.year.
      month = yearAt == 0 ? rest[0] : rest[1];
      day = yearAt == 0 ? rest[1] : rest[0];
    }
    if (month == null || day == null || month < 1 || month > 12 || day < 1 || day > 31) return null;
    if (hour > 23 || minute > 59 || second > 59) return null;
    final DateTime value = DateTime.utc(year, month, day, hour, minute, second);
    return value.month == month ? value : null;
  }
}
