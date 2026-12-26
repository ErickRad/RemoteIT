import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:remoteit_shared/protocol.dart';
import 'package:remoteit_shared/src/noise.dart' show randomBytes;
import 'package:remoteit_shared/src/wire.dart'
    show Intent, PacketType, encodeName, packet;

class FakeSink implements InputSink {
  int x = 0, y = 0, scrollX = 0, scrollY = 0;
  final log = <String>[];
  final movedAt = <int>[];
  final _clock = Stopwatch()..start();
  @override
  void move(int dx, int dy) {
    movedAt.add(_clock.elapsedMilliseconds);
    x += dx;
    y += dy;
  }

  @override
  void scroll(int dx, int dy) {
    scrollX += dx;
    scrollY += dy;
  }

  @override
  void button(PointerButton b, bool down) =>
      log.add('${b.name} ${down ? 'down' : 'up'} @$x,$y');
  @override
  void key(RemoteKey k, bool down) =>
      log.add('${k.name} ${down ? 'down' : 'up'}');
  @override
  void text(String t) => log.add('"$t"');
}

/// Sits between phone and receiver and misbehaves like bad Wi-Fi.
class BadNetwork {
  BadNetwork(
    this.target, {
    this.loss = 0,
    this.duplicate = 0,
    this.maxDelay = 0,
  });
  final int target;
  double loss, duplicate;
  int maxDelay;

  /// Holds everything and hands it over every so many milliseconds.
  int burst = 0;
  final _clock = Stopwatch()..start();
  final _random = Random(7);
  late RawDatagramSocket _front;
  final _back = <int, RawDatagramSocket>{};
  final captured = <List<int>>[];
  bool down = false;
  int get port => _front.port;

  void _deliver(void Function() send) {
    if (down || _random.nextDouble() < loss) return;
    final times = _random.nextDouble() < duplicate ? 2 : 1;
    for (var i = 0; i < times; i++) {
      Timer(
        Duration(
          milliseconds: burst > 0
              ? burst - _clock.elapsedMilliseconds % burst
              : maxDelay == 0
              ? 0
              : _random.nextInt(maxDelay),
        ),
        send,
      );
    }
  }

  Future<void> start() async {
    final lo = InternetAddress.loopbackIPv4;
    _front = await RawDatagramSocket.bind(lo, 0);
    _front.listen((e) async {
      final d = e == RawSocketEvent.read ? _front.receive() : null;
      if (d == null) return;
      captured.add(d.data);
      final back = _back[d.port] ??= await RawDatagramSocket.bind(lo, 0)
        ..listen((e) {
          final r = e == RawSocketEvent.read ? _back[d.port]?.receive() : null;
          if (r != null) _deliver(() => _front.send(r.data, lo, d.port));
        });
      _deliver(() => back.send(d.data, lo, target));
    });
  }

  void stop() {
    down = true;
    _front.close();
    for (final s in _back.values) {
      s.close();
    }
  }
}

