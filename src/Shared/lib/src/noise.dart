import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

/// Noise_IK_25519_ChaChaPoly_SHA256 (https://noiseprotocol.org/noise.html),
/// checked against the public cacophony test vectors in `test/noise_test.dart`.
///
/// Everything is synchronous so packets are handled in arrival order.

const _x25519 = DartX25519();
const _sha256 = DartSha256();
const _hmac = DartHmac(DartSha256());
const _chacha = DartChacha20.poly1305Aead();
const _tagLength = 16;
final _random = Random.secure();

class CryptoError implements Exception {
  const CryptoError(this.message);
  final String message;
  @override
  String toString() => 'CryptoError: $message';
}

Uint8List randomBytes(int n) =>
    Uint8List.fromList(List.generate(n, (_) => _random.nextInt(256)));

Uint8List sha256(List<int> data) =>
    Uint8List.fromList(_sha256.hashSync(data).bytes);

bool bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

class KeyPair {
  KeyPair(List<int> seed) : private = Uint8List.fromList(seed) {
    if (seed.length != 32) throw ArgumentError('X25519 keys have 32 bytes');
  }

  factory KeyPair.generate() => KeyPair(randomBytes(32));

  final Uint8List private;
  late final Uint8List public = _scalarMult(private, _basePoint);

  static final _basePoint = Uint8List(32)..[0] = 9;

  Uint8List dh(List<int> remotePublic) {
    final shared = _scalarMult(private, remotePublic);
    // An all-zero result means a low-order public key: no contribution.
    if (shared.every((b) => b == 0)) throw const CryptoError('bad public key');
    return shared;
  }

  static Uint8List _scalarMult(List<int> private, List<int> point) {
    final secret =
        _x25519.sharedSecretSync(
              keyPairData: SimpleKeyPairData(
                private,
                publicKey: SimplePublicKey(const [], type: KeyPairType.x25519),
                type: KeyPairType.x25519,
              ),
              remotePublicKey: SimplePublicKey(point, type: KeyPairType.x25519),
            )
            as SecretKeyData;
    return Uint8List.fromList(secret.bytes);
  }
}

Uint8List _nonce(int n) =>
    Uint8List(12)..buffer.asByteData().setUint64(4, n, Endian.little);

Uint8List seal(
  List<int> key,
  int n,
  List<int> plain, {
  List<int> ad = const [],
}) {
  final box = _chacha.encryptSync(
    plain,
    secretKey: SecretKeyData(key),
    nonce: _nonce(n),
    aad: ad,
  );
  return Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
}

Uint8List open(
  List<int> key,
  int n,
  List<int> sealed, {
  List<int> ad = const [],
}) {
  final split = sealed.length - _tagLength;
  if (split < 0) throw const CryptoError('too short');
  try {
    return Uint8List.fromList(
      _chacha.decryptSync(
        SecretBox(
          sealed.sublist(0, split),
          nonce: _nonce(n),
          mac: Mac(sealed.sublist(split)),
        ),
        secretKey: SecretKeyData(key),
        aad: ad,
      ),
    );
  } on SecretBoxAuthenticationError {
    throw const CryptoError('authentication failed');
  }
}

class _Symmetric {
  _Symmetric(List<int> prologue) {
    h = Uint8List.fromList(ascii.encode('Noise_IK_25519_ChaChaPoly_SHA256'));
    ck = h;
    mixHash(prologue);
  }

  _Symmetric.copy(_Symmetric o) : n = o.n {
    h = o.h;
    ck = o.ck;
    k = o.k;
  }

  late Uint8List h;
  late Uint8List ck;
  late Uint8List k;
  int n = 0;

  void mixHash(List<int> data) => h = sha256([...h, ...data]);

  static Uint8List _mac(List<int> key, List<int> data) => Uint8List.fromList(
    _hmac
        .calculateMacSync(
          data,
          secretKeyData: SecretKeyData(key),
          nonce: const [],
        )
        .bytes,
  );

