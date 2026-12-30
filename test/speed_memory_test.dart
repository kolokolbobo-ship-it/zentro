import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zentro/data/backup/backup_service.dart';
import 'package:zentro/data/local/app_database.dart';
import 'package:zentro/data/repositories/settings_repository.dart';
import 'package:zentro/data/settings/app_settings.dart';
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/playback/player_controller.dart';
import 'package:zentro/playback/speed_memory.dart';

import 'support/scripted_player.dart';

Video _video(String id, String channel) => Video(id: id, title: id, channelId: channel, channelTitle: channel);

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late ScriptedPlayer player;
  late SpeedMemory memory;
  double usual = 1;

  SpeedMemory remember() => SpeedMemory(
    player: player,
    speeds: database.speeds,
    channelOf: (String id) async => (await database.videos.get(id))?.channelId,
    defaultSpeed: () => usual,
  );

  Future<void> rest() => Future<void>.delayed(const Duration(milliseconds: 60));

  setUp(() async {
    usual = 1;
    database = await AppDatabase.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi);
    player = ScriptedPlayer();
    memory = remember();
    for (final Video v in <Video>[_video('a1', 'A'), _video('a2', 'A'), _video('b1', 'B')]) {
      await database.videos.upsert(v);
    }
  });

  tearDown(() async {
    memory.dispose();
    await database.close();
  });

  test('a channel keeps its speed, others use the usual one, also after a restart', () async {
    player.open('a1');
    await rest();
    expect(memory.isRemembered, isFalse);
    await memory.choose(1.35);
    expect(memory.isRemembered, isTrue);

    player.open('b1');
    await rest();
    expect((player.rate, memory.isRemembered), (1, false));

    memory.dispose();
    player = ScriptedPlayer();
    memory = remember();
    player.open('a2');
    await rest();
    expect((player.rate, memory.isRemembered), (1.35, true));
  });

  test('reset goes back to the speed from settings and forgets the channel', () async {
    usual = 1.25;
    player.open('a1');
    await memory.choose(2);
    await rest();
    await memory.forget();
    expect((player.rate, memory.isRemembered), (1.25, false));
    expect(await database.speeds.of('A'), isNull);
  });

  test('a new usual speed reaches only channels without their own', () async {
    player.open('b1');
    await rest();
    usual = 1.5;
    memory.defaultChanged();
    expect(player.rate, 1.5);
    await memory.choose(0.75);
    usual = 2;
    memory.defaultChanged();
    expect(player.rate, 0.75);
  });

  test('a speed chosen before the channel is known is kept once it is', () async {
    player.open('unknown');
    await rest();
    await memory.choose(1.75);
    expect(memory.isRemembered, isFalse);
    memory.learn(_video('unknown', 'C'));
    await rest();
    expect(memory.isRemembered, isTrue);
    expect(await database.speeds.of('C'), 1.75);
  });

  test('a broadcast changes nothing', () async {
    player.open('a1', live: true);
    await rest();
    await memory.choose(2);
    expect(await database.speeds.of('A'), isNull);
    expect(effectiveRate(2, live: true, boosted: true), 1);
  });

  test('a finger on the picture means 2x and never slows down', () {
    expect(effectiveRate(1, live: false, boosted: true), 2);
    expect(effectiveRate(1.5, live: false, boosted: false), 1.5);
    expect(effectiveRate(2.5, live: false, boosted: true), 2.5);
  });

  test('speeds are in the backup, and a backup of 1.5.0 without them opens', () async {
    await database.speeds.remember('A', 1.5);
    final BackupService backup = BackupService(database);
    final String now = await backup.exportJson();
    await database.speeds.forget('A');
    await backup.importJson(now);
    expect(await database.speeds.of('A'), 1.5);

    final Map<String, dynamic> old = jsonDecode(now) as Map<String, dynamic>..remove('channel_speeds');
    await backup.importJson(jsonEncode(old));
    expect(await database.speeds.of('A'), isNull);
    expect((await database.videos.get('a1'))?.channelId, 'A');
  });

  test('the usual speed is saved, and nonsense is ignored', () async {
    final SettingsRepository settings = SettingsRepository(database.settings);
    expect((await settings.load()).defaultSpeed, 1);
    await settings.save(const AppSettings(defaultSpeed: 1.25));
    expect((await settings.load()).defaultSpeed, 1.25);
    for (final String bad in <String>['NaN', '-1', 'fast', '99']) {
      await database.settings.set(SettingsRepository.speedKey, bad);
      expect((await settings.load()).defaultSpeed, 1, reason: bad);
    }
  });

}
