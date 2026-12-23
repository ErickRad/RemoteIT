import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:remoteit_shared/keyboard_layout.dart';
import 'package:remoteit_shared/protocol.dart';

import 'platform.dart';

enum BluetoothState { off, unsupported, denied, ready, connecting, connected }

/// What [BluetoothRemote] needs from the phone, so tests can stand in for it.
abstract interface class BluetoothPort {
  void listen(
    void Function(String state, String? name, String? address)? listener,
  );
  Future<void> start();
  Future<void> stop();
  Future<void> connect(String address);

  /// False when the phone could not take the report.
  Future<bool> send(int id, Uint8List data);

  /// Whether the computer takes wheels in 1/120 notch: vertical, horizontal.
  Future<List<bool>> fineWheels();
}

class PhoneBluetooth implements BluetoothPort {
  @override
  void listen(void Function(String, String?, String?)? listener) =>
      Device.onBluetooth = listener;
  @override
  Future<void> start() => Device.bluetooth('start');
  @override
  Future<void> stop() => Device.bluetooth('stop');
  @override
  Future<void> connect(String address) => Device.bluetooth('connect', address);
  @override
  Future<bool> send(int id, Uint8List data) async =>
      await Device.bluetooth<bool>('send', {'id': id, 'data': data}) ?? false;
  @override
  Future<List<bool>> fineWheels() async =>
      (await Device.bluetooth<List<Object?>>('wheels'))?.cast<bool>() ??
      const [false, false];
}

/// The phone as a Bluetooth mouse and keyboard. No program on the computer, so
/// nothing but input works, and the text layout has to be told.
class BluetoothRemote extends Remote {
  BluetoothRemote(this._port, {required this.layout}) {
    _port.listen(_onState);
  }

  final BluetoothPort _port;

  /// The keyboard layout of the computer.
  KeyboardLayout Function() layout;

  static const _mouse = 1, _keyboard = 2, _media = 3;

  /// One report each; movement only takes every other turn. That is what good
  /// Bluetooth mice do, and more would fill the phone's queue and become lag.
  static const _gap = Duration(milliseconds: 4);

  BluetoothState bluetooth = BluetoothState.off;
  LinkState _state = LinkState.idle;
  String _name = '';
  String? _address;
  bool _used = false;

  @override
  LinkState get state => _state;
  @override
  String get name => _name;
  @override
  HostOs? get os => null;
  @override
  final ValueNotifier<int?> latency = ValueNotifier(null);
  @override
  bool get hasServices => false;

  /// Makes this phone a mouse that computers can pair with.
  Future<void> start() {
    _used = true;
    return _port.start();
  }

  Future<void> connect(String address, String name) {
    _address = address;
    _name = name;
    _set(LinkState.connecting);
    return _port.connect(address);
  }

  @override
  void disconnect() {
    _used = false;
    _address = null;
    _clear();
    _state = LinkState.idle;
    bluetooth = BluetoothState.off;
    unawaited(_port.stop());
    notifyListeners();
  }

  void retry() {
    _set(LinkState.reconnecting);
    unawaited(resume());
  }

  Future<void> resume() async {
    if (!_used) return;
    await _port.start();
    if (_address case final a?) await _port.connect(a);
  }

  void _set(LinkState s) {
    _state = s;
    notifyListeners();
  }

