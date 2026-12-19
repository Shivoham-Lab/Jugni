import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';

const passphraseLabel = 'Encryption secret (optional)';
final _magic = ascii.encode('JUGNI01');

Future<SecretKey> _key(String password, List<int> salt) => Pbkdf2(
  macAlgorithm: Hmac.sha256(),
  iterations: 600000,
  bits: 256,
).deriveKeyFromPassword(password: password, nonce: salt);

Future<List<int>> seal(String name, List<int> bytes, String password) async {
  if (password.isEmpty) return bytes;
  return Isolate.run(() async {
    final rng = Random.secure();
    final salt = List.generate(16, (_) => rng.nextInt(256));
    final cipher = AesGcm.with256bits();
    final box = await cipher.encrypt(
      bytes,
      secretKey: await _key(password, salt),
      aad: utf8.encode(name),
    );
    return (BytesBuilder(copy: false)
          ..add(_magic)
          ..add(salt)
          ..add(box.concatenation()))
        .takeBytes();
  });
}

Future<List<int>> unseal(String name, List<int> bytes, String password) async {
  final encrypted =
      bytes.length >= _magic.length &&
      ascii.decode(bytes.take(_magic.length).toList(), allowInvalid: true) ==
          'JUGNI01';
  if (encrypted != password.isNotEmpty)
    throw const FormatException(
      'Encryption setting does not match this storage prefix.',
    );
  if (!encrypted) return bytes;
  return Isolate.run(() async {
    final salt = bytes.sublist(_magic.length, _magic.length + 16);
    final cipher = AesGcm.with256bits();
    final box = SecretBox.fromConcatenation(
      bytes.sublist(_magic.length + 16),
      nonceLength: cipher.nonceLength,
      macLength: cipher.macAlgorithm.macLength,
    );
    return cipher.decrypt(
      box,
      secretKey: await _key(password, salt),
      aad: utf8.encode(name),
    );
  });
}
