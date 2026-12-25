import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:media_kit/media_kit.dart';
// The library that MediaKit loaded; the package keeps its place to itself.
// ignore: implementation_imports
import 'package:media_kit/src/player/native/core/native_library.dart';

import '../core/cancellation.dart';
import 'native.dart';

/// Why the engine could not answer. [code] is fixed, such as `age_restricted`,
/// `geo_blocked`, `bot_check`, `timeout`, `network` or `blocked`.
class EngineFailure implements Exception {
  const EngineFailure(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => message;
}

/// A file on a server, with what the engine needs to load it in good pieces.
class EngineFile {
  const EngineFile({required this.url, required this.size, this.indexEnd, this.bitrate = 0});

  final String url;
  final int size;
  final int? indexEnd;
  final int bitrate;

  Map<String, Object?> _question(String what) => <String, Object?>{
    'do': what,
    'url': url,
    'size': size,
    'indexEnd': indexEnd,
    'bitrate': bitrate,
  };
}

/// The part of Zentro written in Rust: it asks the video sites, loads the
/// beginnings of videos ahead and brings their bytes to libmpv. All of it runs
/// on threads of its own.
abstract final class ZentroEngine {
  static final Map<int, Completer<Object?>> _open = <int, Completer<Object?>>{};
  static int _last = 0;

  static final NativeCallable<EngineReply> _listener = NativeCallable<EngineReply>.listener(_onReply)
    ..keepIsolateAlive = false;

  static void _onReply(int number, Pointer<Uint8> answer, int length) {
    final Uint8List bytes = Uint8List.fromList(answer.asTypedList(length));
    zentroFree(answer, length);
    final Completer<Object?>? waiting = _open.remove(number);
    if (waiting == null) return;
    final Map<String, Object?> json = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
    if (json['error'] case {'code': final String code, 'message': final String message}) {
      waiting.completeError(EngineFailure(code, message));
    } else {
      waiting.complete(json['ok']);
    }
  }

  /// Asks one of the questions in `rust/zentro_engine/src/calls.rs`. Cancelling
  /// ends the requests behind it at once.
  static Future<Object?> ask(Map<String, Object?> question, {RequestCanceller? canceller}) {
    if (canceller?.isCancelled ?? false) return Future<Object?>.error(const EngineFailure('cancelled', 'cancelled'));
    final int number = ++_last;
    final Completer<Object?> waiting = Completer<Object?>();
    _open[number] = waiting;
    final Uint8List bytes = utf8.encode(jsonEncode(question));
    try {
      using((Arena arena) {
        final Pointer<Uint8> text = arena<Uint8>(bytes.length);
        text.asTypedList(bytes.length).setAll(0, bytes);
        zentroAsk(number, text, bytes.length, _listener.nativeFunction);
      });
      // A system that the engine was not built for.
    } on ArgumentError catch (error) {
      _open.remove(number);
      return Future<Object?>.error(EngineFailure('engine', '${error.message}'));
    }
    unawaited(
      canceller?.dioToken.whenCancel.then((_) {
        final Completer<Object?>? cancelled = _open.remove(number);
        if (cancelled == null) return;
        zentroCancel(number);
        cancelled.completeError(const EngineFailure('cancelled', 'cancelled'));
      }),
    );
    return waiting.future;
  }

  /// Loads the first [length] of [file], or only its header, and keeps it for
  /// [addressOf]. Answers how many bytes are there.
  static Future<int> preload(EngineFile file, {required Duration length, RequestCanceller? canceller}) async {
    final Object? answer = await ask(
      <String, Object?>{...file._question('preload'), 'millis': length.inMilliseconds},
      canceller: canceller,
    );
    return (answer! as Map<String, Object?>)['bytes']! as int;
  }

  /// Where a player that went through [attach] finds [file].
  static Future<String> addressOf(EngineFile file) async =>
      (await ask(file._question('address')) as Map<String, Object?>)['address']! as String;

  /// What was loaded for each file, and how much of it went out twice (never).
  static Future<List<Map<String, Object?>>> stats() async =>
      (await ask(const <String, Object?>{'do': 'stats'}) as List<Object?>).cast<Map<String, Object?>>();

  /// Must be called with every address before [player] opens it. MediaKit hands
  /// addresses over in a playlist, where libmpv takes only those of the web. The
  /// exception is for the engine's own addresses alone: the engine lets nothing
  /// but videos through, while a server could answer with a list of files here.
  static Future<void> admit(Player player, String address) async {
    final PlatformPlayer? engine = player.platform;
    if (engine is! NativePlayer) return;
    await engine.setProperty('load-unsafe-playlists', address.startsWith('$_scheme://') ? 'yes' : 'no');
  }

  static const String _scheme = 'zentro-media';

  /// Teaches [player] the addresses of the engine. False where it could not:
  /// then files are opened by their own addresses.
  static Future<bool> attach(Player player) async {
    final PlatformPlayer? engine = player.platform;
    if (engine is! NativePlayer) return false;
    try {
      return await _attach(engine);
    } on ArgumentError {
      return false;
    }
  }

  static Future<bool> _attach(NativePlayer engine) async {
    final int handle = await engine.handle;
    final int Function(Pointer<Void>, Pointer<Utf8>, Pointer<Void>, Pointer<NativeFunction<StreamOpen>>) add =
        DynamicLibrary.open(NativeLibrary.path)
            .lookupFunction<
              Int Function(Pointer<Void>, Pointer<Utf8>, Pointer<Void>, Pointer<NativeFunction<StreamOpen>>),
              int Function(Pointer<Void>, Pointer<Utf8>, Pointer<Void>, Pointer<NativeFunction<StreamOpen>>)
            >('mpv_stream_cb_add_ro');
    final int result = using(
      (Arena arena) => add(
        Pointer<Void>.fromAddress(handle),
        _scheme.toNativeUtf8(allocator: arena),
        nullptr,
        Native.addressOf<NativeFunction<StreamOpen>>(zentroOpen),
      ),
    );
    return result >= 0;
  }
}
