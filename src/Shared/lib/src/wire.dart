import 'dart:convert';
import 'dart:typed_data';

import 'noise.dart';

/// Wire format. Everything after the handshake is sealed, see PROTOCOL.md.

const int defaultPort = 47800;
const int protocolVersion = 2;
const int maxPacket = 1200;
final Uint8List prologue = ascii.encode('RemoteIT/2');

enum PacketType { discover, announce, hello, reply, data }

enum HostOs { linux, windows, other }

enum Intent { connect, pairWithToken, pairWithCode }

enum ReplyStatus { ok, notPaired, badToken, confirmCode, busy }

enum ToHost { input, ping, pairNonce, pairConfirm, bye, part, partAck }

enum ToClient { ack, pong, pairReveal, pairResult, bye, part, partAck }

enum PairResult { pending, accepted, denied }

enum ByeReason { closed, replaced, revoked }

enum PointerButton { left, right, middle }

/// Logical keys. The index goes over the wire: only append.
enum RemoteKey {
  escape,
  tab,
  enter,
  backspace,
  delete,
  insert,
  space, //
  up,
  down,
  left,
  right,
  home,
  end,
  pageUp,
  pageDown,
  control,
  shift,
  alt,
  meta,
  f1,
  f2,
  f3,
  f4,
  f5,
  f6,
  f7,
  f8,
  f9,
  f10,
  f11,
  f12,
  a,
  b,
  c,
  d,
  e,
  f,
  g,
  h,
  i,
  j,
  k,
  l,
  m, //
  n,
  o,
  p,
  q,
  r,
  s,
  t,
  u,
  v,
  w,
  x,
  y,
  z,
  digit0,
  digit1,
  digit2,
  digit3,
  digit4,
  digit5,
  digit6,
  digit7,
  digit8,
  digit9,
  volumeUp,
  volumeDown,
  mute,
  playPause,
  nextTrack,
  previousTrack,
  stop,
  printScreen,
  browserBack,
  browserForward,
  brightnessUp,
  brightnessDown,

  /// All open windows; each desktop has its own shortcut for it.
  overview,
  showDesktop,
}

sealed class InputEvent {
  const InputEvent();
}

class ButtonEvent extends InputEvent {
  const ButtonEvent(this.button, this.down);
  final PointerButton button;
  final bool down;
}

class KeyEvent extends InputEvent {
  const KeyEvent(this.key, this.down);
  final RemoteKey key;
  final bool down;
}

/// Ctrl plus wheel, as one step so nothing scrolls without the Ctrl.
class ZoomEvent extends InputEvent {
  const ZoomEvent(this.amount);

  /// 1/120 of a wheel notch; positive zooms in.
  final int amount;
}

class TextEvent extends InputEvent {
  const TextEvent(this.text);
  final String text;

  static const maxBytes = 255;

  /// Splits [text] so every piece fits one event without cutting a character.
  static Iterable<TextEvent> split(String text) sync* {
    var piece = StringBuffer();
    var size = 0;
    for (final rune in text.runes) {
      final c = String.fromCharCode(rune);
      final n = utf8.encode(c).length;
      if (size + n > maxBytes) {
        yield TextEvent(piece.toString());
        piece = StringBuffer();
        size = 0;
      }
      piece.write(c);
      size += n;
    }
    if (size > 0) yield TextEvent(piece.toString());
  }
}

/// An event plus the pointer position (cumulative, 1/256 px) it happened at.
typedef StampedEvent = ({int x, int y, InputEvent event});

/// Cumulative totals, not deltas: a lost or reordered packet loses nothing,
/// because the next one carries the full state and every unacknowledged event.
class InputFrame {
  const InputFrame({
    required this.frame,
    required this.x,
    required this.y,
    required this.scrollX,
    required this.scrollY,
    required this.firstSeq,
    required this.events,
  });

  final int frame;

  /// 1/256 px.
  final int x, y;

  /// 1/120 of a wheel notch.
  final int scrollX, scrollY;
  final int firstSeq;
  final List<StampedEvent> events;
}

