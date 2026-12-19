import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:intl/date_symbol_data_local.dart' show initializeDateFormatting;

import 'takeout_analysis.dart';
import 'takeout_models.dart';
import 'takeout_text.dart';

typedef TakeoutProgressSink = void Function(TakeoutProgress progress);

/// Reads a Google Takeout archive straight from the ZIP: nothing is unpacked
/// to disk, so there are no temporary copies of private history and no way
/// for a crafted archive to write outside the app.
///
/// Files are recognised by what is inside them. Google translates folder,
/// file and column names, and people re-zip the folder in all sorts of ways.
class TakeoutParser {
  TakeoutParser({this.onProgress, DateTime? now}) : _now = now ?? DateTime.now();

  final TakeoutProgressSink? onProgress;
  final DateTime _now;

  /// A text file larger than this cannot be held in memory on a phone.
  static const int maxEntryBytes = 400 * 1024 * 1024;

  final TakeoutData _data = TakeoutData();
  final Set<String> _seenRecords = <String>{};
  final Map<String, String> _playlistTitles = <String, String>{};
  int _filesDone = 0;
  int _filesTotal = 0;

  Future<TakeoutData> parseFile(String path) async {
    await initializeDateFormatting();
    onProgress?.call(const TakeoutProgress(TakeoutPhase.opening));
    final File file = File(path);
    final Uint8List head;
    try {
      final RandomAccessFile raf = await file.open();
      try {
        head = await raf.read(8);
      } finally {
        await raf.close();
      }
    } on FileSystemException catch (error) {
      throw TakeoutException(TakeoutError.unreadable, error.message);
    }
    if (head.isEmpty) throw const TakeoutException(TakeoutError.damaged, 'empty file');

    if (head.length >= 2 && head[0] == 0x50 && head[1] == 0x4B) {
      _readZip(path);
    } else if (head.length >= 2 && head[0] == 0x1F && head[1] == 0x8B) {
      throw const TakeoutException(TakeoutError.tgzArchive);
    } else if (_textExtension(path) != null && await file.length() <= maxEntryBytes) {
      // A single unpacked export file works too.
      _filesTotal = 1;
      try {
        _readText(_baseName(path), await file.readAsBytes());
      } on FormatException catch (error) {
        throw TakeoutException(TakeoutError.damaged, error.message);
      }
    } else {
      throw const TakeoutException(TakeoutError.unsupportedFormat);
    }
    return _finish();
  }

  static String? _textExtension(String name) {
    final String lower = name.toLowerCase();
    for (final String ext in <String>['json', 'csv', 'html']) {
      if (lower.endsWith('.$ext')) return ext;
    }
    return null;
  }

  void _readZip(String path) {
    final InputFileStream input = InputFileStream(path);
    try {
      final Archive archive;
      try {
        archive = ZipDecoder().decodeStream(input, verify: true, throwOnError: true);
      } catch (error) {
        throw TakeoutException(
          '$error'.toLowerCase().contains('password') ? TakeoutError.encrypted : TakeoutError.damaged,
          '$error',
        );
      }
      final List<ArchiveFile> text = archive.files
          .where((ArchiveFile f) => f.isFile && _textExtension(f.name) != null)
          .toList();
      // Skip everything else a full Takeout contains (Mail, Drive, …).
      List<ArchiveFile> files = text
          .where((ArchiveFile f) => f.name.toLowerCase().contains('youtube'))
          .toList();
      if (files.isEmpty) files = text;
      if (files.isEmpty) throw const TakeoutException(TakeoutError.noYouTubeData);
      _filesTotal = files.length;
      int encrypted = 0;
      for (final ArchiveFile file in files) {
        _report(TakeoutPhase.reading);
        if (file.size > maxEntryBytes) {
          _data.damagedFiles.add(_baseName(file.name));
        } else {
          try {
            final Uint8List? bytes = file.readBytes();
            if (bytes == null) throw const FormatException('no content');
            _readText(file.name, bytes);
          } catch (error) {
            // One broken file must not cost the user the rest of the archive.
            if ('$error'.toLowerCase().contains('password')) encrypted++;
            _data.damagedFiles.add(_baseName(file.name));
          }
        }
        file.clear();
        _filesDone++;
      }
      if (encrypted == files.length) throw const TakeoutException(TakeoutError.encrypted);
    } finally {
      input.closeSync();
    }
  }

