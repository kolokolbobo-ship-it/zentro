import 'dart:convert';

/// Videos, channels and playlists of PeerTube carry their server in their id:
/// `pt-<video>-<host>`, `pc-<name@host>`, `pp-<playlist>-<host>`, the last part
/// in base64. `rust/zentro_engine/src/peertube.rs` makes them. No id of YouTube
/// looks like that: its videos have 11 signs, its lists and channels other
/// beginnings.
bool isPeerTubeId(String id) =>
    id.length > 11 && (id.startsWith('pt-') || id.startsWith('pc-') || id.startsWith('pp-'));

/// The page of a PeerTube video on its own server, or null.
String? peerTubePage(String id) {
  final List<String> parts = id.split('-');
  if (!isPeerTubeId(id) || parts.first != 'pt' || parts.length < 3) return null;
  try {
    // The host in base64 may hold a `-` itself.
    final String host = utf8.decode(base64Url.decode(base64Url.normalize(parts.skip(2).join('-'))));
    final Uri page = Uri.https(host, '/w/${parts[1]}');
    return page.host == host.toLowerCase() ? '$page' : null;
  } on FormatException {
    return null;
  }
}
