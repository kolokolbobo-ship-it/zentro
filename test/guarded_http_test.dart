import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zentro/core/guarded_http.dart';

void main() {
  test('addresses of private networks are told from those of the internet', () {
    for (final String ip in <String>[
      '0.0.0.0', '10.1.2.3', '127.0.0.1', '100.64.0.1', '169.254.169.254', '172.16.0.1', '172.31.255.255', '192.168.0.1', '224.0.0.1',
      '255.255.255.255', '::', '::1', 'fe80::1', 'fc00::1', 'fd12::1', 'ff02::1', '::ffff:127.0.0.1', '::ffff:192.168.1.1',
      '64:ff9b::7f00:1', '2002:7f00:1::', '2001:db8::1', //
    ]) {
      expect(isPublicAddress(InternetAddress(ip)), isFalse, reason: ip);
    }
    for (final String ip in <String>['8.8.8.8', '172.32.0.1', '192.169.0.1', '198.18.0.5', '2a00:1450:4001::1', '::ffff:8.8.8.8', '64:ff9b::808:808']) {
      expect(isPublicAddress(InternetAddress(ip)), isTrue, reason: ip);
    }
  });

  test('only names of Google itself are trusted', () {
    expect(isTrustedHost('rr1---sn-x.googlevideo.com'), isTrue);
    expect(isTrustedHost('youtube.com.evil.org'), isFalse);
    expect(isTrustedHost('notyoutube.com'), isFalse);
  });

  /// A server of this computer whose certificate the client accepts, so that
  /// only the guard can stop the request.
  test('a request into the own network never arrives', () async {
    final SecurityContext own = SecurityContext()
      ..useCertificateChain('test/support/localhost.pem')
      ..usePrivateKey('test/support/localhost.key');
    final HttpServer server = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, own);
    addTearDown(() => server.close(force: true));
    int asked = 0;
    server.listen((HttpRequest request) {
      asked++;
      request.response.close();
    });
    final SecurityContext trusting = SecurityContext()..setTrustedCertificates('test/support/localhost.pem');
    Future<int> get(HttpClient client, String url) async => (await (await client.getUrl(Uri.parse(url))).close()).statusCode;

    HttpOverrides.global = null;
    expect(await get(HttpClient(context: trusting), 'https://localhost:${server.port}/'), 200);
    expect(asked, 1);
    final HttpClient guarded = GuardedHttp().createHttpClient(trusting);
    await expectLater(get(guarded, 'https://localhost:${server.port}/'), throwsA(isA<SocketException>()));
    await expectLater(get(guarded, 'http://localhost:${server.port}/'), throwsA(isA<SocketException>()));
    expect(asked, 1);
  });
}
