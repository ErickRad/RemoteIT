import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remoteit_shared/src/noise.dart';

Uint8List hex(String s) => Uint8List.fromList([
  for (var i = 0; i < s.length; i += 2)
    int.parse(s.substring(i, i + 2), radix: 16),
]);

void main() {
  // Noise_IK_25519_ChaChaPoly_SHA256 from the public cacophony vectors.
  final prologue = hex('4a6f686e2047616c74');
  final initStatic = KeyPair(
    hex('e61ef9919cde45dd5f82166404bd08e38bceb5dfdfded0a34c8df7ed542214d1'),
  );
  final initEphemeral = KeyPair(
    hex('893e28b9dc6ca8d611ab664754b8ceb7bac5117349a4439a6b0569da977c464a'),
  );
  final respStatic = KeyPair(
    hex('4a3acbfdb163dec651dfa3194dece676d437029c62a408b4c5ea9114246e4893'),
  );
  final respEphemeral = KeyPair(
    hex('bbdb4cdbd309f1a1f2e1456967fe288cadd6f712d65dc7b7793d5e63da6b375b'),
  );
  const payloads = [
    '4c756477696720766f6e204d69736573',
    '4d757272617920526f746862617264',
    '462e20412e20486179656b',
    '4361726c204d656e676572',
  ];
  const ciphertexts = [
    'ca35def5ae56cec33dc2036731ab14896bc4c75dbb07a61f879f8e3afa4c7944718da798efbcd91528520204f904b9bd6c7413dccdc214d951e15253e39987f18146e8cd0873654207148333479d4d16c289f0294b29960a72f48e0b7bba2e89083169825e59642148d492020664ccf7',
    '95ebc60d2b1fa672c1f46a8aa265ef51bfe38e7ccb39ec5be34069f1448088435361e70b2ed446e6c9ec387d1d6b3b840f194e373979d241b203c4acafccf5',
    '050e9f3c8fac16b68dbce8f8c4bfbf6617c897f9ada4aa29aa19c8',
    '344233a6cabb7141d80f3da2fedc311d9646bbb0f505afe403a667',
  ];

  test('matches the public test vectors', () {
    expect(
      respStatic.public,
      hex('31e0303fd6418d2f8c0e78b91f22e8caed0fbe48656dcf4767e4834f701b8f62'),
    );
    final i = NoiseInitiator(
      local: initStatic,
      remotePublic: respStatic.public,
      prologue: prologue,
      ephemeral: initEphemeral,
    );
    final r = NoiseResponder(
      local: respStatic,
      prologue: prologue,
      ephemeral: respEphemeral,
    );

    final hello = i.writeHello(hex(payloads[0]));
    expect(hello, hex(ciphertexts[0]));
    expect(r.readHello(hello), hex(payloads[0]));
    expect(r.remotePublic, initStatic.public);

    final (reply, rKeys) = r.writeReply(hex(payloads[1]));
    expect(reply, hex(ciphertexts[1]));
    expect(() => i.readReply(randomBytes(80)), throwsA(isA<CryptoError>()));
    final (payload, iKeys) = i.readReply(reply);
    expect(payload, hex(payloads[1]));
    expect(
      iKeys.hash,
      hex('0b0f68fb0c27e03ce9b97565995ed4838cc0581b762ef72b062f6a546419fad7'),
    );
    expect(rKeys.hash, iKeys.hash);

    expect(seal(iKeys.send, 0, hex(payloads[2])), hex(ciphertexts[2]));
    expect(open(rKeys.receive, 0, hex(ciphertexts[2])), hex(payloads[2]));
    expect(seal(rKeys.send, 0, hex(payloads[3])), hex(ciphertexts[3]));
    expect(open(iKeys.receive, 0, hex(ciphertexts[3])), hex(payloads[3]));
  });

  test('rejects tampering, truncation and low-order keys', () {
    final key = randomBytes(32);
    final sealed = seal(key, 7, [1, 2, 3], ad: [9]);
    expect(open(key, 7, sealed, ad: [9]), [1, 2, 3]);
    expect(() => open(key, 8, sealed, ad: [9]), throwsA(isA<CryptoError>()));
    expect(() => open(key, 7, sealed, ad: [8]), throwsA(isA<CryptoError>()));
    expect(
      () => open(key, 7, sealed..[0] ^= 1, ad: [9]),
      throwsA(isA<CryptoError>()),
    );
    expect(() => open(key, 7, [1, 2]), throwsA(isA<CryptoError>()));
    expect(
      () => KeyPair.generate().dh(Uint8List(32)),
      throwsA(isA<CryptoError>()),
    );
  });
}
