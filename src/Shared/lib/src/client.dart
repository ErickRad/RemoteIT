import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'host.dart' show discoverPacket;
import 'noise.dart';
import 'wire.dart';

/// A receiver answering on the local network. Unauthenticated: only a hint of
/// where to connect, the handshake proves who is there.
class FoundHost {
  const FoundHost({
    required this.publicKey,
    required this.name,
    required this.os,
    required this.address,
    required this.port,
  });
  final Uint8List publicKey;
  final String name;
  final HostOs os;
  final String address;
  final int port;
}

/// A receiver this phone paired with.
class PairedHost {
  const PairedHost({
    required this.publicKey,
    required this.name,
    required this.os,
    required this.address,
    required this.port,
  });

  final Uint8List publicKey;
  final String name;
  final HostOs os;

  /// Last known address; connecting also broadcasts, so it may be stale.
  final String address;
  final int port;

  String get id => base64Key(publicKey);
}

String base64Key(List<int> key) =>
    key.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

enum PairError { unreachable, expiredCode, denied, busy, cancelled, network }

class PairException implements Exception {
  const PairException(this.error);
  final PairError error;
  @override
  String toString() => 'PairException: ${error.name}';
}

/// Asks the network which receivers are there.
Stream<FoundHost> discoverHosts({
  Iterable<String> alsoAsk = const [],
  int port = defaultPort,
  Duration duration = const Duration(seconds: 3),
}) async* {
  final RawDatagramSocket socket;
  try {
    socket = await _openSocket();
  } on SocketException {
    return;
  }
  final nonce = randomBytes(8);
  final question = discoverPacket(nonce);
  void ask() {
    for (final a in {'255.255.255.255', ...alsoAsk}) {
      _trySend(socket, question, a, port);
    }
  }

  final out = StreamController<FoundHost>();
  socket.listen((event) {
    if (event != RawSocketEvent.read) return;
    while (true) {
      final d = socket.receive();
      if (d == null) return;
      final parsed = parsePacket(d.data);
      if (parsed == null || parsed.$1 != PacketType.announce) continue;
      try {
        final r = ByteReader(parsed.$2);
        if (!bytesEqual(r.bytes(8), nonce)) continue;
        out.add(
          FoundHost(
            publicKey: r.bytes(32),
            os: r.pick(HostOs.values),
            name: decodeName(r.rest()),
            address: d.address.address,
            port: d.port,
          ),
        );
      } on FormatException {
        continue;
      }
    }
  }, onError: (Object _) {});
  ask();
  final repeat = Timer.periodic(
    const Duration(milliseconds: 700),
    (_) => ask(),
  );
  final end = Timer(duration, out.close);
  try {
    yield* out.stream;
  } finally {
    repeat.cancel();
    end.cancel();
    socket.close();
  }
}

Future<RawDatagramSocket> _openSocket() async {
  final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  s.broadcastEnabled = true;
  return s;
}

void _trySend(
  RawDatagramSocket socket,
  Uint8List data,
  String address,
  int port,
) {
  final ip = InternetAddress.tryParse(address);
  if (ip == null || ip.type != InternetAddressType.IPv4) return;
  try {
    socket.send(data, ip, port);
  } on SocketException {
    // That route is down; the other addresses may still work.
  }
}

class _Welcome {
  _Welcome(
    this.status,
    this.channel,
    this.os,
    this.commitment,
    this.name,
    this.address,
    this.port,
  );
  final ReplyStatus status;
  final SecureChannel channel;
  final HostOs os;
  final Uint8List commitment;
  final String name;
  final InternetAddress address;
  final int port;
}

/// One socket talking to one receiver: handshake first, then sealed messages.
class _Link {
  _Link._(this._socket);

  final RawDatagramSocket _socket;
  _Welcome? welcome;
  void Function(Uint8List packetBody)? _onReply;
  void Function(Uint8List plain)? onMessage;
  bool closed = false;

