import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zentro/data/import_control.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/local/daos/interest_dao.dart';
import 'package:zentro/data/recommendations/interest_profile.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/data/repositories/settings_repository.dart';
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/data/zentro_code/zentro_code_container.dart';
import 'package:zentro/data/zentro_code/zentro_code_payload.dart';
import 'package:zentro/data/zentro_code/zentro_code_service.dart';

const String password = 'correct horse battery';

Video video(String id, {String channel = 'UCone', String? topic}) => Video(
  id: id,
  title: 'Title $id',
  channelId: channel,
  channelTitle: 'Name $channel',
  description: 'PRIVATE-DESCRIPTION',
  thumbnailUrl: 'https://i.ytimg.com/vi/$id/hq720.jpg',
  duration: const Duration(minutes: 4),
  categoryId: topic,
);

Matcher failsWith(ZentroCodeError error) =>
    throwsA(isA<ZentroCodeException>().having((ZentroCodeException e) => e.error, 'error', error));

/// Re-seals the checksum after tampering, like an attacker would.
Uint8List withChecksum(Uint8List file) {
  final Uint8List body = Uint8List.sublistView(file, 0, file.length - 32);
  return Uint8List.fromList(<int>[...body, ...sha256.convert(body).bytes]);
}

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase a;
  late AppDatabase b;
  // Two independent profiles, as on two devices. `singleInstance` would make
  // both in-memory databases the same one.
  Future<AppDatabase> open() => AppDatabase.open(
    path: '${databaseFactoryFfi.hashCode}',
    factory: _SeparateFactory(databaseFactoryFfi),
  );

  setUp(() async {
    a = await open();
    b = await open();
  });
  tearDown(() async {
    await a.close();
    await b.close();
  });

  Future<void> fill(AppDatabase db) async {
    await db.library.subscribe(const Channel(id: 'UCone', title: 'One', avatarUrl: 'https://yt3.ggpht.com/a'));
    await db.library.toggleLike(video('liked'));
    await db.library.toggleFavorite(video('fav'));
    final LocalPlaylist list = await db.library.createPlaylist(name: 'Список ✓');
    await db.library.addToPlaylist(list.id, video('p2'));
    await db.library.addToPlaylist(list.id, video('p1'));
    await db.library.addToWatchLater(video('later'));
    await db.videos.recordWatchStart(video('seen', channel: 'UCseen', topic: 'music'));
    await db.videos.updateProgress('seen', const Duration(seconds: 230), const Duration(minutes: 4));
    await db.library.recordSearch('лекции');
    await db.library.blockCategory('news', 'News');
    await db.library.dismissVideo('bad');
    await db.settings.set(SettingsRepository.themeKey, 'light');
    await db.settings.set(SettingsRepository.languageKey, 'ru');
    await db.settings.set('secret.token', 'TOKEN');
    await db.cache.write('key', 'CACHED-PAGE', ttl: const Duration(hours: 1));
    await InterestDao.replaceSource(db.db, InterestSeed.sourceYouTube, <InterestSeed>[
      InterestSeed(
        source: InterestSeed.sourceYouTube,
        kind: InterestKind.channel,
        key: 'UCyt',
        title: 'From YouTube',
        weight: 5,
        signals: 9,
        createdAt: DateTime.now(),
      ),
    ]);
  }

  Future<Uint8List> export(AppDatabase db, [ZentroCodeOptions options = const ZentroCodeOptions(history: true)]) async =>
      ZentroCodeService.seal(await ZentroCodeService(db).collect(options), password);

  Future<void> import(AppDatabase db, Uint8List file, [ZentroCodeMode mode = ZentroCodeMode.merge]) async =>
      ZentroCodeService(db).apply(
        await ZentroCodeService.open(file, password),
        mode: mode,
        cancel: ImportCancelToken(),
      );

  Future<InterestProfile> interests(AppDatabase db) async => computeInterestProfile(
    history: await db.videos.history(),
    likes: await db.library.likedWithTimes(),
    seeds: await db.interests.seeds(),
    now: DateTime.now(),
  );

  test('moves a whole profile to another device', () async {
    await fill(a);
    await import(b, await export(a));

    final Channel channel = (await b.library.subscriptions()).single;
    expect((channel.id, channel.title, channel.avatarUrl), ('UCone', 'One', 'https://yt3.ggpht.com/a'));
    expect((await b.library.likedVideos()).single.title, 'Title liked');
    expect((await b.library.favorites()).single.id, 'fav');
    final LocalPlaylist list = (await b.library.playlists()).firstWhere((LocalPlaylist p) => !p.isSystem);
    expect(list.name, 'Список ✓');
    expect((await b.library.playlistItems(list.id)).map((Video v) => v.id), <String>['p2', 'p1']);
    expect(await b.library.isInPlaylist('system_watch_later', 'later'), isTrue);
    final HistoryEntry seen = (await b.videos.history()).single;
    expect((seen.video.id, seen.position, seen.video.categoryId), ('seen', const Duration(seconds: 230), 'music'));
    expect(await b.library.searchHistory(), <String>['лекции']);
    expect((await b.library.blockedCategories()).single, (id: 'news', title: 'News'));
    expect(await b.library.dismissedVideoIds(), <String>{'bad'});
    final AppSettings settings = await SettingsRepository(b.settings).load();
    expect((settings.theme, settings.languageCode), (ThemePreference.light, 'ru'));

    final InterestProfile before = await interests(a);
    final InterestProfile after = await interests(b);
    expect(after.topChannels(), before.topChannels());
    expect(after.topCategories(), before.topCategories());
  });

  test('leaves out caches, secrets and descriptions, and shows nothing in clear', () async {
    await fill(a);
    final ZentroProfile profile = await ZentroCodeService(a).collect(const ZentroCodeOptions(history: true));
    final String json = profile.encode();
    for (final String secret in <String>['TOKEN', 'CACHED-PAGE', 'PRIVATE-DESCRIPTION']) {
      expect(json, isNot(contains(secret)));
    }
    final String raw = latin1.decode(await ZentroCodeService.seal(profile, password));
    expect(raw, startsWith('ZNTRCODE'));
    expect(raw, isNot(contains('liked')));
    expect(raw, isNot(contains('UCone')));
    expect(raw, isNot(contains(password)));
  });

  test('without history the interests still travel, the videos do not', () async {
    await fill(a);
    final ZentroProfile profile = await ZentroCodeService(a).collect(const ZentroCodeOptions());
    expect(profile.history, isNull);
    expect(profile.encode(), isNot(contains('Title seen')));
    await import(b, await ZentroCodeService.seal(profile, password));
    expect(await b.videos.historyCount(), 0);
    final InterestProfile after = await interests(b);
    expect(after.channelScores.keys, containsAll(<String>['UCseen', 'UCyt']));
    expect(after.topCategories(), <String>['music']);
  });

  test('merge keeps what is here, replace removes it, both can be repeated', () async {
    await fill(a);
    await b.library.subscribe(const Channel(id: 'UCmine', title: 'Mine'));
    await b.videos.recordWatchStart(video('mine'));
    final Uint8List file = await export(a, const ZentroCodeOptions());

    await import(b, file);
    await import(b, file);
    expect((await b.library.subscriptions()).map((Channel c) => c.id).toSet(), <String>{'UCone', 'UCmine'});
    expect((await b.library.playlists()), hasLength(2));

    await import(b, file, ZentroCodeMode.replace);
    expect((await b.library.subscriptions()).single.id, 'UCone');
    // The file has no history section, so the history here stays.
    expect((await b.videos.history()).single.video.id, 'mine');
    // The system playlist survives being replaced.
    expect((await b.library.playlists()).where((LocalPlaylist p) => p.isSystem), hasLength(1));
  });

  test('cancelling or failing half way changes nothing', () async {
    await fill(a);
    for (int i = 0; i < 1500; i++) {
      await a.videos.upsert(video('v$i'));
    }
    await a.db.execute("INSERT INTO likes SELECT id, 5 FROM videos WHERE id LIKE 'v%'");
    await b.library.subscribe(const Channel(id: 'UCmine', title: 'Mine'));
    final ZentroProfile profile = await ZentroCodeService.open(await export(a), password);
    final ImportCancelToken cancel = ImportCancelToken();
    await expectLater(
      ZentroCodeService(b).apply(
        profile,
        mode: ZentroCodeMode.replace,
        cancel: cancel,
        onProgress: (double f) => cancel.cancel(),
      ),
      throwsA(isA<ImportCancelled>()),
    );
    expect((await b.library.subscriptions()).single.id, 'UCmine');
    expect(await b.library.likeCount(), 0);
  });

  test('tells wrong password, damage, foreign and newer files apart', () async {
    final Uint8List file = await ZentroCodeContainer.seal('{}', password);
    expect(await ZentroCodeContainer.open(file, password), '{}');
    await expectLater(ZentroCodeContainer.open(file, 'another password'), failsWith(ZentroCodeError.wrongPassword));

    Uint8List changed(int at) => Uint8List.fromList(file)..[at] ^= 1;
    expect(() => ZentroCodeContainer.inspect(changed(file.length ~/ 2)), failsWith(ZentroCodeError.damaged));
    expect(
      () => ZentroCodeContainer.inspect(Uint8List.sublistView(file, 0, file.length - 10)),
      failsWith(ZentroCodeError.damaged),
    );
    expect(
      () => ZentroCodeContainer.inspect(Uint8List.sublistView(file, 0, 9)),
      failsWith(ZentroCodeError.damaged),
    );
    expect(() => ZentroCodeContainer.inspect(utf8.encode('{"app":"zentro"}')), failsWith(ZentroCodeError.notZentroCode));
    expect(() => ZentroCodeContainer.inspect(Uint8List(0)), failsWith(ZentroCodeError.notZentroCode));
    // Version 2 says "update", whatever the rest looks like.
    expect(
      () => ZentroCodeContainer.inspect(Uint8List.fromList(file)..[9] = 2),
      failsWith(ZentroCodeError.tooNew),
    );
  });

  test('tampering with a recomputed checksum is still caught', () async {
    final Uint8List file = await ZentroCodeContainer.seal('{"a":1}', password);
    final Uint8List body = withChecksum(Uint8List.fromList(file)..[file.length - 60] ^= 1);
    await expectLater(ZentroCodeContainer.open(body, password), failsWith(ZentroCodeError.wrongPassword));

    Uint8List header(String from, String to) {
      final String text = latin1.decode(file).replaceFirst(from, to);
      return withChecksum(Uint8List.fromList(latin1.encode(text)));
    }

    // Authenticated: changing a parameter breaks the seal.
    await expectLater(
      ZentroCodeContainer.open(header('"t":3', '"t":2'), password),
      failsWith(ZentroCodeError.wrongPassword),
    );
    // Absurd cost is refused before any work is done.
    expect(() => ZentroCodeContainer.inspect(header('"m":65536', '"m":99999999')), failsWith(ZentroCodeError.damaged));
  });

  test('random damage never gets past the container', () {
    return ZentroCodeContainer.seal('{"x":"${'y' * 300}"}', password).then((Uint8List file) {
      final Random random = Random(7);
      for (int i = 0; i < 400; i++) {
        final Uint8List broken = Uint8List.fromList(file)..[random.nextInt(file.length)] ^= 1 + random.nextInt(255);
        expect(() => ZentroCodeContainer.inspect(broken), throwsA(isA<ZentroCodeException>()));
      }
    });
  });

  test('the same profile never produces the same file', () async {
    final Uint8List one = await ZentroCodeContainer.seal('{}', password);
    final Uint8List two = await ZentroCodeContainer.seal('{}', password);
    expect(one, isNot(two));
    expect(() => ZentroCodeContainer.seal('{}', 'short'), throwsArgumentError);
    expect(ZentroCodeContainer.generatePassword(), matches(RegExp(r'^([A-Z2-9]{4}-){4}[A-Z2-9]{4}$')));
  });

  test('rejects malformed content as a whole', () {
    final Map<String, Object?> base = <String, Object?>{
      'app': 'zentro',
      'kind': 'profile',
      'schema': 1,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    };
    ZentroProfile read(Map<String, Object?> extra) =>
        ZentroProfile.decode(jsonEncode(<String, Object?>{...base, ...extra}));
    expect(read(<String, Object?>{}).history, isNull);
    for (final Map<String, Object?> bad in <Map<String, Object?>>[
      <String, Object?>{'app': 'other'},
      <String, Object?>{'schema': 0},
      <String, Object?>{'likes': 'text'},
      <String, Object?>{'likes': <Object?>[<Object?>['id']]},
      <String, Object?>{'likes': <Object?>[<Object?>["a'; DROP TABLE likes", 1]]},
      <String, Object?>{'likes': <Object?>[<Object?>['id', -5]]},
      <String, Object?>{'history': <Object?>[<Object?>['id', 99999999999999, 1, 0, 0]]},
      <String, Object?>{'interests': <String, Object?>{'seeds': <Object?>[<String, Object?>{'kind': 'x'}]}},
    ]) {
      expect(() => read(bad), failsWith(ZentroCodeError.invalidContent), reason: '$bad');
    }
    expect(() => read(<String, Object?>{'schema': 2}), failsWith(ZentroCodeError.tooNew));

    // Unknown settings and foreign picture addresses are dropped, not trusted.
    final ZentroProfile cleaned = read(<String, Object?>{
      'settings': <String, Object?>{'ui.theme': 'dark', 'catalog.language': 'xx', 'evil': '1'},
      'videos': <Object?>[
        <String, Object?>{'id': 'a', 'thumbnail': 'https://tracker.example/x.jpg'},
      ],
    });
    expect(cleaned.settings, <String, String>{'ui.theme': 'dark'});
    expect(cleaned.videos['a']!.thumbnail, 'https://i.ytimg.com/vi/a/hqdefault.jpg');
  });
}

/// Opens every database separately in memory.
class _SeparateFactory implements DatabaseFactory {
  _SeparateFactory(this._inner);

  final DatabaseFactory _inner;

  @override
  Future<Database> openDatabase(String path, {OpenDatabaseOptions? options}) => _inner.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: options!.version,
      onConfigure: options.onConfigure,
      onCreate: options.onCreate,
      onUpgrade: options.onUpgrade,
      singleInstance: false,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
