import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'app_folder.dart';
import 'daos/cache_dao.dart';
import 'daos/channel_dao.dart';
import 'daos/download_dao.dart';
import 'daos/interest_dao.dart';
import 'daos/library_dao.dart';
import 'daos/queue_dao.dart';
import 'daos/settings_dao.dart';
import 'daos/speed_dao.dart';
import 'daos/video_dao.dart';

/// Owns the SQLite connection and schema migrations.
///
/// Zentro stores everything locally: history, favorites, subscriptions,
/// playlists, search history, cached metadata, settings and quota estimates.
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;

  late final VideoDao videos = VideoDao(db);
  late final ChannelDao channels = ChannelDao(db);
  late final LibraryDao library = LibraryDao(db, channels, videos);
  late final CacheDao cache = CacheDao(db);
  late final SettingsDao settings = SettingsDao(db);
  late final DownloadDao downloads = DownloadDao(db);
  late final InterestDao interests = InterestDao(db);

  late final SpeedDao speeds = SpeedDao(db);
  late final QueueDao queue = QueueDao(db, videos);

  static const int schemaVersion = 7;
  static const String fileName = 'zentro.db';

  static bool _ffiInitialized = false;

  static Future<AppDatabase> open({String? path, DatabaseFactory? factory}) async {
    if (factory == null) {
      if (Platform.isWindows || Platform.isLinux) {
        if (!_ffiInitialized) {
          sqfliteFfiInit();
          _ffiInitialized = true;
        }
        databaseFactory = databaseFactoryFfi;
      }
      factory = databaseFactory;
    }

    final String dbPath = path ?? await _defaultPath();
    final Database database = await factory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (Database db) async {
          await db.execute('PRAGMA foreign_keys = ON');
          await db.execute('PRAGMA busy_timeout = 5000');
        },
        onCreate: _createSchema,
        onUpgrade: _upgradeSchema,
      ),
    );
    return AppDatabase._(database);
  }

  static Future<String> _defaultPath() async {
    final Directory support = await appDataFolder();
    final Directory dir = Directory(p.join(support.path, 'Zentro'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return p.join(dir.path, fileName);
  }

  static Future<void> _createSchema(Database db, int version) async {
    final Batch batch = db.batch();
    batch.execute('''
      CREATE TABLE videos (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        channel_id TEXT NOT NULL DEFAULT '',
        channel_title TEXT NOT NULL DEFAULT '',
        published_at TEXT,
        thumbnail_url TEXT NOT NULL DEFAULT '',
        duration_seconds INTEGER NOT NULL DEFAULT 0,
        view_count INTEGER,
        like_count INTEGER,
        category_id TEXT,
        is_short INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      )
    ''');
    batch.execute('CREATE INDEX idx_videos_channel ON videos(channel_id)');
    batch.execute('CREATE INDEX idx_videos_updated ON videos(updated_at)');

    batch.execute('''
      CREATE TABLE channels (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL DEFAULT '',
        description TEXT NOT NULL DEFAULT '',
        avatar_url TEXT NOT NULL DEFAULT '',
        banner_url TEXT NOT NULL DEFAULT '',
        subscriber_count INTEGER,
        video_count INTEGER,
        uploads_playlist_id TEXT,
        updated_at INTEGER NOT NULL
      )
    ''');

    batch.execute('''
      CREATE TABLE history (
        video_id TEXT PRIMARY KEY REFERENCES videos(id) ON DELETE CASCADE,
        position_ms INTEGER NOT NULL DEFAULT 0,
        duration_ms INTEGER NOT NULL DEFAULT 0,
        play_count INTEGER NOT NULL DEFAULT 1,
        watched_at INTEGER NOT NULL
      )
    ''');
    batch.execute('CREATE INDEX idx_history_watched ON history(watched_at DESC)');

    batch.execute('''
      CREATE TABLE favorites (
        video_id TEXT PRIMARY KEY REFERENCES videos(id) ON DELETE CASCADE,
        added_at INTEGER NOT NULL
      )
    ''');
    batch.execute('CREATE INDEX idx_favorites_added ON favorites(added_at DESC)');

    batch.execute('''
      CREATE TABLE subscriptions (
        channel_id TEXT PRIMARY KEY REFERENCES channels(id) ON DELETE CASCADE,
        subscribed_at INTEGER NOT NULL
      )
    ''');

    batch.execute('''
      CREATE TABLE playlists (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        is_system INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');

    batch.execute('''
      CREATE TABLE playlist_items (
        playlist_id TEXT NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
        video_id TEXT NOT NULL REFERENCES videos(id) ON DELETE CASCADE,
        position INTEGER NOT NULL DEFAULT 0,
        added_at INTEGER NOT NULL,
        PRIMARY KEY (playlist_id, video_id)
      )
    ''');
    batch.execute('CREATE INDEX idx_playlist_items_position ON playlist_items(playlist_id, position)');

    batch.execute('''
      CREATE TABLE search_history (
        query TEXT PRIMARY KEY COLLATE NOCASE,
        use_count INTEGER NOT NULL DEFAULT 1,
        last_used_at INTEGER NOT NULL
      )
    ''');

    batch.execute('''
      CREATE TABLE api_cache (
        cache_key TEXT PRIMARY KEY,
        payload TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        expires_at INTEGER NOT NULL
      )
    ''');
    batch.execute('CREATE INDEX idx_api_cache_expiry ON api_cache(expires_at)');

    batch.execute('''
      CREATE TABLE quota_usage (
        day TEXT PRIMARY KEY,
        units INTEGER NOT NULL DEFAULT 0,
        requests INTEGER NOT NULL DEFAULT 0
      )
    ''');

    batch.execute('''
      CREATE TABLE settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');

    for (final String sql in _v2TableSql) {
      batch.execute(sql);
    }
    batch.execute(_interestSeedsSql);
    batch.execute(_notesSql);
    for (final String sql in _v7TableSql) {
      batch.execute(sql);
    }

    final int now = DateTime.now().millisecondsSinceEpoch;
    batch.insert('playlists', <String, Object?>{
      'id': 'system_watch_later',
      'name': 'Watch later',
      'description': 'Videos saved for later.',
      'is_system': 1,
      'created_at': now,
      'updated_at': now,
    });

    await batch.commit(noResult: true);
  }

  /// Tables added in schema v2: local likes, recommendation controls and
  /// offline downloads metadata. Download *files* live in the app-private
  /// downloads directory; this table only tracks their state.
  static const List<String> _v2TableSql = <String>[
    '''
      CREATE TABLE IF NOT EXISTS likes (
        video_id TEXT PRIMARY KEY REFERENCES videos(id) ON DELETE CASCADE,
        liked_at INTEGER NOT NULL
      )
    ''',
    'CREATE INDEX IF NOT EXISTS idx_likes_at ON likes(liked_at DESC)',
    '''
      CREATE TABLE IF NOT EXISTS blocked_categories (
        category_id TEXT PRIMARY KEY,
        title TEXT NOT NULL DEFAULT '',
        blocked_at INTEGER NOT NULL
      )
    ''',
    '''
      CREATE TABLE IF NOT EXISTS dismissed_videos (
        video_id TEXT PRIMARY KEY,
        dismissed_at INTEGER NOT NULL
      )
    ''',
    '''
      CREATE TABLE IF NOT EXISTS downloads (
        id TEXT PRIMARY KEY,
        video_id TEXT NOT NULL,
        title TEXT NOT NULL DEFAULT '',
        channel_id TEXT NOT NULL DEFAULT '',
        channel_title TEXT NOT NULL DEFAULT '',
        thumbnail_url TEXT NOT NULL DEFAULT '',
        duration_seconds INTEGER NOT NULL DEFAULT 0,
        quality_label TEXT NOT NULL DEFAULT '',
        video_path TEXT NOT NULL DEFAULT '',
        audio_path TEXT,
        thumb_path TEXT,
        size_bytes INTEGER NOT NULL DEFAULT 0,
        received_bytes INTEGER NOT NULL DEFAULT 0,
        total_bytes INTEGER,
        status TEXT NOT NULL DEFAULT 'queued',
        error TEXT,
        created_at INTEGER NOT NULL,
        completed_at INTEGER
      )
    ''',
    'CREATE INDEX IF NOT EXISTS idx_downloads_created ON downloads(created_at DESC)',
    'CREATE INDEX IF NOT EXISTS idx_downloads_video ON downloads(video_id)',
  ];

  /// Added in schema v3: interests that did not come from watching inside
  /// Zentro on this device (a YouTube import). They are a
  /// starting point for recommendations and fade as local activity grows.
  static const String _interestSeedsSql = '''
      CREATE TABLE IF NOT EXISTS interest_seeds (
        source TEXT NOT NULL,
        kind TEXT NOT NULL,
        key TEXT NOT NULL,
        title TEXT NOT NULL DEFAULT '',
        weight REAL NOT NULL,
        signals INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        PRIMARY KEY (source, kind, key)
      )
    ''';

  /// Added in schema v4 for the accounts Zentro had then. What is left is the
  /// nickname and picture of the person, see `LocalProfiles`.
  static const String _notesSql = '''
      CREATE TABLE IF NOT EXISTS account_state (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''';

  /// Added in schema v7 for Zentro 1.8.0. A channel is kept here by its id
  /// alone: its speed must outlive the cached page of the channel.
  static const List<String> _v7TableSql = <String>[
    '''
      CREATE TABLE IF NOT EXISTS channel_speeds (
        channel_id TEXT PRIMARY KEY,
        rate REAL NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''',
    '''
      CREATE TABLE IF NOT EXISTS play_queue (
        video_id TEXT PRIMARY KEY REFERENCES videos(id) ON DELETE CASCADE,
        position INTEGER NOT NULL
      )
    ''',
  ];

  static Future<void> _upgradeSchema(Database db, int oldVersion, int newVersion) async {
    // Migrations are additive and ordered. New versions must add a block here
    // instead of editing the initial schema.
    for (int version = oldVersion + 1; version <= newVersion; version++) {
      switch (version) {
        case 2:
          await db.execute(
            'ALTER TABLE history ADD COLUMN play_count INTEGER NOT NULL DEFAULT 1',
          );
          for (final String sql in _v2TableSql) {
            await db.execute(sql);
          }
        case 3:
          await db.execute(_interestSeedsSql);
        case 4:
          await db.execute(_notesSql);
        case 5:
          // Libraries of other accounts; only version 1.3 itself filled them.
          break;
        case 6:
          // Accounts are gone. `stashed_rows` may still hold libraries, so
          // `LocalProfiles.retireAccounts` drops it once they are moved: a
          // failure there must not keep the app from opening.
          await db.execute('DROP TABLE IF EXISTS sync_state');
          await db.execute('DROP TABLE IF EXISTS youtube_items');
        case 7:
          for (final String sql in _v7TableSql) {
            await db.execute(sql);
          }
        case 1:
          break;
        default:
          throw StateError('Missing migration for Zentro schema v$version');
      }
    }
  }

  Future<void> close() => db.close();

  Future<int> fileSizeBytes() async {
    final String path = db.path;
    if (path == ':memory:') return 0;
    final File file = File(path);
    if (!await file.exists()) return 0;
    return file.length();
  }

  Future<void> clearApiCache() => cache.clear();
}