  void _report(TakeoutPhase phase) => onProgress?.call(
    TakeoutProgress(phase, filesDone: _filesDone, filesTotal: _filesTotal, records: _data.records),
  );

  static String _baseName(String path) => path.split(RegExp(r'[\\/]')).last;

  void _readText(String name, Uint8List bytes) {
    final String text = decodeTakeoutText(bytes);
    switch (_textExtension(name)) {
      case 'json':
        _readJson(name, text);
      case 'csv':
        _readCsv(name, text);
      case _:
        _readHtml(text);
    }
  }

  // ---------------------------------------------------------------------------
  // JSON
  // ---------------------------------------------------------------------------

  void _readJson(String name, String text) {
    final Object? decoded = jsonDecode(text);
    if (decoded is! List) return;
    final List<Map<String, dynamic>> items = decoded
        .whereType<Map<dynamic, dynamic>>()
        .map((Map<dynamic, dynamic> m) => m.cast<String, dynamic>())
        .toList(growable: false);
    final TakeoutTitleCleaner cleaner = TakeoutTitleCleaner(
      items
          .where((Map<String, dynamic> m) => _videoId(m['titleUrl']) != null && _channelOf(m).id.isNotEmpty)
          .map((Map<String, dynamic> m) => '${m['title'] ?? ''}'),
    );
    final List<TakeoutPlaylistItem> legacyPlaylist = <TakeoutPlaylistItem>[];
    for (final Map<String, dynamic> item in items) {
      if (item.containsKey('snippet') || item.containsKey('contentDetails')) {
        _readLegacyItem(item, legacyPlaylist);
        continue;
      }
      if (!item.containsKey('title')) continue;
      _countRecord();
      if (_isAd(item)) {
        _data.adsSkipped++;
        continue;
      }
      final String url = item['titleUrl'] is String ? item['titleUrl'] as String : '';
      final DateTime? time = DateTime.tryParse('${item['time'] ?? ''}');
      final String? query = _searchQuery(url);
      if (query != null) {
        _addSearch(query, time);
        continue;
      }
      final String? id = _videoId(url);
      if (id == null) {
        // Removed videos keep a generic title and lose their link.
        if (url.isEmpty && '${item['header'] ?? ''}'.contains('YouTube')) _data.unavailableSkipped++;
        continue;
      }
      final ({String id, String title}) channel = _channelOf(item);
      _addWatch(
        id: id,
        title: cleaner.clean('${item['title']}'),
        channelId: channel.id,
        channelTitle: channel.title,
        time: time,
        isShort: url.contains('/shorts/'),
        isMusic: item['header'] == 'YouTube Music' || url.contains('music.youtube.com'),
      );
    }
    if (legacyPlaylist.isNotEmpty) _addPlaylist(_baseName(name), legacyPlaylist);
  }

  /// Exports from before 2021 used YouTube API objects for subscriptions and
  /// playlists.
  void _readLegacyItem(Map<String, dynamic> item, List<TakeoutPlaylistItem> playlist) {
    final Object? snippet = item['snippet'];
    final Object? details = item['contentDetails'];
    final Object? resource = snippet is Map ? snippet['resourceId'] : null;
    final Object? channelId = resource is Map ? resource['channelId'] : null;
    if (snippet is Map && channelId is String && _isChannelId(channelId)) {
      _countRecord();
      _addSubscription(channelId, '${snippet['title'] ?? ''}');
      return;
    }
    final Object? videoId = details is Map && details['videoId'] != null
        ? details['videoId']
        : (resource is Map ? resource['videoId'] : null);
    if (videoId is String && _isVideoId(videoId)) {
      _countRecord();
      playlist.add(
        TakeoutPlaylistItem(
          videoId,
          snippet is Map ? DateTime.tryParse('${snippet['publishedAt'] ?? ''}') : null,
        ),
      );
    }
  }

