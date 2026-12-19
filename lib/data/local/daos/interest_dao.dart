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

  Future<void> clear() async => _db.delete(table);
}
