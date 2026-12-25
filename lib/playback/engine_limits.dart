import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart' show rootBundle;
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;

import '../data/local/app_folder.dart';

/// What libmpv may open. Its FFmpeg is from 2023 and reads some three hundred
/// formats; a video comes from the network, and a mistake in the reader of a
/// format that no video site uses must not be within reach of it. Zentro plays
/// what YouTube serves, and that is this list. Not `dash`: an ordinary
/// manifest ends the whole process in this build of libmpv.
const List<String> _formats = <String>['mov', 'mp4', 'matroska', 'webm', 'hls', 'mpegts', 'aac', 'mp3', 'webvtt'];

/// With the names of the hardware decoders on Android.
const List<String> _codecs = <String>[
  'h264', 'h264_mediacodec', 'hevc', 'hevc_mediacodec', 'vp8', 'vp8_mediacodec', 'vp9', 'vp9_mediacodec', 'av1',
  'av1_mediacodec', 'libdav1d', 'aac', 'aac_latm', 'opus', 'libopus', 'vorbis', 'mp3', 'mp3float', 'ac3', 'eac3',
  'webvtt', 'mov_text', //
];

/// What the lists of a broadcast may lead to. No `udp` and `rtp`, which MediaKit
/// allows, no `file`: libmpv opens downloads by itself. And no `http`: without a
/// certificate a list could lead to any device in the person's own network.
const List<String> _protocols = <String>['tcp', 'tls', 'https', 'crypto', 'data'];

/// Must be done before the first video opens. [roots] is a file with the
/// certificates to trust; the app brings its own, see [_webRoots].
Future<void> limitEngine(Player player, {String? roots}) async {
  final PlatformPlayer? engine = player.platform;
  if (engine is! NativePlayer) return;
  final String codecs = 'codec_whitelist=[${_codecs.join(',')}]';
  // The first four are MediaKit's own: setting the option replaces them.
  await engine.setProperty(
    'demuxer-lavf-o',
    <String>[
      'seg_max_retry=5',
      'strict=experimental',
      'allowed_extensions=ALL',
      'protocol_whitelist=[${_protocols.join(',')}]',
      'format_whitelist=[${_formats.join(',')}]',
      codecs,
    ].join(','),
  );
  await engine.setProperty('vd-lavc-o', codecs);
  await engine.setProperty('ad-lavc-o', codecs);
  // Otherwise it loads until its memory is full: the whole sound of a video, of
  // which somebody may watch ten seconds.
  await engine.setProperty('cache-secs', '60');
  // Left to itself libmpv takes any certificate, so that whoever runs the
  // network could put a video of their own in place of the real one.
  final String? trusted = roots ?? await _webRoots();
  if (trusted == null) return;
  await engine.setProperty('tls-ca-file', trusted);
  await engine.setProperty('tls-verify', 'yes');
}

/// The certificates as a file, which is the only way libmpv reads them. Null
/// where it could not open that file, and then no video would play at all.
Future<String?> _webRoots() async {
  final Uint8List bytes = (await rootBundle.load('assets/certs/roots.pem')).buffer.asUint8List();
  final File file = File(p.join((await appDataFolder()).path, 'roots.pem'));
  // Compared each time: nobody else's certificate stays in it.
  if (await file.exists() && listEquals(await file.readAsBytes(), bytes)) return plainPath(file.path);
  final File next = File('${file.path}.new');
  await next.writeAsBytes(bytes, flush: true);
  await next.rename(file.path);
  return plainPath(file.path);
}

/// [path] in ASCII, or null. FFmpeg opens this one file through a function of
/// Windows that knows no other letters; a short name such as `C:\Users\4B2F~1`
/// leads to the same file.
String? plainPath(String path) {
  bool plain(String text) => text.codeUnits.every((int unit) => unit < 128);
  if (plain(path)) return path;
  if (!Platform.isWindows) return path;
  final int Function(Pointer<Utf16>, Pointer<Utf16>, int) shorten = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<Uint32 Function(Pointer<Utf16>, Pointer<Utf16>, Uint32), int Function(Pointer<Utf16>, Pointer<Utf16>, int)>(
        'GetShortPathNameW',
      );
  return using((Arena arena) {
    const int room = 1024;
    final Pointer<Uint16> short = arena<Uint16>(room);
    final int length = shorten(path.toNativeUtf16(allocator: arena), short.cast<Utf16>(), room);
    if (length == 0 || length >= room) return null;
    final String result = short.cast<Utf16>().toDartString(length: length);
    return plain(result) ? result : null;
  });
}
