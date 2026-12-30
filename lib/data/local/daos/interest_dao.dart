import 'package:sqflite/sqflite.dart';

import '../../recommendations/interest_profile.dart';

/// Stores interests brought in from outside this device's own watching.
class InterestDao {
  InterestDao(this._db);

  final Database _db;

  static const String table = 'interest_seeds';

  Future<List<InterestSeed>> seeds() async {
    final List<Map<String, Object?>> rows = await _db.query(table, orderBy: 'weight DESC');
    return rows.map(InterestSeed.fromDb).toList(growable: false);
  }

  /// Replaces everything that came from [source], so importing the same
  /// archive twice never doubles its influence.
  static Future<void> replaceSource(
    DatabaseExecutor executor,
    String source,
    Iterable<InterestSeed> seeds,
  ) async {
    await executor.delete(table, where: 'source = ?', whereArgs: <Object?>[source]);
    final Batch batch = executor.batch();
    for (final InterestSeed seed in seeds) {
      batch.insert(table, seed.toDb(), conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  /// Adds [change] to the answer about a topic or channel in the overview and
  /// returns what it was. Three steps either way are as far as it goes.
  Future<double> answer(InterestKind kind, String key, String title, double change) => _db.transaction((Transaction txn) async {
    final List<Map<String, Object?>> rows = await txn.query(
      table,
      columns: <String>['weight'],
      where: 'source = ? AND kind = ? AND key = ?',
      whereArgs: <Object?>[InterestSeed.sourceOverview, kind.name, key],
    );
    final double before = rows.isEmpty ? 0 : (rows.first['weight']! as num).toDouble();
    await _set(txn, kind, key, title, (before + change).clamp(-3, 3).toDouble());
    return before;
  });

  Future<void> setAnswer(InterestKind kind, String key, String title, double weight) => _set(_db, kind, key, title, weight);

  static Future<void> _set(DatabaseExecutor db, InterestKind kind, String key, String title, double weight) async {
    if (weight == 0) {
      await db.delete(
        table,
        where: 'source = ? AND kind = ? AND key = ?',
        whereArgs: <Object?>[InterestSeed.sourceOverview, kind.name, key],
      );
      return;
    }
    await db.insert(
      table,
      InterestSeed(
        source: InterestSeed.sourceOverview,
        kind: kind,
        key: key,
        title: title,
        weight: weight,
        signals: 1,
        createdAt: DateTime.now(),
      ).toDb(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// What was brought in. Answers given in the overview stay.
  Future<void> clear() async =>
      _db.delete(table, where: 'source <> ?', whereArgs: <Object?>[InterestSeed.sourceOverview]);

  Future<void> clearAnswers() async =>
      _db.delete(table, where: 'source = ?', whereArgs: <Object?>[InterestSeed.sourceOverview]);
}
