import 'package:sqflite/sqflite.dart';

/// A tiny expiring key/value cache for API metadata. Payloads are JSON so the
/// cache stays provider-agnostic and can be inspected or purged safely.
class CacheDao {
  CacheDao(this._db);

  final Database _db;

  static const String _table = 'api_cache';

  Future<String?> read(String key, {DateTime? now}) async {
    if (key.isEmpty) return null;
    final List<Map<String, Object?>> rows = await _db.query(
      _table,
      columns: <String>['payload', 'expires_at'],
      where: 'cache_key = ?',
      whereArgs: <Object?>[key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final int expiresAt = (rows.first['expires_at'] as int?) ?? 0;
    final int current = (now ?? DateTime.now()).millisecondsSinceEpoch;
    if (current >= expiresAt) {
      await delete(key);
      return null;
    }
    return rows.first['payload'] as String?;
  }

  Future<void> write(
    String key,
    String payload, {
    required Duration ttl,
    DateTime? now,
  }) async {
    if (key.isEmpty) return;
    final int current = (now ?? DateTime.now()).millisecondsSinceEpoch;
    await _db.insert(
      _table,
      <String, Object?>{
        'cache_key': key,
        'payload': payload,
        'created_at': current,
        'expires_at': current + ttl.inMilliseconds,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> delete(String key) async {
    await _db.delete(_table, where: 'cache_key = ?', whereArgs: <Object?>[key]);
  }

  Future<void> clear() async {
    await _db.delete(_table);
  }

  Future<int> purgeExpired({DateTime? now}) async {
    final int current = (now ?? DateTime.now()).millisecondsSinceEpoch;
    return _db.delete(_table, where: 'expires_at <= ?', whereArgs: <Object?>[current]);
  }

  Future<int> entryCount() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery('SELECT COUNT(*) AS c FROM $_table');
    return Sqflite.firstIntValue(rows) ?? 0;
  }
}
