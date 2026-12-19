import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Builds synthetic Takeout archives. Nothing here comes from a real account.
Uint8List takeoutZip(Map<String, Object> files, {String? password}) {
  final Archive archive = Archive();
  files.forEach((String name, Object content) {
    final List<int> bytes = content is String ? utf8.encode(content) : content as List<int>;
    archive.addFile(ArchiveFile.bytes(name, Uint8List.fromList(bytes)));
  });
  return ZipEncoder(password: password).encodeBytes(archive);
}

String tempFile(String name, List<int> bytes) {
  final Directory dir = Directory.systemTemp.createTempSync('zentro_takeout_test');
  final File file = File('${dir.path}/$name')..writeAsBytesSync(bytes);
  return file.path;
}

/// A valid 11-character video id.
String vid(int n) => 'vid${n.toString().padLeft(8, '0')}';

/// A valid channel id.
String chan(int n) => 'UC${n.toString().padLeft(22, '0')}';

Map<String, Object?> watchJson(
  int n, {
  required DateTime time,
  int channel = 1,
  String? title,
  String wrapper = 'Watched %',
  String channelName = 'Channel',
  String url = 'https://www.youtube.com/watch?v=',
}) => <String, Object?>{
  'header': 'YouTube',
  'title': wrapper.replaceFirst('%', title ?? 'Video number $n'),
  'titleUrl': '$url${vid(n)}',
  'subtitles': <Object?>[
    <String, Object?>{'name': '$channelName $channel', 'url': 'https://www.youtube.com/channel/${chan(channel)}'},
  ],
  'time': time.toUtc().toIso8601String(),
  'products': <String>['YouTube'],
};

Map<String, Object?> searchJson(String query, DateTime time) => <String, Object?>{
  'header': 'YouTube',
  'title': 'Searched for $query',
  'titleUrl': 'https://www.youtube.com/results?search_query=${Uri.encodeQueryComponent(query)}',
  'time': time.toUtc().toIso8601String(),
};

String htmlRecord(String body) =>
    '<div class="outer-cell mdl-cell mdl-cell--12-col mdl-shadow--2dp"><div class="mdl-grid">'
    '<div class="header-cell mdl-cell mdl-cell--12-col"><p class="mdl-typography--title">YouTube<br></p></div>'
    '<div class="content-cell mdl-cell mdl-cell--6-col mdl-typography--body-1">$body</div>'
    '<div class="content-cell mdl-cell mdl-cell--6-col mdl-typography--body-1 mdl-typography--text-right"></div>'
    '</div></div>';

String htmlPage(List<String> records) =>
    '<html><head><title>x</title><style>.content-cell{}</style></head><body><div class="mdl-grid">'
    '${records.join()}</div></body></html>';