  void _onState(String state, String? name, String? address) {
    if (!_used) return;
    bluetooth = BluetoothState.values.asNameMap()[state] ?? BluetoothState.off;
    if (bluetooth == BluetoothState.connected) {
      _address = address;
      _name = name ?? 'Computer';
      _clear();
      unawaited(_learnWheels());
      _state = LinkState.connected;
    } else if (_state == LinkState.connected) {
      _clear();
      _state = LinkState.reconnecting;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _port.listen(null);
    _clear();
    if (_used) unawaited(_port.stop());
    latency.dispose();
    super.dispose();
  }

  // --- input -----------------------------------------------------------------

  double _x = 0, _y = 0, _wheelX = 0, _wheelY = 0, _zoom = 0;
  int _buttons = 0;
  final _modifiers = <int>{};
  final _keys = <int>[];
  final _queue = Queue<(int, Uint8List)>();
  Timer? _pump;
  bool _sending = false;
  List<bool> _fine = const [false, false];

  /// The computer says it while it connects, or a little later.
  Future<void> _learnWheels() async {
    for (final wait in const [0, 500, 2000]) {
      await Future<void>.delayed(Duration(milliseconds: wait));
      if (!connected) return;
      _fine = await _port.fineWheels();
    }
  }

  void _clear() {
    _x = _y = _wheelX = _wheelY = _zoom = 0;
    _buttons = 0;
    _modifiers.clear();
    _keys.clear();
    _queue.clear();
    _pump?.cancel();
    _pump = null;
  }

  @override
  void move(double dx, double dy) {
    if (!connected) return;
    _x += dx;
    _y += dy;
    _wake();
  }

  @override
  void scroll(double dx, double dy) {
    if (!connected) return;
    _wheelX += dx;
    _wheelY -= dy; // a mouse wheel counts up as positive
    _wake();
  }

  @override
  void zoom(int amount) {
    if (!connected) return;
    final unit = _fine[0] ? 120 : 1;
    _zoom += amount / 120;
    final steps = (_zoom * unit).truncate();
    if (steps == 0) return;
    _zoom -= steps / unit;
    final held = _modifiers.contains(0xe0);
    if (!held) key(RemoteKey.control, true);
    _takeMovement();
    _queue.add((_mouse, _mouseReport(0, 0, steps, 0)));
    if (!held) key(RemoteKey.control, false);
    _wake();
  }

  @override
  void button(PointerButton b, bool down) {
    if (!connected) return;
    _takeMovement(); // the click belongs where the pointer already is
    final bit = 1 << b.index;
    _buttons = down ? _buttons | bit : _buttons & ~bit;
    _queue.add((_mouse, _mouseReport(0, 0, 0, 0)));
    _wake();
  }

  @override
  void key(RemoteKey k, bool down) {
    if (!connected) return;
    if (_mediaKeys[k] case final usage?) {
      _add(_media, [
        if (down) ...[usage & 0xff, usage >> 8] else ...[0, 0],
      ]);
      return;
    }
    // Every desktop reacts to this one in its own way; none has an "overview".
    final code = k == RemoteKey.overview ? 0xe3 : usages[k];
    if (k == RemoteKey.showDesktop) {
      if (down) press(const [RemoteKey.meta, RemoteKey.d]);
      return;
    }
    if (code == null) return;
    _usage(code, down);
  }

  void _usage(int code, bool down) {
    if (code >= 0xe0) {
      down ? _modifiers.add(code) : _modifiers.remove(code);
    } else if (!down) {
      _keys.remove(code);
    } else if (!_keys.contains(code)) {
      if (_keys.length == 6) return; // all a keyboard report holds
      _keys.add(code);
    }
    _add(_keyboard, [
      _modifiers.fold(0, (bits, m) => bits | 1 << (m - 0xe0)),
      0,
      for (var i = 0; i < 6; i++) i < _keys.length ? _keys[i] : 0,
    ]);
  }

  @override
  void type(String text) {
    if (!connected) return;
    for (final rune in text.runes) {
      for (final s
          in layout().strokesFor(String.fromCharCode(rune)) ??
              const <Stroke>[]) {
        final code = _fromEvdev[s.code];
        if (code == null) continue;
        if (s.shift) _usage(0xe1, true);
        if (s.altGr) _usage(0xe6, true);
        _usage(code, true);
        _usage(code, false);
        if (s.altGr) _usage(0xe6, false);
        if (s.shift) _usage(0xe1, false);
      }
    }
  }

  @override
  Future<Map<String, dynamic>> request(
    String what, [
    Map<String, Object?> arguments = const {},
  ]) async => const {'error': 'Not available over Bluetooth'};

  void _add(int id, List<int> data) {
    _takeMovement();
    _queue.add((id, Uint8List.fromList(data)));
    _wake();
  }

  Uint8List _mouseReport(int x, int y, int wheel, int pan) {
    final r = ByteData(9)
      ..setUint8(0, _buttons)
      ..setInt16(1, x, Endian.little)
      ..setInt16(3, y, Endian.little)
      ..setInt16(5, wheel, Endian.little)
      ..setInt16(7, pan, Endian.little);
    return r.buffer.asUint8List();
  }

  /// Turns the movement so far into a report; fractions stay for the next one.
  void _takeMovement() {
    int take(double v) => v.truncate().clamp(-32767, 32767);
    final x = take(_x), y = take(_y);
    final unitY = _fine[0] ? 120 : 1, unitX = _fine[1] ? 120 : 1;
    final wheel = take(_wheelY * unitY), pan = take(_wheelX * unitX);
    if (x == 0 && y == 0 && wheel == 0 && pan == 0) return;
    _x -= x;
    _y -= y;
    _wheelY -= wheel / unitY;
    _wheelX -= pan / unitX;
    _queue.add((_mouse, _mouseReport(x, y, wheel, pan)));
  }

  void _wake() {
    if (_pump != null) return;
    unawaited(_send());
    _pump = Timer.periodic(_gap, (_) => _send());
  }

  Future<void> _send() async {
    if (_sending) return;
    if (_queue.isEmpty) {
      if (_pump?.tick.isOdd ?? false) return;
      _takeMovement();
    }
    if (_queue.isEmpty) {
      _pump?.cancel();
      _pump = null;
      return;
    }
    _sending = true;
    final (id, data) = _queue.removeFirst();
    final ok = await _port.send(id, data);
    _sending = false;
    if (!ok && connected) _queue.addFirst((id, data)); // try again next time
  }

  // --- key codes, from the USB HID usage tables --------------------------------

  @visibleForTesting
  static final usages = {
    for (var i = 0; i < 26; i++) RemoteKey.values[RemoteKey.a.index + i]: 4 + i,
    for (var i = 1; i < 10; i++)
      RemoteKey.values[RemoteKey.digit0.index + i]: 0x1d + i,
    RemoteKey.digit0: 0x27,
    for (var i = 0; i < 12; i++)
      RemoteKey.values[RemoteKey.f1.index + i]: 0x3a + i,
    RemoteKey.enter: 0x28, RemoteKey.escape: 0x29, RemoteKey.backspace: 0x2a, //
    RemoteKey.tab: 0x2b, RemoteKey.space: 0x2c, RemoteKey.printScreen: 0x46,
    RemoteKey.insert: 0x49, RemoteKey.home: 0x4a, RemoteKey.pageUp: 0x4b,
    RemoteKey.delete: 0x4c, RemoteKey.end: 0x4d, RemoteKey.pageDown: 0x4e,
    RemoteKey.right: 0x4f, RemoteKey.left: 0x50, RemoteKey.down: 0x51,
    RemoteKey.up: 0x52,
    RemoteKey.control: 0xe0, RemoteKey.shift: 0xe1, RemoteKey.alt: 0xe2,
    RemoteKey.meta: 0xe3,
  };

  static const _mediaKeys = {
    RemoteKey.volumeUp: 0xe9, RemoteKey.volumeDown: 0xea, //
    RemoteKey.mute: 0xe2, RemoteKey.playPause: 0xcd, RemoteKey.nextTrack: 0xb5,
    RemoteKey.previousTrack: 0xb6, RemoteKey.stop: 0xb7,
    RemoteKey.browserBack: 0x224, RemoteKey.browserForward: 0x225,
    RemoteKey.brightnessUp: 0x6f, RemoteKey.brightnessDown: 0x70,
  };

  /// The keys [KeyboardLayout] uses, from Linux codes to HID usages.
  static final _fromEvdev = {
    for (final (i, c) in 'qwertyuiop'.codeUnits.indexed) 16 + i: c - 97 + 4,
    for (final (i, c) in 'asdfghjkl'.codeUnits.indexed) 30 + i: c - 97 + 4,
    for (final (i, c) in 'zxcvbnm'.codeUnits.indexed) 44 + i: c - 97 + 4,
    for (var i = 0; i < 10; i++) 2 + i: 0x1e + i,
    12: 0x2d, 13: 0x2e, 15: 0x2b, 26: 0x2f, 27: 0x30, 28: 0x28, 39: 0x33, //
    40: 0x34, 41: 0x35, 43: 0x31, 51: 0x36, 52: 0x37, 53: 0x38, 57: 0x2c,
    86: 0x64, 89: 0x87,
  };
}
