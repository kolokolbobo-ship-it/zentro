import 'dart:io';

/// Keeps every request that the app itself makes out of the network of the
/// person who uses it. Addresses of pictures and videos come from servers that
/// anybody can run (PeerTube, Invidious, Piped); one of them could name the
/// router or a printer, or send there with a redirect. The Rust engine has the
/// same guard, `guard.rs`.
class GuardedHttp extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..connectionFactory = (Uri url, String? proxyHost, int? proxyPort) => _connect(url, proxyHost, proxyPort, context);

  static Future<ConnectionTask<Socket>> _connect(Uri url, String? proxyHost, int? proxyPort, SecurityContext? context) async {
    if (url.scheme != 'https') throw const SocketException('Only https is allowed');
    // Set by the person, and it is what connects then.
    if (proxyHost != null && proxyPort != null) return Socket.startConnect(proxyHost, proxyPort);
    final ConnectionTask<SecureSocket> task = await SecureSocket.startConnect(url.host, url.port, context: context);
    return ConnectionTask.fromSocket<Socket>(
      // Looked at after connecting, so that the name cannot lead somewhere else
      // in between. Nothing of the request is sent before.
      task.socket.then((SecureSocket socket) {
        if (isTrustedHost(url.host) || isPublicAddress(socket.remoteAddress)) return socket;
        socket.destroy();
        throw const SocketException('The address is inside a private network');
      }),
      task.cancel,
    );
  }
}

/// Hosts that a certificate proves to be Google's. A VPN or a filter on the
/// person's own network may answer for them with an address of its own.
bool isTrustedHost(String host) => const <String>[
  'youtube.com', 'googlevideo.com', 'googleapis.com', 'ytimg.com', 'ggpht.com', 'googleusercontent.com', //
].any((String t) => host == t || host.endsWith('.$t'));

/// Whether [address] is out in the internet, not in somebody's own network.
bool isPublicAddress(InternetAddress address) {
  final List<int> b = address.rawAddress;
  if (b.length == 4) return _isPublicV4(b);
  int word(int i) => b[i * 2] << 8 | b[i * 2 + 1];
  bool starts(List<int> words) => <int>[for (int i = 0; i < words.length; i++) i].every((int i) => word(i) == words[i]);
  // IPv4 written as IPv6, and the way networks without IPv4 reach it.
  if (starts(const <int>[0, 0, 0, 0, 0, 0xffff]) || starts(const <int>[0x64, 0xff9b, 0, 0, 0, 0])) return _isPublicV4(b.sublist(12));
  if (word(0) == 0x2002) return _isPublicV4(b.sublist(2, 6));
  return (word(0) & 0xe000) == 0x2000 && !(word(0) == 0x2001 && (word(1) == 0 || word(1) == 0xdb8));
}

bool _isPublicV4(List<int> ip) {
  final [int a, int b, int c, int _] = ip;
  // 198.18.0.0/15 stays allowed: VPN programs answer with it for every name.
  return !(a == 0 ||
      a == 10 ||
      a == 127 ||
      a >= 224 ||
      a == 100 && b >= 64 && b < 128 ||
      a == 169 && b == 254 ||
      a == 172 && b >= 16 && b < 32 ||
      a == 192 && b == 168 ||
      a == 192 && b == 0 && (c == 0 || c == 2) ||
      a == 192 && b == 88 && c == 99 ||
      a == 198 && b == 51 && c == 100 ||
      a == 203 && b == 0 && c == 113);
}