  static Future<_Link> open() async {
    final link = _Link._(await _openSocket());
    link._socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      while (!link.closed) {
        final d = link._socket.receive();
        if (d == null) return;
        link._receive(d);
      }
    }, onError: (Object _) {});
    return link;
  }

  void _receive(Datagram d) {
    final parsed = parsePacket(d.data);
    if (parsed == null) return;
    try {
      switch (parsed.$1) {
        case PacketType.reply:
          _from = d;
          _onReply?.call(parsed.$2);
        case PacketType.data:
          final w = welcome;
          if (w == null || SecureChannel.idOf(parsed.$2) != w.channel.id) {
            return;
          }
          onMessage?.call(w.channel.unwrap(parsed.$2));
        default:
          return;
      }
    } on CryptoError {
      // Forged or replayed.
    } on FormatException {
      // Malformed.
    }
  }

  late Datagram _from;

  /// Repeats the hello until an authentic reply arrives. Null on timeout.
  Future<_Welcome?> handshake({
    required KeyPair identity,
    required Uint8List remote,
    required List<int> payload,
    required Iterable<String> addresses,
    required int port,
    required Duration timeout,
  }) async {
    final noise = NoiseInitiator(
      local: identity,
      remotePublic: remote,
      prologue: prologue,
    );
    final hello = packet(PacketType.hello, noise.writeHello(payload));
    final done = Completer<_Welcome?>();
    _onReply = (body) {
      if (done.isCompleted) return;
      final (plain, keys) = noise.readReply(body);
      final r = ByteReader(plain);
      final status = r.pick(ReplyStatus.values);
      final channel = SecureChannel(r.u32(), keys);
      final os = r.pick(HostOs.values);
      done.complete(
        welcome = _Welcome(
          status,
          channel,
          os,
          r.bytes(32),
          decodeName(r.rest()),
          _from.address,
          _from.port,
        ),
      );
    };
    void say() {
      for (final a in addresses) {
        _trySend(_socket, hello, a, port);
      }
    }

    say();
    final repeat = Timer.periodic(
      const Duration(milliseconds: 400),
      (_) => say(),
    );
    final limit = Timer(timeout, () {
      if (!done.isCompleted) done.complete(null);
    });
    _abort = () {
      if (!done.isCompleted) done.complete(null);
    };
    try {
      return await done.future;
    } finally {
      _abort = null;
      repeat.cancel();
      limit.cancel();
      _onReply = null;
    }
  }

  void Function()? _abort;

  void send(List<int> message) {
    final w = welcome;
    if (w == null || closed) return;
    try {
      _socket.send(w.channel.wrap(message), w.address, w.port);
    } on SocketException {
      // Wi-Fi dropped; the client notices the silence and reconnects.
    }
  }

  void close() {
    closed = true;
    _abort?.call();
    _socket.close();
  }
}

/// Pairing without a QR Code: show [code], then [confirm] what the user says.
class CodePairing {
  CodePairing._(this._link, this.code, this._host);

  final _Link _link;
  final String code;
  final PairedHost _host;
  final _result = Completer<PairResult>();
  Timer? _repeat;

  /// Completes once both people confirmed the same code.
  Future<PairedHost> confirm({
    Duration timeout = const Duration(seconds: 60),
  }) async {
    _link.onMessage = (plain) {
      final r = ByteReader(plain);
      if (r.pick(ToClient.values) != ToClient.pairResult) return;
      final result = r.pick(PairResult.values);
      if (result != PairResult.pending && !_result.isCompleted) {
        _result.complete(result);
      }
    };
    void ask() => _link.send([ToHost.pairConfirm.index, 1]);
    ask();
    _repeat = Timer.periodic(const Duration(milliseconds: 500), (_) => ask());
    try {
      final result = await _result.future.timeout(
        timeout,
        onTimeout: () => throw const PairException(PairError.unreachable),
      );
      if (result != PairResult.accepted) {
        throw const PairException(PairError.denied);
      }
      return _host;
    } finally {
      _repeat?.cancel();
      _link.close();
    }
  }

