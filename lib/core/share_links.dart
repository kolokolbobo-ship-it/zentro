import 'peertube_ids.dart';

/// Zentro's own video links.
///
/// Canonical share URLs point at the official site's share page:
/// `<site>/share/<videoId>`. The site is static GitHub Pages (no backend);
/// the share page forwards the id into the app via the `zentro://` scheme
/// (or Android App Links / Windows protocol where registered) and falls
/// back to download options when the app is absent.
///
/// The site base is configurable (`--dart-define=ZENTRO_SHARE_BASE`)
/// because the GitHub Pages address depends on the account/repository that
/// hosts it. The default is the documented placeholder shape — override it
/// with the real Pages URL for release builds. Incoming links are parsed
/// tolerantly: site `/share/<id>`, legacy https `/watch?v=` and `/v/<id>`
/// on trusted hosts, and the `zentro://` scheme all resolve to a video id.
const String kZentroShareBase = String.fromEnvironment(
  'ZENTRO_SHARE_BASE',
  defaultValue: 'https://kolokolbobo-ship-it.github.io/zentro',
);

/// Permanent install page used by the in-app QR code (Settings → Share
/// Zentro). Override with `--dart-define=ZENTRO_DOWNLOAD_URL` to the real
/// site root once hosted.
const String kZentroDownloadUrl = String.fromEnvironment(
  'ZENTRO_DOWNLOAD_URL',
  defaultValue: 'https://kolokolbobo-ship-it.github.io/zentro/',
);

/// Canonical share link for [videoId]. Stable by construction: it embeds
/// only the video id, never an expiring stream URL.
/// A PeerTube video has a page of its own, open to everybody.
String zentroVideoLink(String videoId) => peerTubePage(videoId) ?? '$kZentroShareBase/share/$videoId';

final RegExp _id = RegExp(r'^@?[A-Za-z0-9_-]{1,128}$');

/// Whether [id] can be the id of a video, channel or playlist. Ids from links
/// become parts of addresses and folder names, so nothing else may get in.
bool isMediaId(String id) => _id.hasMatch(id);

/// Extracts a video id from an incoming Zentro link, or null if [uri] is not
/// a Zentro video link we understand. Web links are only accepted from the
/// configured share host (or the legacy zentro.com host), so a random
/// site's `/watch?v=` never hijacks playback.
String? zentroVideoIdFromUri(Uri uri) {
  final String? id = _videoIdIn(uri);
  return id != null && isMediaId(id) ? id : null;
}

String? _videoIdIn(Uri uri) {
  final String? fromQuery = uri.queryParameters['v'];
  final bool isWebScheme = uri.scheme == 'http' || uri.scheme == 'https';
  final String shareHost = Uri.parse(kZentroShareBase).host;
  final bool trustedHost = uri.host == shareHost || uri.host == 'zentro.com';
  if (isWebScheme && trustedHost) {
    final List<String> segments =
        uri.pathSegments.where((String s) => s.isNotEmpty).toList();
    // Site share route: /share/<id> (optionally under the repo prefix,
    // e.g. /zentro/share/<id> on a project Pages site).
    final int shareIndex = segments.indexOf('share');
    if (shareIndex >= 0 && shareIndex + 1 < segments.length) {
      return segments[shareIndex + 1];
    }
    if (uri.path == '/watch' && fromQuery != null && fromQuery.isNotEmpty) {
      return fromQuery;
    }
    if (uri.path.startsWith('/v/')) {
      final String id = uri.path.substring(3).split('/').first;
      if (id.isNotEmpty) return id;
    }
    return null;
  }
  if (uri.scheme == 'zentro') {
    // zentro://watch/<id> and zentro:///watch?v=<id> shapes.
    if (fromQuery != null && fromQuery.isNotEmpty) return fromQuery;
    final List<String> segments = uri.pathSegments.where((String s) => s.isNotEmpty).toList();
    if (segments.length >= 2 && segments.first == 'watch') return segments[1];
    if (uri.host == 'watch' && segments.isNotEmpty) return segments.first;
  }
  return null;
}
