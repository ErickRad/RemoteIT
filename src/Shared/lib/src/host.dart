import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'noise.dart';
import 'wire.dart';

/// What the receiver does with the commands it accepts.
abstract interface class InputSink {
  void move(int dx, int dy);

  /// 1/120 of a wheel notch; positive is right / down.
  void scroll(int dx, int dy);
  void button(PointerButton button, bool down);
  void key(RemoteKey key, bool down);
  void text(String text);
}

class PairedDevice {
  const PairedDevice({
    required this.publicKey,
    required this.name,
    required this.pairedAt,
    this.lastSeen,
  });

  final Uint8List publicKey;
  final String name;
  final DateTime pairedAt;
  final DateTime? lastSeen;

  PairedDevice copyWith({String? name, DateTime? lastSeen}) => PairedDevice(
    publicKey: publicKey,
    name: name ?? this.name,
    pairedAt: pairedAt,
    lastSeen: lastSeen ?? this.lastSeen,
  );
}

/// A phone without a QR Code asking to pair; both screens show [code].
class PairingRequest {
  const PairingRequest({required this.deviceName, required this.code});
  final String deviceName;
  final String code;
}

class _Session {
  _Session(this.channel, this.peer, this.name, this.address, this.port);

  final SecureChannel channel;
  final Uint8List peer;
  final String name;
  InternetAddress address;
  int port;
  DateTime seen = DateTime.now();

  // Input state: totals already applied and the next event expected.
  int frame = 0, x = 0, y = 0, scrollX = 0, scrollY = 0;
  int remainderX = 0, remainderY = 0;
  int nextSeq = 1;
  final buttons = <PointerButton>{};
  final keys = <RemoteKey>{};

  // Pairing by code; null once the device is authorized.
  _CodePairing? pairing;
}

class _CodePairing {
  final hostNonce = randomBytes(32);
  Uint8List? clientNonce;
  bool clientConfirmed = false;
  bool hostConfirmed = false;
  PairResult result = PairResult.pending;
}

/// The receiver side: answers discovery, pairs phones and turns their
/// commands into calls on an [InputSink].
class RemoteHost extends ChangeNotifier {
  RemoteHost({
    required this.identity,
    required this.name,
    required this.os,
    required this.sink,
    required Iterable<PairedDevice> devices,
    this.onDevicesChanged,
    this.port = defaultPort,
    this.sessionTimeout = const Duration(seconds: 6),
    this.pairingTimeout = const Duration(seconds: 60),
  }) : _devices = [...devices];

  final KeyPair identity;
  final String name;
  final HostOs os;
  final InputSink sink;
  final void Function(List<PairedDevice>)? onDevicesChanged;
  final int port;
  final Duration sessionTimeout;
  final Duration pairingTimeout;

  final List<PairedDevice> _devices;
  final _sessions = <int, _Session>{};
  final _replies = <String, (Uint8List, Uint8List, DateTime)>{};
  final _budget = _RateLimiter();
  RawDatagramSocket? _socket;
  Timer? _tick;
  _Session? _active;
  _Session? _asking;
  DateTime _promptAfter = DateTime(0);
  bool _disposed = false;
  Uint8List _token = randomBytes(PairingLink.tokenLength);
  DateTime _tokenAt = DateTime.now();

  List<String> addresses = const [];

  /// Why the receiver is not listening, or null when it is.
  String? error;

  bool get listening => _socket != null;
  int? get boundPort => _socket?.port;
  List<PairedDevice> get devices => List.unmodifiable(_devices);
  String? get activeDevice => _active?.name;

  PairingRequest? get pairingRequest {
    final s = _asking;
    final nonce = s?.pairing?.clientNonce;
    if (s == null || nonce == null) return null;
    return PairingRequest(
      deviceName: s.name,
      code: pairingCode(s.channel.hash, nonce, s.pairing!.hostNonce),
    );
  }

  PairingLink get pairingLink => PairingLink(
    publicKey: identity.public,
    token: _token,
    addresses: addresses.take(4).toList(),
    port: boundPort ?? port,
    name: name,
  );