class ByteWriter {
  final _b = BytesBuilder();

  int get length => _b.length;
  void u8(int v) => _b.addByte(v);
  void u32(int v) =>
      _b.add((ByteData(4)..setUint32(0, v & 0xffffffff)).buffer.asUint8List());
  void bytes(List<int> v) => _b.add(v);
  Uint8List done() => _b.toBytes();
}

class ByteReader {
  ByteReader(this._d, [this._at = 0]);
  final Uint8List _d;
  int _at;

  Uint8List bytes(int n) {
    if (_at + n > _d.length) throw const FormatException('packet too short');
    return _d.sublist(_at, _at += n);
  }

  int u8() => bytes(1)[0];
  int u32() => ByteData.sublistView(bytes(4)).getUint32(0);
  int i32() => u32().toSigned(32);
  bool flag() => u8() != 0;
  Uint8List rest() => bytes(_d.length - _at);
  T pick<T>(List<T> values) {
    final i = u8();
    if (i >= values.length) throw FormatException('unknown $T $i');
    return values[i];
  }
}

Uint8List packet(PacketType type, List<int> body) =>
    Uint8List.fromList([0x52, 0x49, protocolVersion, type.index, ...body]);

/// Returns null for anything that is not a packet of this protocol version.
(PacketType, Uint8List)? parsePacket(Uint8List d) {
  if (d.length < 4 || d[0] != 0x52 || d[1] != 0x49) return null;
  if (d[2] != protocolVersion || d[3] >= PacketType.values.length) return null;
  return (PacketType.values[d[3]], d.sublist(4));
}

Uint8List encodeInput(InputFrame f) {
  final w = ByteWriter()
    ..u8(ToHost.input.index)
    ..u32(f.frame)
    ..u32(f.x)
    ..u32(f.y)
    ..u32(f.scrollX)
    ..u32(f.scrollY)
    ..u32(f.firstSeq);
  var count = 0;
  final events = ByteWriter();
  for (final e in f.events) {
    final one = ByteWriter()
      ..u32(e.x)
      ..u32(e.y);
    switch (e.event) {
      case ButtonEvent(:final button, :final down):
        one
          ..u8(0)
          ..u8(button.index)
          ..u8(down ? 1 : 0);
      case KeyEvent(:final key, :final down):
        one
          ..u8(1)
          ..u8(key.index)
          ..u8(down ? 1 : 0);
      case TextEvent(:final text):
        final t = utf8.encode(text);
        one
          ..u8(2)
          ..u8(t.length)
          ..bytes(t);
      case ZoomEvent(:final amount):
        one
          ..u8(3)
          ..u32(amount);
    }
    // What does not fit goes out once the first ones are acknowledged.
    if (count == 255 || events.length + one.length > maxPacket - 100) break;
    events.bytes(one.done());
    count++;
  }
  return (w
        ..u8(count)
        ..bytes(events.done()))
      .done();
}

InputFrame decodeInput(ByteReader r) {
  final frame = r.u32();
  final x = r.i32(), y = r.i32(), sx = r.i32(), sy = r.i32();
  final firstSeq = r.u32();
  final count = r.u8();
  return InputFrame(
    frame: frame,
    x: x,
    y: y,
    scrollX: sx,
    scrollY: sy,
    firstSeq: firstSeq,
    events: [
      for (var n = 0; n < count; n++)
        (
          x: r.i32(),
          y: r.i32(),
          event: switch (r.u8()) {
            0 => ButtonEvent(r.pick(PointerButton.values), r.flag()),
            1 => KeyEvent(r.pick(RemoteKey.values), r.flag()),
            2 => TextEvent(utf8.decode(r.bytes(r.u8()))),
            3 => ZoomEvent(r.i32()),
            final t => throw FormatException('unknown event $t'),
          },
        ),
    ],
  );
}

/// Names come from other devices and are shown on screen.
String cleanName(String raw, {String fallback = 'Unknown device'}) {
  final name = raw
      .replaceAll(RegExp(r'[\p{C}\p{Zl}\p{Zp}]', unicode: true), '')
      .trim();
  if (name.isEmpty) return fallback;
  return String.fromCharCodes(name.runes.take(40));
}