  static ({String id, String title}) _channelOf(Map<String, dynamic> item) {
    final Object? subtitles = item['subtitles'];
    final Object? first = subtitles is List && subtitles.isNotEmpty ? subtitles.first : null;
    if (first is! Map) return (id: '', title: '');
    return (id: _channelId(first['url']) ?? '', title: '${first['name'] ?? ''}'.trim());
  }

  static final RegExp _adText = RegExp(r'Google\s*(Ads|Реклам|Anzeigen|広告|광고)', caseSensitive: false);

  static bool _isAd(Map<String, dynamic> item) {
    final Object? details = item['details'];
    // "From Google Ads" is the only detail history records ever carry; the
    // sentence is translated but always names Google.
    return details is List && details.any((Object? d) => d is Map && '${d['name'] ?? ''}'.contains('Google'));
  }

  // ---------------------------------------------------------------------------
  // HTML (Takeout's default format for history)
  // ---------------------------------------------------------------------------

  static final RegExp _cell = RegExp(
    r'<div class="content-cell[^"]*mdl-typography--body-1"[^>]*>(.*?)</div>',
    dotAll: true,
  );
  static final RegExp _link = RegExp(r'<a[^>]*href="([^"]*)"[^>]*>(.*?)</a>', dotAll: true);
  static final RegExp _tags = RegExp(r'<[^>]+>');

  void _readHtml(String text) {
    if (!text.contains('content-cell')) return;
    String plain(String html) => unescapeHtml(html.replaceAll(_tags, '')).trim();
    for (final String block in text.split('<div class="outer-cell').skip(1)) {
      final RegExpMatch? cell = _cell.firstMatch(block);
      if (cell == null) continue;
      _countRecord();
      if (_adText.hasMatch(block)) {
        _data.adsSkipped++;
        continue;
      }
      final String body = cell.group(1)!;
      final List<RegExpMatch> links = _link.allMatches(body).toList(growable: false);
      if (links.isEmpty) {
        _data.unavailableSkipped++;
        continue;
      }
      final List<String> lines = body
          .split(RegExp(r'<br\s*/?>'))
          .map(plain)
          .where((String l) => l.isNotEmpty)
          .toList(growable: false);
      final DateTime? time = TakeoutDateParser.parse(lines.last);
      final String url = unescapeHtml(links.first.group(1)!);
      final String? query = _searchQuery(url);
      final String? id = _videoId(url);
      if (query != null) {
        _addSearch(query, time);
      } else if (id != null) {
        _addWatch(
          id: id,
          title: plain(links.first.group(2)!),
          channelId: links.length > 1 ? _channelId(unescapeHtml(links[1].group(1)!)) ?? '' : '',
          channelTitle: links.length > 1 ? plain(links[1].group(2)!) : '',
          time: time,
          isShort: url.contains('/shorts/'),
          isMusic: url.contains('music.youtube.com') || block.contains('>YouTube Music<'),
        );
      } else {
        continue;
      }
      _data.usedHtmlHistory = true;
    }
  }

  // ---------------------------------------------------------------------------
  // CSV
  // ---------------------------------------------------------------------------

  void _readCsv(String name, String text) {
    final List<TakeoutPlaylistItem> items = <TakeoutPlaylistItem>[];
    String listTitle = '';
    String listId = '';
    for (final List<String> row in parseTakeoutCsv(text)) {
      final String first = row.first;
      if (_isChannelId(first) && row.length >= 2) {
        _countRecord();
        _addSubscription(
          first,
          row.skip(1).lastWhere((String c) => c.isNotEmpty && !c.startsWith('http'), orElse: () => ''),
        );
      } else if (row.length >= 5 && _isPlaylistId(first)) {
        // Playlist metadata: one row per file in old exports, one shared
        // table in new ones. The title is the fifth column in both.
        listId = first;
        listTitle = row[4];
        if (listTitle.isNotEmpty) _playlistTitles[listTitle] = listId;
      } else if (_isVideoId(first) && row.length <= 3 && (row.length < 2 || _isDateOrEmpty(row[1]))) {
        _countRecord();
        items.add(TakeoutPlaylistItem(first, row.length < 2 ? null : _csvDate(row[1])));
      }
    }
    if (items.isNotEmpty) {
      _addPlaylist(listTitle.isNotEmpty ? listTitle : _baseName(name), items, youtubeId: listId);
    }
  }