  static (Uint8List, Uint8List) _hkdf(List<int> ck, List<int> input) {
    final temp = _mac(ck, input);
    final a = _mac(temp, const [1]);
    return (a, _mac(temp, [...a, 2]));
  }

  void mixKey(List<int> input) {
    final (nextCk, nextK) = _hkdf(ck, input);
    ck = nextCk;
    k = nextK;
    n = 0;
  }

  Uint8List encryptAndHash(List<int> plain) {
    final sealed = seal(k, n++, plain, ad: h);
    mixHash(sealed);
    return sealed;
  }

  Uint8List decryptAndHash(List<int> sealed) {
    final plain = open(k, n++, sealed, ad: h);
    mixHash(sealed);
    return plain;
  }

  (Uint8List, Uint8List) split() => _hkdf(ck, const []);
}

/// Directional transport keys plus the handshake hash that binds them.
class NoiseKeys {
  const NoiseKeys({
    required this.send,
    required this.receive,
    required this.hash,
  });
  final Uint8List send;
  final Uint8List receive;
  final Uint8List hash;
}

class NoiseInitiator {
  NoiseInitiator({
    required this.local,
    required this.remotePublic,
    required List<int> prologue,
    KeyPair? ephemeral,
  }) : _e = ephemeral ?? KeyPair.generate(),
       _s = _Symmetric(prologue)..mixHash(remotePublic);

  final KeyPair local;
  final Uint8List remotePublic;
  final KeyPair _e;
  final _Symmetric _s;

  /// -> e, es, s, ss
  Uint8List writeHello(List<int> payload) {
    _s.mixHash(_e.public);
    _s.mixKey(_e.dh(remotePublic));
    final static = _s.encryptAndHash(local.public);
    _s.mixKey(local.dh(remotePublic));
    return Uint8List.fromList([
      ..._e.public,
      ...static,
      ..._s.encryptAndHash(payload),
    ]);
  }

  /// <- e, ee, se
  ///
  /// Works on a copy, so a forged reply cannot spoil the pending handshake.
  (Uint8List, NoiseKeys) readReply(Uint8List message) {
    if (message.length < 32 + _tagLength) throw const CryptoError('too short');
    final s = _Symmetric.copy(_s);
    final re = message.sublist(0, 32);
    s.mixHash(re);
    s.mixKey(_e.dh(re));
    s.mixKey(local.dh(re));
    final payload = s.decryptAndHash(message.sublist(32));
    final (toResponder, toInitiator) = s.split();
    return (
      payload,
      NoiseKeys(send: toResponder, receive: toInitiator, hash: s.h),
    );
  }
}

class NoiseResponder {
  NoiseResponder({
    required this.local,
    required List<int> prologue,
    KeyPair? ephemeral,
  }) : _e = ephemeral ?? KeyPair.generate(),
       _s = _Symmetric(prologue)..mixHash(local.public);

  static const minHelloLength = 32 + 32 + _tagLength + _tagLength;

  final KeyPair local;
  final KeyPair _e;
  final _Symmetric _s;
  late Uint8List _re;
  late Uint8List remotePublic;

  Uint8List readHello(Uint8List message) {
    if (message.length < minHelloLength) throw const CryptoError('too short');
    _re = message.sublist(0, 32);
    _s.mixHash(_re);
    _s.mixKey(local.dh(_re));
    remotePublic = _s.decryptAndHash(message.sublist(32, 80));
    _s.mixKey(local.dh(remotePublic));
    return _s.decryptAndHash(message.sublist(80));
  }

  (Uint8List, NoiseKeys) writeReply(List<int> payload) {
    _s.mixHash(_e.public);
    _s.mixKey(_e.dh(_re));
    _s.mixKey(_e.dh(remotePublic));
    final sealed = _s.encryptAndHash(payload);
    final (toResponder, toInitiator) = _s.split();
    return (
      Uint8List.fromList([..._e.public, ...sealed]),
      NoiseKeys(send: toInitiator, receive: toResponder, hash: _s.h),
    );
  }
}
