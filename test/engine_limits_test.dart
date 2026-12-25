import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:zentro/playback/engine_limits.dart';

/// Opens real files with the libmpv of the Windows build. The samples come
/// from tool/make_engine_samples.ps1; without them there is nothing to open.
void main() {
  final File library = File('build/windows/x64/libmpv/libmpv-2.dll');
  final Directory samples = Directory('build/engine_samples');
  final String roots = File('assets/certs/roots.pem').absolute.path;
  final Object skip = Platform.isWindows && library.existsSync() && samples.existsSync()
      ? false
      : 'needs a Windows build and tool/make_engine_samples.ps1';

  setUpAll(() {
    if (skip == false) MediaKit.ensureInitialized(libmpv: library.absolute.path);
  });

  Future<bool> plays(String name, {bool limited = true}) async {
    final Player player = Player();
    try {
      final NativePlayer engine = player.platform! as NativePlayer;
      await engine.setProperty('ao', 'null');
      // Without a window MediaKit leaves the picture out.
      await engine.setProperty('vid', 'auto');
      if (limited) await limitEngine(player, roots: roots);
      await player.open(Media(name.startsWith('http') ? name : File('${samples.path}/$name').absolute.path));
      await player.stream.position
          .firstWhere((Duration at) => at > const Duration(milliseconds: 300))
          .timeout(const Duration(seconds: 6));
      // Sound alone goes on when the picture has no decoder.
      return (await engine.getProperty('video-params/w')) == '320';
    } catch (_) {
      return false;
    } finally {
      await player.dispose();
    }
  }

  test('a broadcast plays from the network, and never with a file of this computer in it', () async {
    final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      if (request.uri.path == '/files.m3u8') {
        // The same broadcast, with its parts taken from the disk.
        final String folder = Uri.directory(Directory('${samples.path}/hls').absolute.path).toString();
        request.response.write(
          (await File('${samples.path}/hls/live.m3u8').readAsString())
              .replaceAllMapped(RegExp(r'^(?!#)\S+', multiLine: true), (Match m) => '$folder${m[0]}')
              .replaceAll('URI="', 'URI="$folder'),
        );
      } else {
        request.response.add(await File('${samples.path}${request.uri.path}').readAsBytes());
      }
      await request.response.close().catchError((Object _) {});
    }, onError: (Object _) {});
    try {
      final String base = 'http://127.0.0.1:${server.port}';
      expect(await plays('$base/hls/live.m3u8'), isTrue);
      expect(await plays('$base/files.m3u8'), isFalse);
    } finally {
      await server.close(force: true);
    }
  }, skip: skip);

  for (final String name in <String>['h264.mp4', 'vp9.webm', 'av1.webm', 'av1.mp4']) {
    test('$name plays', () async => expect(await plays(name), isTrue), skip: skip);
  }
  for (final String name in <String>['mjpeg.avi', 'flv1.flv', 'mpeg4.mp4']) {
    test('$name is not even opened', () async {
      expect(await plays(name, limited: false), isTrue, reason: 'the sample itself is broken');
      expect(await plays(name), isFalse);
    }, skip: skip);
  }
  test('a video behind a false certificate does not play', () async {
    final HttpServer server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      SecurityContext()
        ..useCertificateChain('${samples.path}/false.pem')
        ..usePrivateKey('${samples.path}/false.key'),
    );
    server.listen((HttpRequest request) async {
      final List<int> video = await File('${samples.path}${request.uri.path}').readAsBytes();
      request.response
        ..contentLength = video.length
        ..add(video);
      try {
        await request.response.close();
      } on Object {
        // The player hung up.
      }
    }, onError: (Object _) {});
    try {
      final String url = 'https://127.0.0.1:${server.port}/h264.mp4';
      expect(await plays(url, limited: false), isTrue, reason: 'the server itself is broken');
      expect(await plays(url), isFalse);
      // The parts of a broadcast come over connections of their own.
      final String parts =

        (await File('${samples.path}/hls/live.m3u8').readAsString())
            .replaceAllMapped(RegExp(r'^(?!#)\S+', multiLine: true), (Match m) => 'https://127.0.0.1:${server.port}/hls/${m[0]}')
            .replaceAll('URI="', 'URI="https://127.0.0.1:${server.port}/hls/');
      final HttpServer list = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      list.listen((HttpRequest request) => request.response
        ..write(parts)
        ..close());
      final String remote = 'http://127.0.0.1:${list.port}/remote.m3u8';
      try {
        expect(await plays(remote, limited: false), isTrue, reason: 'the server itself is broken');
        expect(await plays(remote), isFalse);
      } finally {
        await list.close(force: true);
      }
    } finally {
      await server.close(force: true);
    }
  }, skip: skip);
  test('the certificates open from a folder with letters of any language', () async {
    final Directory folder = await Directory.systemTemp.createTemp('Коля ');
    try {
      final String copy = File(roots).copySync('${folder.path}/roots.pem').path;
      final String? plain = plainPath(copy);
      // Null where Windows keeps no short names; then nothing is checked.
      if (plain == null) return;
      expect(plain.codeUnits.every((int unit) => unit < 128), isTrue);
      expect(File(plain).lengthSync(), File(roots).lengthSync());
    } finally {
      await folder.delete(recursive: true);
    }
  }, skip: Platform.isWindows ? false : 'about Windows');
  // Without the limits this one ends the process, so there is no comparison.
  test('a DASH manifest does not end the app', () async => expect(await plays('dash/live.mpd'), isFalse), skip: skip);
}