Uint8List encodeName(String name) {
  var runes = name.runes.toList();
  while (utf8.encode(String.fromCharCodes(runes)).length > 64) {
    runes = runes.sublist(0, runes.length - 1);
  }
  return utf8.encode(String.fromCharCodes(runes));
}

String decodeName(List<int> b) =>
    cleanName(utf8.decode(b, allowMalformed: true));

/// The 6 digits both screens show. The host commits to its nonce before seeing
/// the client's, so nobody in the middle can search for a matching code.
String pairingCode(List<int> handshakeHash, List<int> client, List<int> host) {
  final d = sha256([
    ...ascii.encode('RemoteIT code'),
    ...handshakeHash,
    ...client,
    ...host,
  ]);
  final n = ByteData.sublistView(d).getUint32(0) % 1000000;
  return n.toString().padLeft(6, '0');
}

/// What the receiver's QR Code carries.
class PairingLink {
  const PairingLink({
    required this.publicKey,
    required this.token,
    required this.addresses,
    required this.port,
    required this.name,
  });

  final Uint8List publicKey;
  final Uint8List token;
  final List<String> addresses;
  final int port;
  final String name;

  static const tokenLength = 16;

  @override
  String toString() => Uri(
    scheme: 'remoteit',
    host: 'pair',
    queryParameters: {
      'v': '$protocolVersion',
      'k': base64Url.encode(publicKey),
      't': base64Url.encode(token),
      'a': addresses.join(','),
      'p': '$port',
      'n': name,
    },
  ).toString();

  static PairingLink? tryParse(String text) {
    try {
      final uri = Uri.parse(text);
      final q = uri.queryParameters;
      if (uri.scheme != 'remoteit' || uri.host != 'pair') return null;
      if (q['v'] != '$protocolVersion') return null;
      final key = base64Url.decode(q['k']!);
      final token = base64Url.decode(q['t']!);
      final port = int.parse(q['p']!);
      if (key.length != 32 || token.length != tokenLength) return null;
      if (port < 1 || port > 65535) return null;
      return PairingLink(
        publicKey: key,
        token: token,
        addresses: q['a']!.split(',').where((a) => a.isNotEmpty).toList(),
        port: port,
        name: cleanName(q['n'] ?? ''),
      );
    } catch (_) {
      return null; // any other QR Code in the world
    }
  }
}

/// One end of an established session: seals, opens and rejects replays.
class SecureChannel {
  SecureChannel(this.id, this._keys);

  final int id;
  final NoiseKeys _keys;
  int _sendCounter = 0;
  int _highest = -1;
  int _window = 0;

  Uint8List get hash => _keys.hash;

  static int idOf(Uint8List body) => ByteReader(body).u32();

  Uint8List wrap(List<int> message) {
    final n = _sendCounter++;
    final head = Uint8List(12);
    head.buffer.asByteData()
      ..setUint32(0, id)
      ..setUint64(4, n);
    return packet(PacketType.data, [
      ...head,
      ...seal(_keys.send, n, message, ad: head),
    ]);
  }

  /// Throws [CryptoError] for forged, replayed or too old packets.
  Uint8List unwrap(Uint8List body) {
    if (body.length < 12) throw const CryptoError('too short');
    final head = body.sublist(0, 12);
    final n = head.buffer.asByteData().getUint64(4);
    if (n < 0) throw const CryptoError('bad counter');
    final age = _highest - n;
    if (age >= 63 || (age >= 0 && (_window >> age) & 1 == 1)) {
      throw const CryptoError('replayed');
    }
    final plain = open(_keys.receive, n, body.sublist(12), ad: head);
    if (age < 0) {
      _window = -age >= 63 ? 1 : ((_window << -age) | 1) & 0x7fffffffffffffff;
      _highest = n;
    } else {
      _window |= 1 << age;
    }
    return plain;
  }
}
