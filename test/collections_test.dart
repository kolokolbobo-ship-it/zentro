import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zentro/data/collections/topic_sorter.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/repositories/library_repository.dart';
import 'package:zentro/data/repositories/settings_repository.dart';
import 'package:zentro/data/youtube/models.dart';

Video _v(String id, String title, {String? topic, String cover = ''}) =>
    Video(id: id, title: title, channelId: 'c', channelTitle: 'C', categoryId: topic, thumbnailUrl: cover);

void main() {
  setUpAll(sqfliteFfiInit);

  group('the offer', () {
    String name(String id) => 'Topic $id';

    test('sorts by the catalog, then by words, and does not guess', () {
      final SortOffer offer = offerTopics(<Video>[
        _v('a', 'Whatever', topic: 'music'),
        _v('b', 'Official music video'),
        _v('b', 'Official music video'),
        _v('c', 'Minecraft gameplay'),
        _v('d', 'Evening walk'),
      ], names: name);
      expect(offer.proposals, hasLength(1), reason: 'one game is no collection');
      expect(offer.proposals.single.topicId, 'music');
      expect(<String>[for (final Video v in offer.proposals.single.videos) v.id], <String>['a', 'b']);
      expect(offer.unknown, 1);
    });

    test('adds only what is missing to a collection of that name', () {
      final List<Video> videos = <Video>[_v('a', '', topic: 'music'), _v('b', '', topic: 'music')];
      SortOffer offer(Set<String> there) => offerTopics(
        videos,
        names: name,
        existing: <String, (String, Set<String>)>{'topic music': ('mine', there)},
      );
      final TopicProposal more = offer(<String>{'a'}).proposals.single;
      expect(more.collectionId, 'mine');
      expect(more.videos.single.id, 'b');
      expect(offer(<String>{'a', 'b'}).proposals, isEmpty);
    });
  });

  group('the database', () {
    late AppDatabase db;
    late LibraryRepository library;

    setUp(() async {
      db = await AppDatabase.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi);
      library = LibraryRepository(
        library: db.library,
        videos: db.videos,
        interests: db.interests,
        settings: SettingsRepository(db.settings).load,
      );
    });
    tearDown(() => db.close());

    Future<List<String>> ids(String id) async => <String>[for (final Video v in await library.playlistItems(id)) v.id];

    test('a cover of the first four videos, in the order somebody chose', () async {
      final LocalPlaylist made = await library.createPlaylist(name: 'Mine');
      await db.library.addAllToPlaylist(made.id, <Video>[for (int i = 0; i < 6; i++) _v('v$i', '', cover: 'pic$i')]);
      await library.reorderPlaylist(made.id, <String>['v5', 'v0', 'v1', 'v2', 'v3', 'v4']);
      final LocalPlaylist read = (await library.playlists()).firstWhere((LocalPlaylist p) => p.id == made.id);
      expect(read.covers, <String>['pic5', 'pic0', 'pic1', 'pic2']);
      expect(read.itemCount, 6);
    });

    test('one video may be in several collections, likes stay, and it can be undone', () async {
      final Video a = _v('a', 'A');
      final Video b = _v('b', 'B');
      await library.toggleLike(a);
      final LocalPlaylist mine = await library.createPlaylist(name: 'Mine');
      await library.addToPlaylist(mine.id, a);

      final Future<void> Function() undo = await library.fillCollections(
        <({String? id, String name, List<Video> videos})>[
          (id: mine.id, name: 'Mine', videos: <Video>[a, b]),
          (id: null, name: 'New', videos: <Video>[a, b]),
        ],
      );
      final LocalPlaylist fresh = (await library.playlists()).firstWhere((LocalPlaylist p) => p.name == 'New');
      expect(await ids(mine.id), <String>['a', 'b']);
      expect(await ids(fresh.id), <String>['a', 'b']);
      expect(await library.isLiked('a'), isTrue);

      await undo();
      expect(await ids(mine.id), <String>['a'], reason: 'it was there before');
      expect((await library.playlists()).where((LocalPlaylist p) => p.name == 'New'), isEmpty);
      expect(await library.isLiked('a'), isTrue);
    });

    test('taking it back keeps a collection that has got something new', () async {
      final Future<void> Function() undo = await library.fillCollections(
        <({String? id, String name, List<Video> videos})>[(id: null, name: 'New', videos: <Video>[_v('a', 'A')])],
      );
      final LocalPlaylist fresh = (await library.playlists()).firstWhere((LocalPlaylist p) => p.name == 'New');
      await library.addToPlaylist(fresh.id, _v('later', 'Later'));
      await undo();
      expect(await ids(fresh.id), <String>['later']);
    });
  });
}
