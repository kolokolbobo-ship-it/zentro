import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zentro/data/import_control.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/recommendations/interest_profile.dart';
import 'package:zentro/data/takeout/takeout_importer.dart';
import 'package:zentro/data/takeout/takeout_models.dart';
import 'package:zentro/data/takeout/takeout_parser.dart';
import 'package:zentro/data/takeout/takeout_text.dart';
import 'package:zentro/data/takeout/topic_classifier.dart';
import 'package:zentro/data/youtube/models.dart';

import 'support/takeout_fixture.dart';

final DateTime now = DateTime.utc(2026, 12, 20, 12);

Future<TakeoutData> parse(Map<String, Object> files) =>
    TakeoutParser(now: now).parseFile(tempFile('takeout.zip', takeoutZip(files)));

Matcher failsWith(TakeoutError error) =>
    throwsA(isA<TakeoutException>().having((TakeoutException e) => e.error, 'error', error));

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting();
  });

  group('text', () {
    test('decodes every encoding an export can arrive in', () {
      const String text = 'Привет, 日本 «тест»';
      expect(decodeTakeoutText(utf8.encode(text)), text);
      expect(decodeTakeoutText(Uint8List.fromList(<int>[0xEF, 0xBB, 0xBF, ...utf8.encode(text)])), text);
      final List<int> le = <int>[0xFF, 0xFE, for (final int u in text.codeUnits) ...<int>[u & 255, u >> 8]];
      final List<int> be = <int>[0xFE, 0xFF, for (final int u in text.codeUnits) ...<int>[u >> 8, u & 255]];
      expect(decodeTakeoutText(Uint8List.fromList(le)), text);
      expect(decodeTakeoutText(Uint8List.fromList(be)), text);
      // "Привет" in Windows-1251.
      expect(decodeTakeoutText(Uint8List.fromList(<int>[0xCF, 0xF0, 0xE8, 0xE2, 0xE5, 0xF2])), 'Привет');
      // One broken byte in UTF-8 loses one character, not the file.
      final String damaged = decodeTakeoutText(Uint8List.fromList(<int>[...utf8.encode('Привет '), 0xD0, 0x20]));
      expect(damaged, startsWith('Привет '));
    });

    test('csv: quotes, separators, line breaks', () {
      expect(parseTakeoutCsv('a,"b, ""c""",d\r\n\r\n1,"two\nlines",3\n'), <List<String>>[
        <String>['a', 'b, "c"', 'd'],
        <String>['1', 'two\nlines', '3'],
      ]);
      expect(parseTakeoutCsv('a;b;c\n1;2;3').last, <String>['1', '2', '3']);
    });

    test('dates in the languages Google exports', () {
      final DateTime expected = DateTime.utc(2023, 12, 1, 22, 5, 9);
      for (final String text in <String>[
        'Dec 1, 2023, 10:05:09 PM CET',
        '1 дек. 2023 г., 22:05:09 MSK',
        '01.12.2023, 22:05:09 MEZ',
        '1 déc. 2023, 22:05:09 CET',
        '1 dic 2023, 22:05:09 CET',
        '1 dic 2023, 22:05:09 CET',
        '1 gru 2023, 22:05:09 CET',
        '1 груд. 2023 р., 22:05:09 EET',
        '1 Ara 2023 22:05:09 TRT',
        '1 de dez. de 2023, 22:05:09 BRT',
        '2023/12/01 22:05:09 JST',
        '2023. 12. 1. 오후 10:05:09 KST',
      ]) {
        expect(TakeoutDateParser.parse(text), expected, reason: text);
      }
      expect(TakeoutDateParser.parse('no date here'), isNull);
      expect(TakeoutDateParser.parse('99.99.2023, 22:05:09'), isNull);
    });

    test('topics: no known word means no topic', () {
      expect(TopicClassifier.classify('Minecraft gameplay part 3'), 'gaming');
      expect(TopicClassifier.classify('Новости дня'), 'news');
      expect(TopicClassifier.classify('Something entirely unrelated'), isNull);
    });
  });

  group('parser', () {
    test('reads JSON history with ads, removed videos, shorts and repeats', () async {
      final TakeoutData data = await parse(<String, Object>{
        'Takeout/YouTube and YouTube Music/history/watch-history.json': jsonEncode(<Object?>[
          for (int i = 0; i < 10; i++) watchJson(i, time: now.subtract(Duration(days: i)), channel: i % 3),
          watchJson(0, time: now.subtract(const Duration(days: 30)), channel: 0),
          watchJson(0, time: now, channel: 0), // exact repeat of the first
          watchJson(50, time: now, url: 'https://www.youtube.com/shorts/'),
          <String, Object?>{
            ...watchJson(60, time: now),
            'details': <Object?>[
              <String, String>{'name': 'From Google Ads'},
            ],
          },
          <String, Object?>{'header': 'YouTube', 'title': 'Watched a video that has been removed', 'time': '$now'},
        ]),
        'Takeout/YouTube and YouTube Music/history/search-history.json': jsonEncode(<Object?>[
          searchJson('котики & co', now),
          searchJson('Котики & co', now.subtract(const Duration(days: 1))),
        ]),
        'Takeout/Mail/mail.json': '[{"title":"private"}]',
      });
      expect(data.videos, hasLength(11));
      expect(data.adsSkipped, 1);
      expect(data.unavailableSkipped, 1);
      expect(data.videos[vid(0)]!.count, 2);
      expect(data.videos[vid(0)]!.title, 'Video number 0');
      expect(data.videos[vid(0)]!.channelId, chan(0));
      expect(data.videos[vid(50)]!.isShort, isTrue);
      expect(data.searches.values.single.query, 'котики & co');
      expect(data.searches.values.single.count, 2);
      expect(data.damagedFiles, isEmpty);
      expect(data.analysis.confidence, TakeoutConfidence.low);
    });

    test('removes a title wrapper in a language it has never seen', () async {
      final TakeoutData data = await parse(<String, Object>{
        'YouTube/x.json': jsonEncode(<Object?>[
          for (int i = 0; i < 12; i++)
            watchJson(i, time: now, wrapper: 'Katsoit videon % loppuun', title: '${String.fromCharCode(65 + i)} day $i'),
        ]),
      });
      expect(data.videos[vid(3)]!.title, 'D day 3');
    });

    test('reads a fully localized Russian archive', () async {
      final TakeoutData data = await parse(<String, Object>{
        'Takeout/YouTube и YouTube Music/история/история просмотров.json': jsonEncode(<Object?>[
          watchJson(1, time: now, wrapper: 'Вы посмотрели видео "%"', title: 'Обзор'),
        ]),
        'Takeout/YouTube и YouTube Music/подписки/подписки.csv':
            'Идентификатор канала,URL канала,Название канала\n'
            '${chan(7)},http://www.youtube.com/channel/${chan(7)},"Наука, просто"\n',
        'Takeout/YouTube и YouTube Music/плейлисты/плейлисты.csv':
            'Идентификатор плейлиста,Видео,Создан,Обновлён,Название плейлиста (исходное),Видимость\n'
            'PLabcdefghijklmnop,Нет,2021-01-01T00:00:00+00:00,2021-01-01T00:00:00+00:00,Дорога: 2021?,Личный\n',
        'Takeout/YouTube и YouTube Music/плейлисты/Дорога_ 2021_-видео.csv':
            'Идентификатор видео,Время создания\n${vid(1)},2021-02-03T04:05:06+00:00\n${vid(2)},2021-02-03T04:05:07+00:00\n',
        'Takeout/YouTube и YouTube Music/плейлисты/Смотреть позже-видео.csv':
            'Идентификатор видео,Время создания\n${vid(3)},2021-02-03T04:05:06+00:00\n',
        'Takeout/YouTube и YouTube Music/плейлисты/Понравившиеся-видео.csv':
            'Идентификатор видео,Время создания\n${vid(4)},2021-02-03T04:05:06+00:00\n',
      });
      expect(data.videos[vid(1)]!.title, 'Обзор');
      expect(data.subscriptions, <String, String>{chan(7): 'Наука, просто'});
      final TakeoutPlaylist road = data.playlists.firstWhere(
        (TakeoutPlaylist p) => p.role == TakeoutPlaylistRole.regular,
      );
      expect(road.name, 'Дорога: 2021?');
      expect(road.youtubeId, 'PLabcdefghijklmnop');
      expect(road.items, hasLength(2));
      expect(data.liked.single.videoId, vid(4));
      expect(data.playlists.where((TakeoutPlaylist p) => p.role == TakeoutPlaylistRole.watchLater), hasLength(1));
    });

    test('reads the HTML history, the default format of Takeout', () async {
      final TakeoutData data = await parse(<String, Object>{
        'Takeout/YouTube und YouTube Music/Verlauf/Wiedergabeverlauf.html': htmlPage(<String>[
          htmlRecord(
            '<a href="https://www.youtube.com/watch?v=${vid(1)}">Katzen &amp; Hunde</a> angesehen<br>'
            '<a href="https://www.youtube.com/channel/${chan(1)}">Tier TV</a><br>01.12.2025, 22:05:09 MEZ<br>',
          ),
          htmlRecord('Ein Video angesehen, das entfernt wurde<br>01.12.2025, 22:05:09 MEZ<br>'),
        ]),
        'Takeout/YouTube und YouTube Music/Verlauf/Suchverlauf.html': htmlPage(<String>[
          htmlRecord(
            'Gesucht nach: <a href="https://www.youtube.com/results?search_query=kuchen+backen">kuchen backen</a>'
            '<br>01.12.2025, 22:05:09 MEZ<br>',
          ),
        ]),
      });
      expect(data.usedHtmlHistory, isTrue);
      final TakeoutVideo video = data.videos[vid(1)]!;
      expect(video.title, 'Katzen & Hunde');
      expect(video.channelTitle, 'Tier TV');
      expect(video.lastWatched, DateTime.utc(2025, 12, 1, 22, 5, 9));
      expect(data.unavailableSkipped, 1);
      expect(data.searches.keys, <String>['kuchen backen']);
    });

    test('one broken file does not cost the rest', () async {
      final TakeoutData data = await parse(<String, Object>{
        'YouTube/history/watch-history.json': '[{"title": "cut o',
        'YouTube/subscriptions/subscriptions.csv': 'Channel Id,Url,Title\n${chan(1)},x,One\n',
      });
      expect(data.damagedFiles, <String>['watch-history.json']);
      expect(data.subscriptions, hasLength(1));
      expect(data.hasWatchHistory, isFalse);
    });

    test('explains what is wrong with files it cannot use', () async {
      Future<TakeoutData> read(String name, List<int> bytes) =>
          TakeoutParser(now: now).parseFile(tempFile(name, bytes));
      final Uint8List good = takeoutZip(<String, Object>{
        'YouTube/subscriptions.csv': 'a,b,c\n${chan(1)},x,One\n' * 500,
      });
      await expectLater(read('a.zip', good.sublist(0, good.length ~/ 2)), failsWith(TakeoutError.damaged));
      await expectLater(read('a.zip', const <int>[]), failsWith(TakeoutError.damaged));
      await expectLater(read('a.tgz', const <int>[0x1F, 0x8B, 8, 0]), failsWith(TakeoutError.tgzArchive));
      await expectLater(read('a.pdf', utf8.encode('%PDF-1.7')), failsWith(TakeoutError.unsupportedFormat));
      await expectLater(
        read('a.zip', takeoutZip(<String, Object>{'Takeout/Mail/all.txt': 'hi'})),
        failsWith(TakeoutError.noYouTubeData),
      );
      await expectLater(
        read('a.zip', takeoutZip(<String, Object>{'YouTube/subscriptions.csv': 'a,b,c\n'})),
        failsWith(TakeoutError.noYouTubeData),
      );
      await expectLater(
        read(
          'a.zip',
          takeoutZip(<String, Object>{'YouTube/subscriptions.csv': 'a,b\n${chan(1)},One\n'}, password: 'secret'),
        ),
        failsWith(TakeoutError.encrypted),
      );
      await expectLater(
        TakeoutParser(now: now).parseFile('Z:/does/not/exist.zip'),
        failsWith(TakeoutError.unreadable),
      );
    });

    test('a single exported file works without a ZIP', () async {
      final TakeoutData data = await TakeoutParser(
        now: now,
      ).parseFile(tempFile('subscriptions.csv', utf8.encode('Channel Id,Url,Title\n${chan(1)},x,One\n')));
      expect(data.subscriptions[chan(1)], 'One');
    });
  });

  group('analysis', () {
    test('ranks by repeated recent interest and scales with the evidence', () async {
      Future<TakeoutAnalysis> analyse(int scale) async => (await parse(<String, Object>{
        'YouTube/h.json': jsonEncode(<Object?>[
          for (int i = 0; i < 8 * scale; i++)
            watchJson(i, time: now.subtract(Duration(hours: i)), channel: 1, title: 'Minecraft build $i'),
          for (int i = 0; i < 2 * scale; i++)
            watchJson(10000 + i, time: now.subtract(Duration(hours: i)), channel: 2, title: 'Plain talk $i'),
          watchJson(99999, time: now, channel: 3, title: 'One accident'),
        ]),
      })).analysis;

      final TakeoutAnalysis small = await analyse(1);
      final TakeoutAnalysis big = await analyse(60);
      expect(small.channels.map((TakeoutInterest i) => i.key), <String>[chan(1), chan(2)]);
      expect(small.topics.single.key, 'gaming');
      expect(small.confidence, TakeoutConfidence.low);
      expect(big.confidence, TakeoutConfidence.good);
      expect(small.channels.first.weight, lessThan(big.channels.first.weight));
    });
  });

  group('import', () {
    late AppDatabase database;
    setUp(() async {
      database = await AppDatabase.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi);
    });
    tearDown(() => database.close());

    Map<String, Object> archive({int videos = 30}) => <String, Object>{
      'YouTube/h.json': jsonEncode(<Object?>[
        for (int i = 0; i < videos; i++)
          watchJson(i, time: now.subtract(Duration(hours: i + 1)), channel: i % 4, title: 'Football match $i'),
        searchJson('goals', now),
      ]),
      'YouTube/subscriptions.csv': 'a,b,c\n${chan(1)},x,One\n${chan(9)},x,Nine\n',
      'YouTube/Trip-videos.csv': 'Video ID,Time\n${vid(1)},2021-02-03T04:05:06+00:00\n${vid(500)},\n',
      'YouTube/Watch later-videos.csv': 'Video ID,Time\n${vid(2)},2021-02-03T04:05:06+00:00\n',
      'YouTube/Liked videos.csv': 'Video ID,Time\n${vid(3)},2021-02-03T04:05:06+00:00\n',
    };

    Future<TakeoutImportResult> apply(TakeoutData data, {ImportCancelToken? cancel}) => TakeoutImporter(
      database,
    ).apply(data, const TakeoutSelection(), cancel: cancel ?? ImportCancelToken(), now: now);

    test('reads in an isolate, reports progress and fills the library', () async {
      final List<TakeoutProgress> progress = <TakeoutProgress>[];
      final TakeoutData data = await TakeoutImporter.read(
        tempFile('t.zip', takeoutZip(archive())),
        cancel: ImportCancelToken(),
        onProgress: progress.add,
      );
      expect(progress.first.phase, TakeoutPhase.opening);
      expect(progress.last.phase, TakeoutPhase.analyzing);
      expect(progress.last.records, data.records);

      final TakeoutImportResult result = await apply(data);
      expect(result.history, 30);
      expect(result.subscriptions, 2);
      expect(result.likes, 1);
      expect(result.playlists, 1);
      expect(result.playlistItems, 3);
      expect(result.searches, 1);
      expect((await database.library.subscriptions()).map((Channel c) => c.title), <String>['One', 'Nine']);
      expect(await database.library.isInPlaylist('system_watch_later', vid(2)), isTrue);
      expect(await database.library.isLiked(vid(3)), isTrue);

      final InterestProfile profile = computeInterestProfile(
        history: const <HistoryEntry>[],
        likes: const <(Video, DateTime)>[],
        seeds: await database.interests.seeds(),
        now: now,
      );
      expect(profile.topCategories(), contains('sports'));
      expect(profile.topChannels().first, chan(1));
    });

    test('a second import adds nothing and keeps what the user changed', () async {
      final TakeoutData data = await parse(archive());
      await apply(data);
      final int seeds = (await database.interests.seeds()).length;
      final LocalPlaylist trip = (await database.library.playlists()).firstWhere((LocalPlaylist p) => !p.isSystem);
      await database.library.updatePlaylist(trip.id, name: 'My trip');
      await database.videos.updateProgress(vid(0), const Duration(seconds: 40), const Duration(minutes: 4));

      final TakeoutImportResult again = await apply(data);
      expect(
        again.history + again.subscriptions + again.likes + again.playlists + again.playlistItems + again.searches,
        0,
      );
      expect(await database.interests.seeds(), hasLength(seeds));
      expect((await database.library.playlist(trip.id))!.name, 'My trip');
      expect(await database.videos.resumePosition(vid(0)), const Duration(seconds: 40));
    });

    test('cancelling leaves the profile untouched', () async {
      await database.library.subscribe(Channel(id: chan(50), title: 'Mine'));
      final TakeoutData data = await parse(archive(videos: 3000));
      final ImportCancelToken cancel = ImportCancelToken();
      await expectLater(
        TakeoutImporter(database).apply(
          data,
          const TakeoutSelection(),
          cancel: cancel,
          now: now,
          onProgress: (double f) {
            if (f > 0.3) cancel.cancel();
          },
        ),
        throwsA(isA<ImportCancelled>()),
      );
      expect(await database.videos.historyCount(), 0);
      expect(await database.interests.seeds(), isEmpty);
      expect((await database.library.subscriptions()).single.title, 'Mine');

      final ImportCancelToken early = ImportCancelToken()..cancel();
      await expectLater(
        TakeoutImporter.read(tempFile('t.zip', takeoutZip(archive())), cancel: early),
        throwsA(isA<ImportCancelled>()),
      );
    });

    test('only the chosen parts are written', () async {
      final TakeoutData data = await parse(archive());
      await TakeoutImporter(database).apply(
        data,
        const TakeoutSelection(history: false, searches: false, playlists: false, interests: false),
        cancel: ImportCancelToken(),
      );
      expect(await database.videos.historyCount(), 0);
      expect(await database.library.searchHistory(), isEmpty);
      expect(await database.interests.seeds(), isEmpty);
      expect(await database.library.subscriptionCount(), 2);
    });

    test('handles a large history in reasonable time', () async {
      final Stopwatch watch = Stopwatch()..start();
      final String path = tempFile('big.zip', takeoutZip(archive(videos: 40000)));
      final int built = watch.elapsedMilliseconds;
      final TakeoutData data = await TakeoutImporter.read(path, cancel: ImportCancelToken());
      final int read = watch.elapsedMilliseconds;
      await apply(data);
      stdout.writeln('40k records: build ${built}ms, read ${read - built}ms, write ${watch.elapsedMilliseconds - read}ms');
      expect(await database.videos.historyCount(), greaterThan(39000));
    });
  });
}
