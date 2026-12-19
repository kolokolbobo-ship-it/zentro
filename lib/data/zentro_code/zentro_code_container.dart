import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashes;
import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

enum ZentroCodeError {
  /// Some other kind of file.
  notZentroCode,

  /// Made by a newer Zentro than this one.
  tooNew,

  /// Cut off or altered on the way; the checksum does not match.
  damaged,

  /// The file is intact, the password does not open it.
  wrongPassword,

  /// Opened fine, but the content is not a valid profile.
  invalidContent,

  /// Could not be read from disk.
  unreadable,
}

class ZentroCodeException implements Exception {
  const ZentroCodeException(this.error, [this.detail]);

  final ZentroCodeError error;
  final String? detail;

  @override
  String toString() => 'ZentroCodeException($error${detail == null ? '' : ', $detail'})';
}

/// The encrypted `.zentro` file.
///
/// ```
/// "ZNTRCODE" | u16 version | u32 header length | header JSON
///            | ciphertext + 16-byte tag | SHA-256 of everything before it
/// ```
///
/// The password goes through Argon2id (RFC 9106) with a random salt, and the
/// gzipped profile is sealed with XChaCha20-Poly1305 under a random nonce.
/// Everything before the ciphertext is authenticated too, so the parameters
/// cannot be swapped. The outer checksum only exists to tell a damaged file
/// from a wrong password; the Poly1305 tag is what protects the content.
///
/// The version comes first on purpose: a future layout can change everything
/// after it and older apps will still say "update Zentro" instead of "damaged".
abstract final class ZentroCodeContainer {
  static const int version = 1;
  static const String extension = 'zentro';
  static const int minPasswordLength = 8;

  static const List<int> _magic = <int>[0x5A, 0x4E, 0x54, 0x52, 0x43, 0x4F, 0x44, 0x45];
  static const int _preamble = 8 + 2 + 4;
  static const int _checksumLength = 32;
  static const int _tagLength = 16;
  static const int maxFileBytes = 256 * 1024 * 1024;
  static const int _maxContentBytes = 512 * 1024 * 1024;

  // RFC 9106, second recommended option, with one lane because the Dart
  // implementation gains nothing from more. 64 MiB fits on any phone that
  // runs Zentro.
  static const int _memoryKib = 64 * 1024;
  static const int _iterations = 3;

  /// Runs in its own isolate: the key derivation is slow by design.
  static Future<Uint8List> seal(String json, String password) {
    if (password.length < minPasswordLength) {
      throw ArgumentError('The password must have at least $minPasswordLength characters');
    }
    return Isolate.run(() => _seal(json, password));
  }

  static Future<String> open(Uint8List file, String password) => Isolate.run(() => _open(file, password));

  /// Checks everything that can be checked without the password, so a wrong
  /// or damaged file is reported before the user types anything.
  static void inspect(Uint8List file) => _parse(file);

  static Future<Uint8List> _seal(String json, String password) async {
    final Random random = Random.secure();
    Uint8List bytes(int length) =>
        Uint8List.fromList(List<int>.generate(length, (_) => random.nextInt(256), growable: false));
    final Uint8List salt = bytes(16);
    final Uint8List nonce = bytes(24);
    final List<int> header = utf8.encode(
      jsonEncode(<String, Object?>{
        'kdf': <String, Object?>{
          'name': 'argon2id',
          'm': _memoryKib,
          't': _iterations,
          'p': 1,
          'salt': base64Encode(salt),
        },
        'cipher': <String, Object?>{'name': 'xchacha20poly1305', 'nonce': base64Encode(nonce)},
        'compression': 'gzip',
      }),
    );
    final ByteData preamble = ByteData(_preamble);
    for (int i = 0; i < _magic.length; i++) {
      preamble.setUint8(i, _magic[i]);
    }
    preamble
      ..setUint16(8, version)
      ..setUint32(10, header.length);
    final Uint8List prefix = Uint8List.fromList(<int>[...preamble.buffer.asUint8List(), ...header]);

    final SecretKey key = await _derive(password, salt, _memoryKib, _iterations, 1);
    final SecretBox box = await DartXchacha20.poly1305Aead().encrypt(
      gzip.encode(utf8.encode(json)),
      secretKey: key,
      nonce: nonce,
      aad: prefix,
    );
    key.destroy();
    final Uint8List body = (BytesBuilder()
          ..add(prefix)
          ..add(box.cipherText)
          ..add(box.mac.bytes))
        .takeBytes();
    return (BytesBuilder()
          ..add(body)
          ..add(hashes.sha256.convert(body).bytes))
        .takeBytes();
  }

  static Future<SecretKey> _derive(String password, List<int> salt, int memory, int iterations, int parallelism) =>
      DartArgon2id(
        memory: memory,
        iterations: iterations,
        parallelism: parallelism,
        hashLength: 32,
      ).deriveKeyFromPassword(password: password, nonce: salt);