  static bool _isDateOrEmpty(String value) => value.isEmpty || _csvDate(value) != null;

  static DateTime? _csvDate(String value) => DateTime.tryParse(value.replaceFirst(' UTC', 'Z'));

  // ---------------------------------------------------------------------------
  // Collecting
  // ---------------------------------------------------------------------------

  void _countRecord() {
    _data.records++;
    if (_data.records % 2000 == 0) _report(TakeoutPhase.reading);
  }

  /// The same event can be in both the YouTube folder and My Activity.
  bool _isRepeat(String key, DateTime? time) =>
      time != null && !_seenRecords.add('$key@${time.millisecondsSinceEpoch ~/ 1000}');

  DateTime? _sane(DateTime? time) {
    if (time == null || time.year < 2005 || time.isAfter(_now.add(const Duration(days: 2)))) return null;
    return time;
  }

  void _addWatch({
    required String id,
    required String title,
    required String channelId,
    required String channelTitle,
    required DateTime? time,
    required bool isShort,
    required bool isMusic,
  }) {
    _data.hasWatchHistory = true;
    final DateTime? at = _sane(time);
    if (_isRepeat(id, at)) return;
    if (at == null) _data.undated++;
    final TakeoutVideo video = _data.videos.putIfAbsent(id, () => TakeoutVideo(id: id));
    // Private videos show their own link where the title should be.
    if (video.title.isEmpty && !title.startsWith('http')) video.title = title;
    if (video.channelId.isEmpty) video.channelId = channelId;
    if (video.channelTitle.isEmpty) video.channelTitle = channelTitle;
    video.count++;
    if (at != null && (video.lastWatched == null || at.isAfter(video.lastWatched!))) video.lastWatched = at;
    video.isShort |= isShort || title.toLowerCase().contains('#shorts');
    // Auto-generated music channels are called "Artist - Topic".
    video.isMusic |= isMusic || channelTitle.endsWith(' - Topic');
  }

  void _addSearch(String query, DateTime? time) {
    _data.hasSearchHistory = true;
    final String clean = query.trim();
    if (clean.isEmpty || clean.length > 200) return;
    final DateTime? at = _sane(time);
    if (_isRepeat('q:$clean', at)) return;
    final TakeoutSearch search = _data.searches.putIfAbsent(clean.toLowerCase(), () => TakeoutSearch(clean));
    search.count++;
    if (at != null && (search.lastUsed == null || at.isAfter(search.lastUsed!))) search.lastUsed = at;
  }

  void _addSubscription(String id, String title) {
    _data.hasSubscriptions = true;
    _data.subscriptions[id] = title.isNotEmpty ? title : (_data.subscriptions[id] ?? '');
  }

  void _addPlaylist(String rawName, List<TakeoutPlaylistItem> items, {String youtubeId = ''}) {
    final Set<String> seen = <String>{};
    final String name = cleanPlaylistName(rawName);
    final String key = name.toLowerCase();
    _data.playlists.add(
      TakeoutPlaylist(
        name: name,
        youtubeId: youtubeId,
        role: _likedNames.contains(key)
            ? TakeoutPlaylistRole.liked
            : _watchLaterNames.contains(key)
            ? TakeoutPlaylistRole.watchLater
            : TakeoutPlaylistRole.regular,
        items: items.where((TakeoutPlaylistItem i) => seen.add(i.videoId)).toList(growable: false),
      ),
    );
  }

