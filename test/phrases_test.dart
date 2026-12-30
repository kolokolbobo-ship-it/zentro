import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zentro/data/phrases/captions.dart';
import 'package:zentro/data/phrases/phrase_store.dart';

void main() {
  test('reads WebVTT and SRT, and automatic subtitles without repeats', () {
    final List<Caption> vtt = parseCaptions('''
WEBVTT
Kind: captions

NOTE nothing

00:00:01.000 --> 00:00:03.000 align:start
Hello <c.yellow>there</c> &amp; welcome

1:02:03.500 --> 1:02:05.000
second
third
''');
    expect(vtt.map((Caption c) => c.text), <String>['Hello there & welcome', 'second', 'third']);
    expect(vtt.last.start, const Duration(hours: 1, minutes: 2, seconds: 3, milliseconds: 500));
    expect(parseCaptions('1\r\n00:00:01,000 --> 00:00:02,000\r\nпривет\r\n\r\n2\r\n').single.text, 'привет');

    final List<Caption> auto = parseCaptions('''
WEBVTT

00:00:00.160 --> 00:00:02.310 align:start position:0%
 
we<00:00:00.320><c> begin</c><00:00:00.640><c> here</c>

00:00:02.310 --> 00:00:02.320 align:start position:0%
we begin here
 

00:00:02.320 --> 00:00:04.000 align:start position:0%
we begin here
and<00:00:02.500><c> go</c><00:00:02.800><c> on</c>
''');
    expect(auto.map((Caption c) => c.text), <String>['we begin here', 'and go on']);
    expect(auto.last.start, const Duration(seconds: 2, milliseconds: 320));
    expect(parseCaptions('<html>'), isEmpty);
  });

  group('finds', () {
    const List<Caption> lines = <Caption>[
      Caption(Duration(seconds: 1), 'Ещё раз, друзья: чёрная дыра'),
      Caption(Duration(seconds: 4), 'светит. It’s a Café day'),
      Caption(Duration(seconds: 9), '今日はいい天気ですね'),
      Caption(Duration(seconds: 12), 'दुनिया में'),
    ];

    test('words whatever their letters look like, and marks them', () {
      final CaptionHit hit = findPhrase(lines, 'еще РАЗ друзья').single;
      expect(hit.start, const Duration(seconds: 1));
      expect(hit.text.substring(hit.from, hit.to), 'Ещё раз, друзья');
      final CaptionHit cafe = findPhrase(lines, 'its a cafe').single;
      expect(cafe.text.substring(cafe.from, cafe.to), 'It’s a Café');
    });

    test('a phrase over two lines, at the time of the first', () {
      final CaptionHit hit = findPhrase(lines, 'дыра светит').single;
      expect(hit.start, const Duration(seconds: 1));
      expect(hit.text.substring(hit.from, hit.to), 'дыра светит');
    });

    test('a begun word, but not the middle of one', () {
      expect(findPhrase(lines, 'чер'), hasLength(1));
      expect(findPhrase(lines, 'рная'), isEmpty);
      expect(findPhrase(lines, '  ?! '), isEmpty);
    });

    test('languages without spaces and with marks', () {
      final CaptionHit hit = findPhrase(lines, 'いい天気').single;
      expect(hit.text.substring(hit.from, hit.to), 'いい天気');
      expect(findPhrase(lines, 'दुनिया'), hasLength(1));
    });
  });

  group('the store', () {
    late Directory folder;
    late PhraseStore store;
    const List<Caption> talk = <Caption>[
      Caption(Duration(seconds: 5), 'Сегодня говорим про чёрные'),
      Caption(Duration(seconds: 8), 'дыры и "звёзды" AND NOT всё'),
      Caption(Duration(seconds: 80), 'снова чёрные дыры'),
    ];

    setUp(() async {
      sqfliteFfiInit();
      folder = Directory.systemTemp.createTempSync('zentro_phrases');
      store = await PhraseStore.open(path: p.join(folder.path, 'phrases.db'), factory: databaseFactoryFfi);
    });
    tearDown(() async {
      await store.close();
      folder.deleteSync(recursive: true);
    });

    test('finds every place in every allowed video', () async {
      expect(store.engine, 'fts5');
      await store.put('a', 'ru', talk);
      await store.put('b', 'ru', const <Caption>[Caption(Duration(seconds: 3), 'Черные дыры опять')]);
      await store.put('c', 'ja', const <Caption>[Caption(Duration(seconds: 7), '今日はいい天気ですね')]);
      final List<PhraseResult> found = await store.search('черные дыр', allowed: <String>{'a', 'b', 'c'});
      expect(found.map((PhraseResult r) => r.videoId), <String>['b', 'a']);
      expect(found.last.hits.map((CaptionHit h) => h.start.inSeconds), <int>[5, 80]);
      expect((await store.search('черные', allowed: <String>{'a'})).single.videoId, 'a');
      expect((await store.search('天気', allowed: <String>{'c'})).single.hits.single.start.inSeconds, 7);
    });

    test('takes signs and operators for what they are', () async {
      await store.put('a', 'ru', talk);
      for (final String odd in <String>['"', "'", '*', 'AND NOT', 'звёзды" OR', '-', '(', 'text:дыры', '']) {
        await store.search(odd, allowed: <String>{'a'});
      }
      expect(await store.search('"звёзды" AND not', allowed: <String>{'a'}), hasLength(1));
    });

    test('knows what has no subtitles, replaces, and forgets', () async {
      await store.put('quiet', '', const <Caption>[]);
      await store.put('a', 'ru', talk);
      await store.put('a', 'ru', const <Caption>[Caption(Duration.zero, 'другое')]);
      expect(await store.known(), <String>{'quiet', 'a'});
      expect(await store.count(), 1);
      expect(await store.search('дыры', allowed: <String>{'a'}), isEmpty);
      await store.keepOnly(<String>{'quiet'});
      expect(await store.captions('a'), isNull);
      expect(await store.search('другое', allowed: <String>{'a'}), isEmpty);
      for (int i = 0; i < 40; i++) {
        await store.put('v$i', 'en', <Caption>[for (int j = 0; j < 400; j++) Caption(Duration(seconds: j), 'line $j of a long video $i')]);
      }
      final int full = await store.sizeBytes();
      await store.clear();
      expect(await store.sizeBytes(), lessThan(full ~/ 4));
    });
  });
}