  static _Parsed _parse(Uint8List file) {
    bool magicMatches = file.length >= _magic.length;
    for (int i = 0; magicMatches && i < _magic.length; i++) {
      magicMatches = file[i] == _magic[i];
    }
    if (!magicMatches) throw const ZentroCodeException(ZentroCodeError.notZentroCode);
    if (file.length < _preamble + _tagLength + _checksumLength || file.length > maxFileBytes) {
      throw const ZentroCodeException(ZentroCodeError.damaged, 'size');
    }
    final ByteData view = ByteData.sublistView(file);
    final int fileVersion = view.getUint16(8);
    if (fileVersion > version) throw ZentroCodeException(ZentroCodeError.tooNew, 'container $fileVersion');

    final int end = file.length - _checksumLength;
    final List<int> expected = Uint8List.sublistView(file, end);
    final List<int> actual = hashes.sha256.convert(Uint8List.sublistView(file, 0, end)).bytes;
    for (int i = 0; i < _checksumLength; i++) {
      if (expected[i] != actual[i]) throw const ZentroCodeException(ZentroCodeError.damaged, 'checksum');
    }

    final int bodyAt = _preamble + view.getUint32(10);
    if (fileVersion < 1 || bodyAt + _tagLength > end) {
      throw const ZentroCodeException(ZentroCodeError.damaged, 'header length');
    }
    try {
      final Map<String, dynamic> header =
          jsonDecode(utf8.decode(Uint8List.sublistView(file, _preamble, bodyAt))) as Map<String, dynamic>;
      final Map<String, dynamic> kdf = header['kdf'] as Map<String, dynamic>;
      final Map<String, dynamic> cipher = header['cipher'] as Map<String, dynamic>;
      final _Parsed parsed = _Parsed(
        prefix: Uint8List.sublistView(file, 0, bodyAt),
        cipherText: Uint8List.sublistView(file, bodyAt, end - _tagLength),
        tag: Uint8List.sublistView(file, end - _tagLength, end),
        memory: kdf['m'] as int,
        iterations: kdf['t'] as int,
        parallelism: kdf['p'] as int,
        salt: base64Decode(kdf['salt'] as String),
        nonce: base64Decode(cipher['nonce'] as String),
      );
      final bool known =
          kdf['name'] == 'argon2id' &&
          cipher['name'] == 'xchacha20poly1305' &&
          header['compression'] == 'gzip';
      // The limits stop a crafted file from exhausting memory or hanging the
      // app before the password is even checked.
      final bool sane =
          parsed.memory >= 8 * 1024 &&
          parsed.memory <= 256 * 1024 &&
          parsed.iterations >= 1 &&
          parsed.iterations <= 10 &&
          parsed.parallelism >= 1 &&
          parsed.parallelism <= 4 &&
          parsed.salt.length >= 16 &&
          parsed.salt.length <= 64 &&
          parsed.nonce.length == 24;
      if (!known || !sane) throw const FormatException('parameters');
      return parsed;
    } catch (error) {
      throw ZentroCodeException(ZentroCodeError.damaged, 'header: $error');
    }
  }

  static Future<String> _open(Uint8List file, String password) async {
    final _Parsed parsed = _parse(file);
    final SecretKey key = await _derive(
      password,
      parsed.salt,
      parsed.memory,
      parsed.iterations,
      parsed.parallelism,
    );
    final List<int> clear;
    try {
      clear = await DartXchacha20.poly1305Aead().decrypt(
        SecretBox(parsed.cipherText, nonce: parsed.nonce, mac: Mac(parsed.tag)),
        secretKey: key,
        aad: parsed.prefix,
      );
    } on SecretBoxAuthenticationError {
      throw const ZentroCodeException(ZentroCodeError.wrongPassword);
    } finally {
      key.destroy();
    }
    try {
      final _CappedSink sink = _CappedSink(_maxContentBytes);
      gzip.decoder.startChunkedConversion(sink)
        ..add(clear)
        ..close();
      return utf8.decode(sink.bytes.takeBytes());
    } catch (error) {
      throw ZentroCodeException(ZentroCodeError.invalidContent, '$error');
    }
  }

  /// 20 characters from an alphabet without look-alikes: about 99 bits.
  static String generatePassword() {
    const String alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    final Random random = Random.secure();
    return List<String>.generate(
      5,
      (_) => List<String>.generate(4, (_) => alphabet[random.nextInt(alphabet.length)]).join(),
    ).join('-');
  }
}

class _Parsed {
  const _Parsed({
    required this.prefix,
    required this.cipherText,
    required this.tag,
    required this.memory,
    required this.iterations,
    required this.parallelism,
    required this.salt,
    required this.nonce,
  });

  final Uint8List prefix;
  final Uint8List cipherText;
  final Uint8List tag;
  final int memory;
  final int iterations;
  final int parallelism;
  final Uint8List salt;
  final Uint8List nonce;
}

class _CappedSink implements Sink<List<int>> {
  _CappedSink(this.limit);

  final int limit;
  final BytesBuilder bytes = BytesBuilder();

  @override
  void add(List<int> data) {
    if (bytes.length + data.length > limit) throw const FormatException('content too large');
    bytes.add(data);
  }

  @override
  void close() {}
}