  /// `Road trip-videos.csv` → `Road trip`.
  static String cleanPlaylistName(String fileName) {
    return fileName
        .replaceFirst(RegExp(r'\.(csv|json)$', caseSensitive: false), '')
        .replaceFirst(
          RegExp(
            r'[-_]\s*(videos?|видео|відео|vidéos|vídeos|filmy|videolar|वीडियो|動画|동영상)(\(\d+\))?$',
            caseSensitive: false,
            unicode: true,
          ),
          '',
        )
        .trim();
  }

  static const Set<String> _likedNames = <String>{
    'likes', 'liked videos', 'liked', 'понравившиеся', 'понравившиеся видео', 'вподобані відео', 'вподобані',
    'mag ich', 'mag ich-videos', "vidéos j'aime", "j'aime", 'videos que me gustan', 'video piaciuti',
    'filmy, które mi się podobają', 'polubione', 'beğenilen videolar', 'beğendiklerim', 'vídeos que gostei',
    'पसंद किए गए वीडियो', '高く評価した動画', '좋아요 표시한 동영상',
  };
  static const Set<String> _watchLaterNames = <String>{
    'watch later', 'смотреть позже', 'посмотреть позже', 'переглянути пізніше', 'später ansehen',
    'à regarder plus tard', 'ver más tarde', 'guarda più tardi', 'do obejrzenia', 'daha sonra izle',
    'assistir mais tarde', 'ver mais tarde', 'बाद में देखें', '後で見る', '나중에 볼 동영상',
  };

  // ---------------------------------------------------------------------------
  // Identifiers
  // ---------------------------------------------------------------------------

  static final RegExp _videoIdShape = RegExp(r'^[A-Za-z0-9_-]{11}$');
  static final RegExp _channelIdShape = RegExp(r'^UC[A-Za-z0-9_-]{22}$');
  static final RegExp _playlistIdShape = RegExp(r'^(PL|LL|FL|WL|UU|OL|RD)[A-Za-z0-9_-]*$');

  static bool _isVideoId(String v) => _videoIdShape.hasMatch(v);
  static bool _isChannelId(String v) => _channelIdShape.hasMatch(v);
  static bool _isPlaylistId(String v) => v.length != 11 && _playlistIdShape.hasMatch(v);

  static Uri? _youtubeUri(Object? url) {
    if (url is! String || url.isEmpty) return null;
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return null;
    final String host = uri.host.toLowerCase();
    final bool ok = host == 'youtu.be' || host == 'youtube.com' || host.endsWith('.youtube.com');
    return ok ? uri : null;
  }

  static String? _videoId(Object? url) {
    final Uri? uri = _youtubeUri(url);
    if (uri == null) return null;
    final List<String> path = uri.pathSegments;
    String? id;
    if (uri.host == 'youtu.be') {
      id = path.firstOrNull;
    } else if (path.firstOrNull == 'watch') {
      id = uri.queryParameters['v'];
    } else if (path.length >= 2 && (path.first == 'shorts' || path.first == 'live')) {
      id = path[1];
    }
    return id != null && _isVideoId(id) ? id : null;
  }

  static String? _channelId(Object? url) {
    final List<String>? path = _youtubeUri(url)?.pathSegments;
    if (path == null || path.length < 2 || path.first != 'channel') return null;
    return _isChannelId(path[1]) ? path[1] : null;
  }

  static String? _searchQuery(Object? url) {
    final Uri? uri = _youtubeUri(url);
    if (uri == null || uri.pathSegments.firstOrNull != 'results') return null;
    try {
      return uri.queryParameters['search_query'] ?? uri.queryParameters['q'];
    } on Object {
      return null; // Broken percent-encoding.
    }
  }

