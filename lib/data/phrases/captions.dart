/// Subtitles as text with times, and the search in them.
library;

/// Something said, and when.
class Caption {
  const Caption(this.start, this.text);

  final Duration start;
  final String text;
}

/// A place where the words are said. [text] is what is said there, and the
/// words are its part from [from] to [to].
class CaptionHit {
  const CaptionHit(this.start, this.text, this.from, this.to);

  final Duration start;
  final String text;
  final int from;
  final int to;
}

final RegExp _times = RegExp(r'^(?:(\d+):)?(\d{1,2}):(\d{2})[.,](\d{3})\s+-->');
final RegExp _tag = RegExp(r'<[^>]*>');

/// Reads WebVTT and SRT. The automatic subtitles of YouTube repeat every line
/// while the next one appears under it; here each comes once.
List<Caption> parseCaptions(String source) {
  final List<Caption> result = <Caption>[];
  Duration? start;
  String last = '';
  for (String line in source.replaceAll('\r', '').split('\n')) {
    final RegExpMatch? time = _times.firstMatch(line.trimLeft());
    if (time != null) {
      start = Duration(
        hours: int.parse(time[1] ?? '0'),
        minutes: int.parse(time[2]!),
        seconds: int.parse(time[3]!),
        milliseconds: int.parse(time[4]!),
      );
      continue;
    }
    // A line that belongs to no time is a header, a number or a comment.
    if (start == null) continue;
    if (line.isEmpty) {
      start = null;
      continue;
    }
    line = _plain(line);
    if (line.isEmpty || line == last) continue;
    last = line;
    result.add(Caption(start, line));
  }
  return result;
}

String _plain(String line) => line
    .replaceAll(_tag, '')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&amp;', '&')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

const Map<String, String> _folded = <String, String>{
  'àáâãäåāăą': 'a', 'çćčĉ': 'c', 'ďđ': 'd', 'èéêëēėęě': 'e', 'ğĝ': 'g', 'ìíîïīįı': 'i', 'ł': 'l', 'ñńň': 'n', //
  'òóôõöøōő': 'o', 'ř': 'r', 'śšş': 's', 'ťţ': 't', 'ùúûüūůűų': 'u', 'ýÿ': 'y', 'źżž': 'z', 'ё': 'е',
};
final Map<int, int> _fold = <int, int>{
  for (final MapEntry<String, String> e in _folded.entries)
    for (final int unit in e.key.codeUnits) unit: e.value.codeUnitAt(0),
};
final RegExp _word = RegExp(r'[\p{L}\p{N}\p{M}]', unicode: true);

/// Whether a language writes [unit] without spaces around words.
bool _isUnspaced(int unit) => unit >= 0x3040 && unit <= 0x30ff || unit >= 0x3400 && unit <= 0x9fff;

/// The words of [text] for the search: small letters, no accents, single
/// spaces. [places] receives, for each letter, where it is in [text].
String foldWords(String text, [List<int>? places]) {
  final StringBuffer out = StringBuffer();
  bool space = true;
  int i = 0;
  for (final int rune in text.runes) {
    final String letter = String.fromCharCode(rune);
    final int at = i;
    i += letter.length;
    if (!_word.hasMatch(letter)) {
      // An apostrophe inside a word does not divide it.
      if (letter == "'" || letter == '’') continue;
      if (!space) {
        out.write(' ');
        places?.add(at);
      }
      space = true;
      continue;
    }
    final bool alone = _isUnspaced(rune);
    if (alone && !space) {
      out.write(' ');
      places?.add(at);
    }
    for (final int unit in letter.toLowerCase().codeUnits) {
      // Small letters made of two marks, such as İ.
      if (unit == 0x307) continue;
      out.writeCharCode(_fold[unit] ?? unit);
      places?.add(at);
    }
    space = false;
    if (alone) {
      out.write(' ');
      places?.add(at);
      space = true;
    }
  }
  return out.toString();
}

/// Every place in [captions] where [phrase] is said, also across two lines. The
/// last word may be only begun.
List<CaptionHit> findPhrase(List<Caption> captions, String phrase, {int most = 200}) {
  final String wanted = foldWords(phrase).trim();
  if (wanted.isEmpty) return const <CaptionHit>[];
  final StringBuffer all = StringBuffer();
  final List<int> begins = <int>[];
  for (final Caption c in captions) {
    begins.add(all.length);
    all
      ..write(c.text)
      ..write(' ');
  }
  final String text = all.toString();
  final List<int> places = <int>[];
  final String folded = foldWords(text, places);
  final List<CaptionHit> hits = <CaptionHit>[];
  int line = 0;
  for (int at = folded.indexOf(wanted); at >= 0 && hits.length < most; at = folded.indexOf(wanted, at + 1)) {
    if (at > 0 && folded.codeUnitAt(at - 1) != 0x20) continue;
    final int from = places[at];
    final int last = places[at + wanted.length - 1];
    final int to = last + (text.codeUnitAt(last) & 0xfc00 == 0xd800 ? 2 : 1);
    while (line + 1 < begins.length && begins[line + 1] <= from) {
      line++;
    }
    int end = line;
    while (end + 1 < begins.length && begins[end + 1] < to) {
      end++;
    }
    final int stop = begins[end] + captions[end].text.length;
    hits.add(CaptionHit(captions[line].start, text.substring(begins[line], stop), from - begins[line], to - begins[line]));
  }
  return hits;
}