  void cancel() {
    _repeat?.cancel();
    _link.send([ToHost.pairConfirm.index, 0]);
    _link.close();
    if (!_result.isCompleted) {
      _result.future.ignore();
      _result.completeError(const PairException(PairError.cancelled));
    }
  }
}

enum LinkState { idle, connecting, connected, reconnecting }

/// The phone side: pairs, keeps one session alive and sends input over it.
class RemoteClient extends ChangeNotifier {
  RemoteClient({
    required this.identity,
    required this.deviceName,
    this.silenceLimit = const Duration(seconds: 4),
  });

  final KeyPair identity;
  final String deviceName;
  final Duration silenceLimit;

  LinkState _state = LinkState.idle;
  LinkState get state => _state;
  bool get connected => _state == LinkState.connected;

  PairedHost? _host;
  PairedHost? get host => _host;

  /// Round trip, smoothed.
  Duration? get latency =>
      _rtt == null ? null : Duration(microseconds: _rtt!.round());

  /// Why the last session ended for good, if it did.
  ReplyStatus? refused;
  ByeReason? farewell;

  /// Failed attempts in a row, so the UI can explain instead of just spinning.
  int failedAttempts = 0;

  /// Called when the receiver answers from a new address or with a new name.
  void Function(PairedHost)? onHostChanged;

  _Link? _link;
  int _generation = 0;
  Timer? _keepAlive;
  Timer? _retransmit;
  Timer? _flushLater;
  double? _rtt;
  DateTime _heard = DateTime.now();
  final _clock = Stopwatch()..start();
  bool _disposed = false;

  // --- pairing ---------------------------------------------------------------

  Future<PairedHost> pairWithLink(PairingLink link) async {
    final w = await _greet(
      link.publicKey,
      [Intent.pairWithToken.index, ...link.token, ...encodeName(deviceName)],
      [...link.addresses, '255.255.255.255'],
      link.port,
    );
    w.$1.close();
    return _paired(link.publicKey, w.$2);
  }

