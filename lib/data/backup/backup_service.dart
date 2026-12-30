import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../core/failures.dart';
import '../local/app_database.dart';

/// Exports and restores the local library. The API key is deliberately absent:
/// it lives in platform secure storage and must never be written to a backup
/// file.
class BackupService {
  BackupService(this._database);

  final AppDatabase _database;

  static const int formatVersion = 1;

  /// Whether YouTube is connected. The sign-in itself stays on its device, so
  /// on another one this would promise a connection that is not there.
  static const String _deviceSetting = 'youtube.transfer';

  static const Map<String, List<String>> _tables = <String, List<String>>{
    'videos': <String>[
      'id',
      'title',
      'description',
      'channel_id',
      'channel_title',
      'published_at',
      'thumbnail_url',
      'duration_seconds',
      'view_count',
      'like_count',
      'category_id',
      'is_short',
      'updated_at',
    ],
    'channels': <String>[
      'id',
      'title',
      'description',
      'avatar_url',
      'banner_url',
      'subscriber_count',
      'video_count',
      'uploads_playlist_id',
      'updated_at',
    ],
    'history': <String>['video_id', 'position_ms', 'duration_ms', 'play_count', 'watched_at'],
    'favorites': <String>['video_id', 'added_at'],
    'likes': <String>['video_id', 'liked_at'],
    'blocked_categories': <String>['category_id', 'title', 'blocked_at'],
    'dismissed_videos': <String>['video_id', 'dismissed_at'],
    'subscriptions': <String>['channel_id', 'subscribed_at'],
    'playlists': <String>['id', 'name', 'description', 'is_system', 'created_at', 'updated_at'],
    'playlist_items': <String>['playlist_id', 'video_id', 'position', 'added_at'],
    'search_history': <String>['query', 'use_count', 'last_used_at'],
    'interest_seeds': <String>['source', 'kind', 'key', 'title', 'weight', 'signals', 'created_at'],
    'play_queue': <String>['video_id', 'position'],
    'channel_speeds': <String>['channel_id', 'rate', 'updated_at'],
  };

  Future<String> exportJson() async {
    final Map<String, Object?> payload = <String, Object?>{
      'app': 'zentro',
      'format': formatVersion,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
    };
    for (final MapEntry<String, List<String>> entry in _tables.entries) {
      payload[entry.key] = await _database.db.query(entry.key, columns: entry.value);
    }
    payload['settings'] = <String, String>{...await _database.settings.all()}..remove(_deviceSetting);
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<void> importJson(String source) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } catch (_) {
      throw const AppFailure(
        FailureKind.validation,
        'The file is not valid JSON.',
        messageKey: 'backupErrNot',
      );
    }
    if (decoded is! Map) {
      throw const AppFailure(
        FailureKind.validation,
        'The file is not a Zentro backup.',
        messageKey: 'backupErrNot',
      );
    }
    final Map<String, dynamic> json = decoded.cast<String, dynamic>();
    if (json['app'] != 'zentro') {
      throw const AppFailure(
        FailureKind.validation,
        'The file is not a Zentro backup.',
        messageKey: 'backupErrNot',
      );
    }
    final int format = (json['format'] as num?)?.toInt() ?? 0;
    if (format > formatVersion) {
      throw AppFailure(
        FailureKind.validation,
        'The backup was made by a newer Zentro.',
        messageKey: 'backupErrNew',
        detail: 'format=$format',
      );
    }
    if (format < 1) {
      throw const AppFailure(
        FailureKind.validation,
        'The backup format is not supported.',
        messageKey: 'backupErrInvalid',
      );
    }

    final Map<String, List<Map<String, Object?>>> rows = <String, List<Map<String, Object?>>>{};
    for (final MapEntry<String, List<String>> entry in _tables.entries) {
      final Object? raw = json[entry.key];
      if (raw == null) {
        rows[entry.key] = const <Map<String, Object?>>[];
        continue;
      }
      if (raw is! List) {
        throw AppFailure(
          FailureKind.validation,
          'The backup has no valid ${entry.key} data.',
          messageKey: 'backupErrInvalid',
        );
      }
      final List<Map<String, Object?>> clean = <Map<String, Object?>>[];
      for (final dynamic item in raw) {
        if (item is! Map) continue;
        final Map<String, dynamic> map = item.cast<String, dynamic>();
        clean.add(<String, Object?>{
          for (final String column in entry.value)
            column: map[column] ?? (column == 'play_count' ? 1 : null),
        });
      }
      rows[entry.key] = clean;
    }

    final Map<String, String> settings = <String, String>{};
    final Object? rawSettings = json['settings'];
    if (rawSettings is Map) {
      rawSettings.forEach((dynamic key, dynamic value) {
        if (key is String && value is String) settings[key] = value;
      });
    }
    settings.remove(_deviceSetting);

    try {
      await _replaceEverything(rows, settings);
    } on DatabaseException catch (error) {
      // A row that breaks the schema. The transaction has rolled back.
      throw AppFailure(
        FailureKind.validation,
        'The backup contains invalid data.',
        messageKey: 'backupErrInvalid',
        detail: '$error',
      );
    }
  }

  Future<void> _replaceEverything(
    Map<String, List<Map<String, Object?>>> rows,
    Map<String, String> settings,
  ) {
    return _database.db.transaction((Transaction txn) async {
      // Children first to satisfy foreign keys. Downloads are deliberately
      // not backed up: their files live in this device's private storage.
      for (final String table in <String>[
        'play_queue',
        'playlist_items',
        'history',
        'likes',
        'blocked_categories',
        'dismissed_videos',
        'favorites',
        'subscriptions',
        'search_history',
        'playlists',
        'videos',
        'channels',
        'interest_seeds',
        'channel_speeds',
      ]) {
        await txn.delete(table);
      }
      for (final String table in <String>[
        'videos',
        'channels',
        'playlists',
        'history',
        'favorites',
        'likes',
        'blocked_categories',
        'dismissed_videos',
        'subscriptions',
        'play_queue',
        'playlist_items',
        'search_history',
        'interest_seeds',
        'channel_speeds',
      ]) {
        final Batch batch = txn.batch();
        for (final Map<String, Object?> row in rows[table] ?? const <Map<String, Object?>>[]) {
          final Object? firstValue = row.values.isEmpty ? null : row.values.first;
          if (firstValue is String && firstValue.isEmpty) continue;
          batch.insert(table, row, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        await batch.commit(noResult: true);
      }
      await txn.delete('settings', where: 'key <> ?', whereArgs: <Object?>[_deviceSetting]);
      final Batch settingsBatch = txn.batch();
      for (final MapEntry<String, String> entry in settings.entries) {
        settingsBatch.insert(
          'settings',
          <String, Object?>{'key': entry.key, 'value': entry.value},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await settingsBatch.commit(noResult: true);
    });
  }

  static String suggestedFileName() {
    final DateTime now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    return 'zentro-backup-${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}.json';
  }
}