  Future<void> start() async {
    if (_socket != null) return;
    try {
      // Exclusive bind: a second receiver must fail loudly, not steal packets.
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: false,
      );
      _socket = socket;
      error = null;
      socket.listen(
        (event) {
          if (event == RawSocketEvent.read) _drain(socket);
        },
        // Windows reports ICMP "port unreachable" here; the socket is fine.
        onError: (Object _) {},
        onDone: () {
          if (_socket != socket) return;
          _socket = null;
          error = 'The network connection was closed.';
          notifyListeners();
        },
      );
    } on SocketException catch (e) {
      error =
          'Could not open UDP port $port. Is another RemoteIT Receiver running? (${e.osError?.message ?? e.message})';
    }
    _tick ??= Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _sweep(),
    );
    await refreshAddresses();
    notifyListeners();
  }

  Future<void> refreshAddresses() async {
    try {
      final virtual = RegExp(
        r'^(docker|br-|veth|virbr|vmnet|vEthernet|vbox)',
        caseSensitive: false,
      );
      final all = await NetworkInterface.list(type: InternetAddressType.IPv4);
      all.sort(
        (a, b) =>
            (virtual.hasMatch(a.name) ? 1 : 0) -
            (virtual.hasMatch(b.name) ? 1 : 0),
      );
      final found = [
        for (final i in all)
          for (final a in i.addresses) a.address,
      ];
      if (!listEquals(found, addresses)) {
        addresses = found;
        notifyListeners();
      }
    } on SocketException {
      // Keep the last known list; the next refresh tries again.
    }
  }

  void stop() {
    _end(_active, ByeReason.closed);
    _tick?.cancel();
    _tick = null;
    final socket = _socket;
    _socket = null;
    socket?.close();
    _sessions.clear();
    _replies.clear();
    _asking = null;
    notifyListeners();
  }

  @override
  void dispose() {
    stop();
    _disposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  void removeDevice(PairedDevice device) {
    _devices.removeWhere((d) => bytesEqual(d.publicKey, device.publicKey));
    // A cached "welcome" must not outlive the authorization behind it.
    _replies.clear();
    for (final s in _sessions.values.toList()) {
      if (bytesEqual(s.peer, device.publicKey)) _end(s, ByeReason.revoked);
    }
    onDevicesChanged?.call(devices);
    notifyListeners();
  }

  void answerPairing(bool accept) {
    final s = _asking;
    final p = s?.pairing;
    if (s == null || p == null) return;
    if (accept) {
      p.hostConfirmed = true;
      _settlePairing(s);
    } else {
      p.result = PairResult.denied;
      // Somebody who was just refused cannot flood the screen with prompts.
      _promptAfter = DateTime.now().add(const Duration(seconds: 10));
    }
    _asking = null;
    _send(s, [ToClient.pairResult.index, p.result.index]);
    notifyListeners();
  }

  void renewToken() {
    _token = randomBytes(PairingLink.tokenLength);
    _tokenAt = DateTime.now();
    notifyListeners();
  }

  // --- network ---------------------------------------------------------------

  void _drain(RawDatagramSocket socket) {
    while (true) {
      final d = socket.receive();
      if (d == null) return;
      try {
        _handle(d);
      } on CryptoError {
        // Not ours, forged or replayed: say nothing.
      } on FormatException {
        // Malformed: never let one packet stop the receiver.
      }
    }
  }

  void _handle(Datagram d) {
    final parsed = parsePacket(d.data);
    if (parsed == null) return;
    final (type, body) = parsed;
    switch (type) {
      case PacketType.discover:
        // The answer is never larger than the question (no amplification).
        if (body.length < 120) return;
        _sendTo(
          packet(PacketType.announce, [
            ...body.sublist(0, 8),
            ...identity.public,
            os.index,
            ...encodeName(name),
          ]),
          d.address,
          d.port,
        );
      case PacketType.hello:
        _onHello(body, d.address, d.port);
      case PacketType.data:
        final s = _sessions[SecureChannel.idOf(body)];
        if (s == null) return;
        final plain = s.channel.unwrap(body);
        s
          ..address = d.address
          ..port = d.port
          ..seen = DateTime.now();
        _onMessage(s, plain);
      case PacketType.announce || PacketType.reply:
        return;
    }
  }

  void _onHello(Uint8List body, InternetAddress address, int port) {
    final id = String.fromCharCodes(body.take(32));
    final cached = _replies[id];
    if (cached != null) {
      // The phone repeats its hello until it hears back.
      if (bytesEqual(cached.$1, body)) _sendTo(cached.$2, address, port);
      return;
    }
    if (!_budget.allow(address)) return;

    final noise = NoiseResponder(local: identity, prologue: prologue);
    final r = ByteReader(noise.readHello(body));
    final intent = r.pick(Intent.values);
    final token = intent == Intent.pairWithToken
        ? r.bytes(PairingLink.tokenLength)
        : null;
    final deviceName = decodeName(r.rest());
    final known = _indexOf(noise.remotePublic) >= 0;

    final ReplyStatus status;
    switch (intent) {
      case Intent.connect:
        status = known ? ReplyStatus.ok : ReplyStatus.notPaired;
      case Intent.pairWithToken:
        if (bytesEqual(token!, _token)) {
          _authorize(noise.remotePublic, deviceName);
          renewToken(); // single use
          status = ReplyStatus.ok;
        } else {
          status = ReplyStatus.badToken;
        }
      case Intent.pairWithCode:
        final tooSoon = DateTime.now().isBefore(_promptAfter);
        status = _asking != null || tooSoon
            ? ReplyStatus.busy
            : ReplyStatus.confirmCode;
    }

    final accepted =
        status == ReplyStatus.ok || status == ReplyStatus.confirmCode;
    var sessionId = 0;
    while (sessionId == 0 || _sessions.containsKey(sessionId)) {
      sessionId = ByteData.sublistView(randomBytes(4)).getUint32(0);
    }
    final pairing = status == ReplyStatus.confirmCode ? _CodePairing() : null;
    final payload = ByteWriter()
      ..u8(status.index)
      ..u32(sessionId)
      ..u8(os.index)
      ..bytes(pairing == null ? Uint8List(32) : sha256(pairing.hostNonce))
      ..bytes(encodeName(name));
    final (message, keys) = noise.writeReply(payload.done());
    final reply = packet(PacketType.reply, message);
    _replies[id] = (body, reply, DateTime.now());
    if (accepted) {
      _sessions[sessionId] = _Session(
        SecureChannel(sessionId, keys),
        noise.remotePublic,
        deviceName,
        address,
        port,
      )..pairing = pairing;
    }
    _sendTo(reply, address, port);
  }

  void _onMessage(_Session s, Uint8List plain) {
    final r = ByteReader(plain);
    final type = r.pick(ToHost.values);
    final pairing = s.pairing;
    if (pairing != null) {
      _onPairing(s, pairing, type, r);
      return;
    }
    switch (type) {
      case ToHost.input:
        final frame = decodeInput(r);
        _activate(s);
        _apply(s, frame);
        _send(
          s,
          (ByteWriter()
                ..u8(ToClient.ack.index)
                ..u32(s.frame)
                ..u32(s.nextSeq - 1))
              .done(),
        );
      case ToHost.ping:
        final id = r.u32();
        _activate(s);
        _send(
          s,
          (ByteWriter()
                ..u8(ToClient.pong.index)
                ..u32(id))
              .done(),
        );
      case ToHost.bye:
        _end(s, null);
      case ToHost.pairNonce:
        return;
      case ToHost.pairConfirm:
        // The phone has not heard the result of the pairing yet.
        _send(s, [ToClient.pairResult.index, PairResult.accepted.index]);
    }
  }

  void _onPairing(_Session s, _CodePairing p, ToHost type, ByteReader r) {
    switch (type) {
      case ToHost.pairNonce:
        final nonce = r.bytes(32);
        if (p.clientNonce == null) {
          if (_asking != null) return;
          p.clientNonce = nonce;
          _asking = s;
          notifyListeners();
        }
        // First nonce wins: it fixed the code shown on this screen.
        _send(s, [ToClient.pairReveal.index, ...p.hostNonce]);
      case ToHost.pairConfirm:
        if (p.clientNonce == null) return;
        if (!r.flag()) {
          _end(s, null);
          return;
        }
        p.clientConfirmed = true;
        _settlePairing(s);
        _send(s, [ToClient.pairResult.index, p.result.index]);
      case ToHost.bye:
        _end(s, null);
      case ToHost.input || ToHost.ping:
        return; // not authorized
    }
  }

  void _settlePairing(_Session s) {
    final p = s.pairing!;
    if (!p.clientConfirmed || !p.hostConfirmed) return;
    p.result = PairResult.accepted;
    s.pairing = null;
    _authorize(s.peer, s.name);
  }

  // --- sessions --------------------------------------------------------------

  int _indexOf(List<int> key) =>
      _devices.indexWhere((d) => bytesEqual(d.publicKey, key));

  void _authorize(Uint8List key, String name) {
    final i = _indexOf(key);
    if (i >= 0) {
      _devices[i] = _devices[i].copyWith(name: name);
    } else {
      _devices.add(
        PairedDevice(publicKey: key, name: name, pairedAt: DateTime.now()),
      );
    }
    onDevicesChanged?.call(devices);
    notifyListeners();
  }

  /// Only a packet that proves the session keys takes control, so a replayed
  /// hello cannot disconnect anybody.
  void _activate(_Session s) {
    if (identical(_active, s)) return;
    _end(_active, ByeReason.replaced);
    _active = s;
    final i = _indexOf(s.peer);
    if (i >= 0) {
      _devices[i] = _devices[i].copyWith(
        name: s.name,
        lastSeen: DateTime.now(),
      );
      onDevicesChanged?.call(devices);
    }
    notifyListeners();
  }

  void _end(_Session? s, ByeReason? tell) {
    if (s == null) return;
    if (tell != null) _send(s, [ToClient.bye.index, tell.index]);
    _sessions.remove(s.channel.id);
    for (final b in s.buttons) {
      sink.button(b, false);
    }
    for (final k in s.keys) {
      sink.key(k, false);
    }
    s.buttons.clear();
    s.keys.clear();
    if (identical(_active, s)) _active = null;
    if (identical(_asking, s)) _asking = null;
    notifyListeners();
  }

  void _sweep() {
    final now = DateTime.now();
    for (final s in _sessions.values.toList()) {
      final limit = s.pairing != null ? pairingTimeout : sessionTimeout;
      if (now.difference(s.seen) > limit) _end(s, null);
    }
    _replies.removeWhere((_, v) => now.difference(v.$3).inSeconds > 30);
    if (now.difference(_tokenAt).inMinutes >= 5) renewToken();
    if (_tickCount++ % 20 == 0) unawaited(refreshAddresses());
  }

  int _tickCount = 1;

  // --- input -----------------------------------------------------------------

  void _apply(_Session s, InputFrame f) {
    for (var i = 0; i < f.events.length; i++) {
      if (f.firstSeq + i != s.nextSeq) continue; // seen before, or a gap
      s.nextSeq++;
      final e = f.events[i];
      _moveTo(s, e.x, e.y);
      switch (e.event) {
        case ButtonEvent(:final button, :final down):
          if (down ? s.buttons.add(button) : s.buttons.remove(button)) {
            sink.button(button, down);
          }
        case KeyEvent(:final key, :final down):
          // A repeated key-down is how a held key repeats.
          if (down) s.keys.add(key);
          if (down || s.keys.remove(key)) sink.key(key, down);
        case TextEvent(:final text):
          sink.text(text);
      }
    }
    if (f.frame <= s.frame) return; // overtaken by a newer frame
    s.frame = f.frame;
    _moveTo(s, f.x, f.y);
    final dx = (f.scrollX - s.scrollX).toSigned(32);
    final dy = (f.scrollY - s.scrollY).toSigned(32);
    s.scrollX = f.scrollX;
    s.scrollY = f.scrollY;
    if (dx != 0 || dy != 0) sink.scroll(dx, dy);
  }

  void _moveTo(_Session s, int x, int y) {
    s.remainderX += (x - s.x).toSigned(32);
    s.remainderY += (y - s.y).toSigned(32);
    s.x = x;
    s.y = y;
    final dx = s.remainderX ~/ 256, dy = s.remainderY ~/ 256;
    s.remainderX -= dx * 256;
    s.remainderY -= dy * 256;
    if (dx != 0 || dy != 0) sink.move(dx, dy);
  }

  void _send(_Session s, List<int> message) =>
      _sendTo(s.channel.wrap(message), s.address, s.port);

  void _sendTo(Uint8List data, InternetAddress address, int port) {
    try {
      _socket?.send(data, address, port);
    } on SocketException {
      // The network went away; timeouts take care of the session.
    }
  }
}

/// Handshakes cost CPU, so strangers only get a few per second.
class _RateLimiter {
  final _perAddress = <String, int>{};
  int _total = 0;
  DateTime _window = DateTime.now();

  bool allow(InternetAddress address) {
    final now = DateTime.now();
    if (now.difference(_window).inMilliseconds.abs() > 1000) {
      _window = now;
      _total = 0;
      _perAddress.clear();
    }
    final n = _perAddress[address.address] ?? 0;
    if (n >= 5 || _total >= 40) return false;
    _perAddress[address.address] = n + 1;
    _total++;
    return true;
  }
}

/// Shared by discovery and tests.
Uint8List discoverPacket(List<int> nonce) => packet(PacketType.discover, [
  ...nonce,
  ...Uint8List(max(0, 120 - nonce.length)),
]);