  Future<CodePairing> pairWithCode(FoundHost found) async {
    final (link, w) = await _greet(
      found.publicKey,
      [Intent.pairWithCode.index, ...encodeName(deviceName)],
      [found.address],
      found.port,
    );
    final host = _paired(found.publicKey, w);
    if (w.status == ReplyStatus.ok) {
      link.close();
      throw const PairException(PairError.network);
    }
    final nonce = randomBytes(32);
    final revealed = Completer<Uint8List>();
    link.onMessage = (plain) {
      final r = ByteReader(plain);
      if (r.pick(ToClient.values) != ToClient.pairReveal) return;
      final hostNonce = r.bytes(32);
      if (revealed.isCompleted) return;
      if (bytesEqual(sha256(hostNonce), w.commitment)) {
        revealed.complete(hostNonce);
      } else {
        revealed.completeError(const PairException(PairError.denied));
      }
    };
    void ask() => link.send([ToHost.pairNonce.index, ...nonce]);
    ask();
    final repeat = Timer.periodic(
      const Duration(milliseconds: 400),
      (_) => ask(),
    );
    try {
      final hostNonce = await revealed.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => throw const PairException(PairError.unreachable),
      );
      return CodePairing._(
        link,
        pairingCode(w.channel.hash, nonce, hostNonce),
        host,
      );
    } catch (_) {
      link.close();
      rethrow;
    } finally {
      repeat.cancel();
    }
  }

  Future<(_Link, _Welcome)> _greet(
    Uint8List key,
    List<int> payload,
    Iterable<String> addresses,
    int port,
  ) async {
    final _Link link;
    try {
      link = await _Link.open();
    } on SocketException {
      throw const PairException(PairError.network);
    }
    try {
      final w = await link.handshake(
        identity: identity,
        remote: key,
        payload: payload,
        addresses: addresses,
        port: port,
        timeout: const Duration(seconds: 5),
      );
      switch (w?.status) {
        case null:
          throw const PairException(PairError.unreachable);
        case ReplyStatus.badToken || ReplyStatus.notPaired:
          throw const PairException(PairError.expiredCode);
        case ReplyStatus.busy:
          throw const PairException(PairError.busy);
        case ReplyStatus.ok || ReplyStatus.confirmCode:
          return (link, w!);
      }
    } on CryptoError {
      link.close();
      throw const PairException(PairError.network);
    } catch (_) {
      link.close();
      rethrow;
    }
  }

  PairedHost _paired(Uint8List key, _Welcome w) => PairedHost(
    publicKey: key,
    name: w.name,
    os: w.os,
    address: w.address.address,
    port: w.port,
  );

  // --- session ---------------------------------------------------------------

  /// Connects and stays connected until [disconnect], retrying as needed.
  void connect(PairedHost host) {
    _drop(sayBye: true);
    _host = host;
    refused = null;
    farewell = null;
    failedAttempts = 0;
    _set(LinkState.connecting);
    unawaited(_run(++_generation));
  }

  void disconnect() {
    _generation++;
    _drop(sayBye: true);
    _host = null;
    _set(LinkState.idle);
  }

  /// Lets go of the receiver without forgetting it; [connect] resumes.
  void suspend() {
    if (_host == null || _state == LinkState.idle) return;
    _generation++;
    _drop(sayBye: true);
    _set(LinkState.reconnecting);
  }

  Future<void> _run(int generation) async {
    bool stale() => _disposed || generation != _generation;
    while (!stale()) {
      final host = _host!;
      final startedAt = _clock.elapsed;
      _Link? link;
      _Welcome? w;
      try {
        link = await _Link.open();
        if (stale()) return link.close();
        _link = link;
        w = await link.handshake(
          identity: identity,
          remote: host.publicKey,
          payload: [Intent.connect.index, ...encodeName(deviceName)],
          addresses: {host.address, '255.255.255.255'},
          port: host.port,
          timeout: const Duration(seconds: 3),
        );
      } on SocketException {
        // No network yet.
      } on CryptoError {
        // The stored key is unusable; keep reporting it as unreachable.
      }
      if (stale()) return link?.close();
      if (w == null) {
        link?.close();
        failedAttempts++;
        notifyListeners();
        // An instant failure (airplane mode) must not become a busy loop.
        final left = const Duration(seconds: 1) - (_clock.elapsed - startedAt);
        if (left > Duration.zero) await Future<void>.delayed(left);
        continue;
      }
      if (w.status != ReplyStatus.ok) {
        link!.close();
        _link = null;
        refused = w.status;
        _set(LinkState.idle);
        return;
      }
      final now = _paired(host.publicKey, w);
      if (now.address != host.address || now.name != host.name) {
        _host = now;
        onHostChanged?.call(now);
      }
      await _session(link!, generation);
      if (stale()) return;
      if (farewell case ByeReason.replaced || ByeReason.revoked) {
        _set(LinkState.idle);
        return;
      }
      _set(LinkState.reconnecting);
    }
  }

  /// Runs until the session dies.
  Future<void> _session(_Link link, int generation) async {
    final over = Completer<void>();
    _over = over;
    _resetInput();
    _heard = DateTime.now();
    failedAttempts = 0;
    _rtt = null;
    link.onMessage = (plain) {
      _heard = DateTime.now();
      final r = ByteReader(plain);
      switch (r.pick(ToClient.values)) {
        case ToClient.ack:
          _onAck(r.u32(), r.u32());
        case ToClient.pong:
          final sample = (_clock.elapsedMicroseconds & 0xffffffff) - r.u32();
          if (sample >= 0) {
            _rtt = _rtt == null
                ? sample.toDouble()
                : _rtt! * 0.7 + sample * 0.3;
            notifyListeners();
          }
        case ToClient.bye:
          farewell = r.pick(ByeReason.values);
          if (!over.isCompleted) over.complete();
        case ToClient.pairReveal || ToClient.pairResult:
          break;
      }
    };
    void ping() => link.send(
      (ByteWriter()
            ..u8(ToHost.ping.index)
            ..u32(_clock.elapsedMicroseconds))
          .done(),
    );
    ping();
    _keepAlive = Timer.periodic(const Duration(seconds: 1), (_) {
      if (DateTime.now().difference(_heard) > silenceLimit) {
        if (!over.isCompleted) over.complete();
      } else {
        ping();
      }
    });
    _set(LinkState.connected);
    await over.future;
    if (generation == _generation) _drop(sayBye: false);
  }

  Completer<void>? _over;

  void _drop({required bool sayBye}) {
    _keepAlive?.cancel();
    _retransmit?.cancel();
    _retransmit = null;
    _flushLater?.cancel();
    _flushLater = null;
    final link = _link;
    _link = null;
    if (link != null) {
      if (sayBye) link.send([ToHost.bye.index]);
      link.close();
    }
    final over = _over;
    _over = null;
    if (over != null && !over.isCompleted) over.complete();
  }

  void _set(LinkState s) {
    _state = s;
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _generation++;
    _drop(sayBye: true);
    _disposed = true;
    super.dispose();
  }

  // --- input -----------------------------------------------------------------

  static const _minGap = Duration(milliseconds: 8);

  double _x = 0, _y = 0, _scrollX = 0, _scrollY = 0;
  int _frame = 0, _ackedFrame = 0, _firstSeq = 1;
  final _events = <StampedEvent>[];
  Duration _sentAt = Duration.zero;

  void _resetInput() {
    _x = _y = _scrollX = _scrollY = 0;
    _frame = _ackedFrame = 0;
    _firstSeq = 1;
    _events.clear();
  }

  /// Pixels; fractions add up instead of being lost.
  void move(double dx, double dy) {
    if (!connected) return;
    _x += dx;
    _y += dy;
    _changed();
  }

  /// Wheel notches; positive is right / down.
  void scroll(double dx, double dy) {
    if (!connected) return;
    _scrollX += dx;
    _scrollY += dy;
    _changed();
  }

  void button(PointerButton b, bool down) => _event(ButtonEvent(b, down));

  void click(PointerButton b) {
    button(b, true);
    button(b, false);
  }

  void key(RemoteKey k, bool down) => _event(KeyEvent(k, down));

  /// Presses [keys] in order and releases them in reverse, e.g. Ctrl+C.
  void press(List<RemoteKey> keys) {
    for (final k in keys) {
      key(k, true);
    }
    for (final k in keys.reversed) {
      key(k, false);
    }
  }

  void type(String text) => TextEvent.split(text).forEach(_event);

  void _event(InputEvent e) {
    if (!connected) return;
    _events.add((x: (_x * 256).round(), y: (_y * 256).round(), event: e));
    _frame++;
    _flush();
  }

  void _changed() {
    _frame++;
    if (_flushLater != null) return;
    final wait = _minGap - (_clock.elapsed - _sentAt);
    if (wait <= Duration.zero) {
      _flush();
    } else {
      _flushLater = Timer(wait, _flush);
    }
  }

  void _flush() {
    _flushLater?.cancel();
    _flushLater = null;
    final link = _link;
    if (link == null) return;
    _sentAt = _clock.elapsed;
    link.send(
      encodeInput(
        InputFrame(
          frame: _frame,
          x: (_x * 256).round(),
          y: (_y * 256).round(),
          scrollX: (_scrollX * 120).round(),
          scrollY: (_scrollY * 120).round(),
          firstSeq: _firstSeq,
          events: _events,
        ),
      ),
    );
    _retransmit?.cancel();
    _retransmit = Timer(
      Duration(microseconds: max(40000, ((_rtt ?? 0) * 2).round())),
      _flush,
    );
  }

  void _onAck(int frame, int seq) {
    final done = min(seq - _firstSeq + 1, _events.length);
    if (done > 0) {
      _events.removeRange(0, done);
      _firstSeq += done;
    }
    _ackedFrame = max(_ackedFrame, frame);
    if (_ackedFrame < _frame || _events.isNotEmpty) {
      // Acked but more is waiting: either it did not fit, or it is newer and
      // already on its way.
      if (done > 0 && _events.isNotEmpty) _flush();
      return;
    }
    _retransmit?.cancel();
    _retransmit = null;
  }
}
