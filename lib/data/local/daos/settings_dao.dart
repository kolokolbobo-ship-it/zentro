import 'package:sqflite/sqflite.dart';

/// Plain key/value settings. Values are stored as text and parsed by the
/// settings repository, which owns the typed contract.
class SettingsDao {
  SettingsDao(this._db);

  final Database _db;

  static const String _table = 'settings';

  Future<String?> get(String key) async {
    final List<Map<String, Object?>> rows = await _db.query(
      _table,
      columns: <String>['value'],
      where: 'key = ?',
      whereArgs: <Object?>[key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> set(String key, String value) async {
    await _db.insert(
      _table,
      <String, Object?>{'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> remove(String key) async {
    await _db.delete(_table, where: 'key = ?', whereArgs: <Object?>[key]);
  }

  Future<Map<String, String>> all() async {
    final List<Map<String, Object?>> rows = await _db.query(_table);
    return <String, String>{
      for (final Map<String, Object?> row in rows)
        row['key'] as String: (row['value'] as String?) ?? '',
    };
  }

  Future<void> replaceAll(Map<String, String> values) async {
    await _db.transaction((Transaction txn) async {
      await txn.delete(_table);
      final Batch batch = txn.batch();
      for (final MapEntry<String, String> entry in values.entries) {
        batch.insert(_table, <String, Object?>{'key': entry.key, 'value': entry.value});
      }
      await batch.commit(noResult: true);
    });
  }
}