  TakeoutData _finish() {
    // File names lose characters that are not allowed on disk, so prefer the
    // title from the playlist table when one clearly corresponds.
    String fold(String v) => v.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');
    final Map<String, String> byFolded = <String, String>{
      for (final String title in _playlistTitles.keys) fold(title): title,
    };
    for (final TakeoutPlaylist playlist in _data.playlists) {
      final String? title = byFolded[fold(playlist.name)];
      if (title == null) continue;
      playlist.name = title;
      if (playlist.youtubeId.isEmpty) playlist.youtubeId = _playlistTitles[title]!;
    }
    // The id settles it when the name is in a language not listed above.
    for (final TakeoutPlaylist playlist in _data.playlists) {
      if (playlist.youtubeId.startsWith('LL')) playlist.role = TakeoutPlaylistRole.liked;
      if (playlist.youtubeId.startsWith('WL')) playlist.role = TakeoutPlaylistRole.watchLater;
    }
    if (_data.isEmpty) {
      throw _data.damagedFiles.isEmpty
          ? const TakeoutException(TakeoutError.noYouTubeData)
          : TakeoutException(TakeoutError.damaged, _data.damagedFiles.join(', '));
    }
    _filesDone = _filesTotal;
    _report(TakeoutPhase.analyzing);
    _data.analysis = analyzeTakeout(_data, now: _now);
    return _data;
  }
}

/// "Watched <title>" is translated, and in some languages the verb comes
/// after the title. The wording that repeats across every record is the
/// wrapper, so it can be removed without knowing the language.
class TakeoutTitleCleaner {
  TakeoutTitleCleaner(Iterable<String> titles) {
    final List<String> sample = titles.toSet().take(400).toList(growable: false);
    if (sample.length < 6) return;
    // A known wording is certain. Guessing is only for other languages, since
    // a history of one series also has wording that repeats in every title.
    if (sample.every((String t) => _knownStart.hasMatch(t) || _knownEnd.hasMatch(t))) return;
    String prefix = sample.first;
    String suffix = sample.first;
    for (final String title in sample.skip(1)) {
      int i = 0;
      while (i < prefix.length && i < title.length && prefix[i] == title[i]) {
        i++;
      }
      prefix = prefix.substring(0, i);
      i = 0;
      while (i < suffix.length && i < title.length && suffix[suffix.length - 1 - i] == title[title.length - 1 - i]) {
        i++;
      }
      suffix = suffix.substring(suffix.length - i);
    }
    // Only whole words: the shared "T" of titles that all start with T is
    // part of the titles, not of the wrapper.
    final int cut = prefix.lastIndexOf(_boundary);
    _prefix = cut < 0 ? '' : prefix.substring(0, cut + 1);
    final int start = suffix.indexOf(_boundary);
    _suffix = start < 0 ? '' : suffix.substring(start);
  }

  static final RegExp _boundary = RegExp('[\\s\u00A0"«»„“”]');
  static final RegExp _quoted = RegExp('^["«„“]([^"«»„“”]+)["»“”]\$');
  String _prefix = '';
  String _suffix = '';

  /// The wording of the languages Zentro itself speaks.
  static final RegExp _knownStart = RegExp(
    '^(Watched|Viewed|Вы посмотрели видео|Просмотрено видео|Просмотрено|Смотрели|Переглянуто|'
    'Vous avez regardé|Has visto|Hai guardato|Obejrzano|Obejrzany film:|İzlendi:?|Você assistiu a|Assistiu a|Visualizou)[\\s\u00A0]+',
  );
  static final RegExp _knownEnd = RegExp(
    '[\\s\u00A0]+(angesehen|izlendi|adlı videoyu izlediniz|を視聴しました|을\\(를\\) 시청했습니다\\.?|को देखा)\$',
  );

  String clean(String title) {
    String out = title.trim();
    if (_prefix.isNotEmpty && out.length > _prefix.length && out.startsWith(_prefix)) {
      out = out.substring(_prefix.length);
    }
    if (_suffix.isNotEmpty && out.length > _suffix.length && out.endsWith(_suffix)) {
      out = out.substring(0, out.length - _suffix.length);
    }
    out = out.replaceFirst(_knownStart, '').replaceFirst(_knownEnd, '').trim();
    // Some languages put the title in quotes; they go with the wording.
    if (out != title.trim()) out = _quoted.firstMatch(out)?.group(1) ?? out;
    return out;
  }
}