Future<void> until(bool Function() ok, [String what = 'condition']) async {
  final limit = DateTime.now().add(const Duration(seconds: 8));
  while (!ok()) {
    if (DateTime.now().isAfter(limit)) fail('timed out waiting for $what');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  late FakeSink sink;
  late RemoteHost host;
  late RemoteClient phone;
  var calls = 0;
  final hostKey = KeyPair.generate();

  Future<RemoteHost> startHost({
    int port = 0,
    List<PairedDevice> devices = const [],
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final h = RemoteHost(
      identity: hostKey,
      name: 'Desk',
      os: HostOs.linux,
      sink: sink,
      devices: devices,
      port: port,
      sessionTimeout: timeout,
      onRequest: (r) async => switch (r['do']) {
        'echo' => {'text': r['text'], 'calls': ++calls},
        _ => throw StateError('broken'),
      },
    );
    await h.start();
    return h;
  }

  RemoteClient newPhone([String name = 'Phone']) => RemoteClient(
    identity: KeyPair.generate(),
    deviceName: name,
    silenceLimit: const Duration(seconds: 2),
  );

  PairingLink link() => PairingLink(
    publicKey: host.pairingLink.publicKey,
    token: host.pairingLink.token,
    addresses: ['127.0.0.1'],
    port: host.boundPort!,
    name: 'Desk',
  );

  PairedHost via(PairedHost h, int port) => PairedHost(
    publicKey: h.publicKey,
    name: h.name,
    os: h.os,
    address: '127.0.0.1',
    port: port,
  );

  setUp(() async {
    sink = FakeSink();
    calls = 0;
    host = await startHost();
    phone = newPhone();
  });
  tearDown(() {
    phone.dispose();
    host.dispose();
  });

  test('QR Code pairing, then control; the code works only once', () async {
    final qr = PairingLink.tryParse(link().toString())!;
    final paired = await phone.pairWithLink(qr);
    expect(paired.name, 'Desk');
    expect(host.devices.single.name, 'Phone');

    phone.connect(paired);
    await until(
      () => phone.connected && host.activeDevice == 'Phone',
      'session',
    );
    for (var i = 0; i < 100; i++) {
      phone.move(0.5, -0.25); // slow movement must not be rounded away
    }
    phone
      ..click(PointerButton.left)
      ..scroll(0, 1.5)
      ..press([RemoteKey.control, RemoteKey.c])
      ..type('olá 👋');
    await until(() => sink.log.length == 7, 'events');
    expect(sink.log, [
      'left down @50,-25',
      'left up @50,-25',
      'control down',
      'c down',
      'c up',
      'control up',
      '"olá 👋"',
    ]);
    await until(() => sink.scrollY == 180, 'scroll');

    final thief = newPhone('Thief');
    addTearDown(thief.dispose);
    await expectLater(
      thief.pairWithLink(qr),
      throwsA(
        isA<PairException>().having(
          (e) => e.error,
          'error',
          PairError.expiredCode,
        ),
      ),
    );
  });

  test(
    'nothing is lost, repeated or reordered on a terrible network',
    () async {
      final paired = await phone.pairWithLink(link());
      final net = BadNetwork(
        host.boundPort!,
        loss: 0.3,
        duplicate: 0.2,
        maxDelay: 30,
      );
      await net.start();
      addTearDown(net.stop);
      phone.connect(via(paired, net.port));
      await until(() => phone.connected, 'session');

      final expected = <String>[];
      for (var i = 0; i < 150; i++) {
        phone.move(3, 1);
        phone.scroll(0, -0.1);
        if (i % 10 == 0) {
          phone.type('$i');
          expected.add('"$i"');
        }
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await until(
        () =>
            sink.x == 450 &&
            sink.y == 150 &&
            sink.log.length == expected.length,
        'everything to arrive',
      );
      expect(sink.log, expected);
      await until(() => sink.scrollY == -1800, 'scroll');
    },
  );

  test('requests run once and are answered on a terrible network', () async {
    final paired = await phone.pairWithLink(link());
    final net = BadNetwork(
      host.boundPort!,
      loss: 0.3,
      duplicate: 0.3,
      maxDelay: 20,
    );
    await net.start();
    addTearDown(net.stop);
    phone.connect(via(paired, net.port));
    await until(() => phone.connected, 'session');
    final text = List.generate(6000, (i) => 'ç$i').join();
    expect(await phone.request('echo', {'text': text}), {
      'text': text,
      'calls': 1,
      'id': 1,
    });
    expect((await phone.request('explode'))['error'], isNotNull);
    expect(
      (await phone.request('echo', {'text': 'x' * 300000}))['error'],
      'Too large to send',
    );
    expect((await phone.request('echo'))['calls'], 2);
    final lost = phone.request('echo');
    phone.disconnect();
    expect((await lost)['error'], isNotNull);
  });

  test('steady traffic keeps the Wi-Fi radio awake', () async {
    final paired = await phone.pairWithLink(link());
    final net = BadNetwork(host.boundPort!);
    await net.start();
    addTearDown(net.stop);
    phone.connect(via(paired, net.port));
    await until(() => phone.connected, 'session');
    final before = net.captured.length;
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(net.captured.length - before, greaterThan(35));
  });

  test('the pointer glides when the network delivers in bursts', () async {
    final paired = await phone.pairWithLink(link());
    final net = BadNetwork(host.boundPort!)..burst = 41;
    await net.start();
    addTearDown(net.stop);
    phone.connect(via(paired, net.port));
    await until(() => phone.connected, 'session');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    sink.movedAt.clear();
    for (var i = 0; i < 100; i++) {
      phone.move(4, 1);
      await Future<void>.delayed(const Duration(milliseconds: 8));
    }
    await until(() => sink.x == 400 && sink.y == 100, 'every pixel');
    final gaps = [
      for (var i = 1; i < sink.movedAt.length; i++)
        sink.movedAt[i] - sink.movedAt[i - 1],
    ]..sort();
    // Without playback nine in ten of these would be 0 and the rest 41.
    expect(gaps[gaps.length * 95 ~/ 100], lessThan(20));
    expect(sink.movedAt.length, greaterThan(80));
    phone.move(50, 0);
    phone.click(PointerButton.left);
    await until(() => sink.log.length == 2, 'click');
    expect(sink.log.first, 'left down @450,100');
  });

  test('zoom keeps Ctrl around the wheel', () async {
    phone.connect(await phone.pairWithLink(link()));
    await until(() => phone.connected);
    phone.zoom(30);
    await until(() => sink.log.length == 2);
    expect(sink.log, ['control down', 'control up']);
    expect(sink.scrollY, -30);
  });

  test('long text survives in order', () async {
    phone.connect(await phone.pairWithLink(link()));
    await until(() => phone.connected);
    final text = List.generate(900, (i) => 'ação$i ').join();
    phone.type(text);
    String got() => sink.log.map((t) => t.substring(1, t.length - 1)).join();
    await until(() => got().length == text.length, 'all the text');
    expect(got(), text);
  });

  test(
    'garbage and replays are ignored and do not stop the receiver',
    () async {
      final paired = await phone.pairWithLink(link());
      final net = BadNetwork(host.boundPort!);
      await net.start();
      addTearDown(net.stop);
      phone.connect(via(paired, net.port));
      await until(() => phone.connected);
      phone.click(PointerButton.left);
      await until(() => sink.log.length == 2);

      final attacker = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(attacker.close);
      void attack(List<int> d) =>
          attacker.send(d, InternetAddress.loopbackIPv4, host.boundPort!);
      for (final p in [...net.captured]) {
        attack(p); // replays everything, hello included
        attack([...p]..[p.length - 1] ^= 1);
        attack(p.sublist(0, p.length ~/ 2));
      }
      final random = Random(1);
      for (var i = 0; i < 500; i++) {
        final junk = randomBytes(random.nextInt(80));
        attack(i.isEven ? junk : packet(PacketType.values[i % 5], junk));
      }
      attack('1|1|move'.codeUnits); // what used to work, and to crash, in v1
      attack('x'.codeUnits);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(sink.log.length, 2);

      phone.click(PointerButton.right);
      await until(() => sink.log.length == 4, 'control to keep working');
      expect(phone.connected, isTrue);
    },
  );

  test('an unknown phone is refused', () async {
    phone.connect(via(await phone.pairWithLink(link()), host.boundPort!));
    await until(() => phone.connected);
    final stranger = newPhone('Stranger');
    addTearDown(stranger.dispose);
    stranger.connect(phone.host!);
    await until(() => stranger.refused != null, 'refusal');
    expect(stranger.refused, ReplyStatus.notPaired);
    expect(stranger.state, LinkState.idle);
    expect(host.activeDevice, 'Phone');
  });

  group('pairing by code', () {
    FoundHost found() => FoundHost(
      publicKey: hostKey.public,
      name: 'Desk',
      os: HostOs.linux,
      address: '127.0.0.1',
      port: host.boundPort!,
    );

    test('needs both sides, which see the same 6 digits', () async {
      final pairing = await phone.pairWithCode(found());
      expect(host.pairingRequest!.code, pairing.code);
      expect(pairing.code, matches(RegExp(r'^\d{6}$')));
      host.answerPairing(true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(host.devices, isEmpty, reason: 'the phone did not confirm yet');
      phone.connect(await pairing.confirm());
      await until(() => phone.connected);
      expect(host.devices.single.name, 'Phone');
    });

    test(
      'phone first, then the PC refuses; prompts cannot be spammed',
      () async {
        final pairing = await phone.pairWithCode(found());
        final result = expectLater(
          pairing.confirm(),
          throwsA(
            isA<PairException>().having(
              (e) => e.error,
              'error',
              PairError.denied,
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        host.answerPairing(false);
        await result;
        expect(host.devices, isEmpty);
        await expectLater(
          phone.pairWithCode(found()),
          throwsA(
            isA<PairException>().having(
              (e) => e.error,
              'error',
              PairError.busy,
            ),
          ),
        );
      },
    );

    test('cancelling on the phone clears the prompt', () async {
      final pairing = await phone.pairWithCode(found());
      expect(host.pairingRequest, isNotNull);
      pairing.cancel();
      await until(() => host.pairingRequest == null, 'prompt to close');
      expect(host.devices, isEmpty);
    });
  });

  test(
    'held buttons are released when the phone vanishes, then it reconnects',
    () async {
      final paired = await phone.pairWithLink(link());
      final devices = host.devices;
      host.dispose();
      host = await startHost(
        devices: devices,
        timeout: const Duration(seconds: 1),
      );
      final net = BadNetwork(host.boundPort!);
      await net.start();
      addTearDown(net.stop);
      phone.connect(via(paired, net.port));
      await until(() => phone.connected);
      phone
        ..button(PointerButton.left, true)
        ..key(RemoteKey.shift, true);
      await until(() => sink.log.length == 2);
      net.down = true;
      await until(() => sink.log.length == 4, 'release');
      expect(sink.log.sublist(2), ['left up @0,0', 'shift up']);
      expect(host.activeDevice, isNull);
      await until(
        () => phone.state == LinkState.reconnecting,
        'the phone to notice',
      );
      net.down = false;
      await until(
        () => phone.connected && host.activeDevice != null,
        'reconnection',
      );
      phone.click(PointerButton.left);
      await until(() => sink.log.length == 6);
    },
  );

  test('a second phone takes over; a revoked one is thrown out', () async {
    phone.connect(await phone.pairWithLink(link()));
    await until(() => host.activeDevice == 'Phone');
    final other = newPhone('Tablet');
    addTearDown(other.dispose);
    other.connect(await other.pairWithLink(link()));
    await until(() => host.activeDevice == 'Tablet');
    await until(() => phone.state == LinkState.idle, 'the first phone to stop');
    expect(phone.farewell, ByeReason.replaced);

    host.removeDevice(host.devices.firstWhere((d) => d.name == 'Tablet'));
    await until(() => other.state == LinkState.idle);
    expect(other.farewell, ByeReason.revoked);
    other.connect(phone.host!);
    await until(() => other.refused == ReplyStatus.notPaired);
  });

  test('two receivers cannot share a port', () async {
    final second = await startHost(port: host.boundPort!);
    addTearDown(second.dispose);
    expect(second.listening, isFalse);
    expect(second.error, contains('${host.boundPort}'));
  });

  test('discovery finds the receiver', () async {
    final all = await discoverHosts(
      alsoAsk: ['127.0.0.1'],
      port: host.boundPort!,
      duration: const Duration(milliseconds: 300),
    ).toList();
    expect(all.first.name, 'Desk');
    expect(all.first.publicKey, hostKey.public);
  });

  test('input before connecting is ignored', () {
    newPhone()
      ..move(1, 1)
      ..click(PointerButton.left)
      ..type('x')
      ..dispose();
  });

  test('foreign QR Codes and hostile names', () {
    expect(PairingLink.tryParse('https://example.com'), isNull);
    expect(PairingLink.tryParse('remoteit://pair?v=2&k=AAAA&t=x'), isNull);
    expect(PairingLink.tryParse(''), isNull);
    expect(cleanName('a\u0000\n\u202eb'), 'ab');
    expect(cleanName('  '), 'Unknown device');
    expect(encodeName('👋' * 40).length, lessThanOrEqualTo(64));
    expect(Intent.values.length, 3);
  });
}
