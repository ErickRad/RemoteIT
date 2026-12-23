import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:remoteit_shared/protocol.dart';

import 'input.dart';

/// Mouse and keyboard through user32's SendInput.
///
/// Windows drops input aimed at programs running as administrator unless the
/// receiver runs as administrator too.
class WindowsInput implements InputDriver {
  static const _size = 40; // sizeof(INPUT) on 64-bit
  static const _keyUp = 2, _extended = 1, _unicode = 4;

  static final _user32 = DynamicLibrary.open('user32.dll');
  static final _sendInput = _user32
      .lookupFunction<
        Uint32 Function(Uint32, Pointer<Uint8>, Int32),
        int Function(int, Pointer<Uint8>, int)
      >('SendInput');
  static final _mapVirtualKey = _user32
      .lookupFunction<Uint32 Function(Uint32, Uint32), int Function(int, int)>(
        'MapVirtualKeyW',
      );

  static const keys = {
    RemoteKey.escape: 0x1b, RemoteKey.tab: 0x09, RemoteKey.enter: 0x0d, //
    RemoteKey.backspace: 0x08, RemoteKey.delete: 0x2e, RemoteKey.insert: 0x2d,
    RemoteKey.space: 0x20, RemoteKey.up: 0x26, RemoteKey.down: 0x28,
    RemoteKey.left: 0x25, RemoteKey.right: 0x27, RemoteKey.home: 0x24,
    RemoteKey.end: 0x23, RemoteKey.pageUp: 0x21, RemoteKey.pageDown: 0x22,
    RemoteKey.control: 0xa2, RemoteKey.shift: 0xa0, RemoteKey.alt: 0xa4,
    RemoteKey.meta: 0x5b,
    RemoteKey.f1: 0x70, RemoteKey.f2: 0x71, RemoteKey.f3: 0x72,
    RemoteKey.f4: 0x73, RemoteKey.f5: 0x74, RemoteKey.f6: 0x75,
    RemoteKey.f7: 0x76, RemoteKey.f8: 0x77, RemoteKey.f9: 0x78,
    RemoteKey.f10: 0x79, RemoteKey.f11: 0x7a, RemoteKey.f12: 0x7b,
    RemoteKey.a: 0x41, RemoteKey.b: 0x42, RemoteKey.c: 0x43, RemoteKey.d: 0x44,
    RemoteKey.e: 0x45, RemoteKey.f: 0x46, RemoteKey.g: 0x47, RemoteKey.h: 0x48,
    RemoteKey.i: 0x49, RemoteKey.j: 0x4a, RemoteKey.k: 0x4b, RemoteKey.l: 0x4c,
    RemoteKey.m: 0x4d, RemoteKey.n: 0x4e, RemoteKey.o: 0x4f, RemoteKey.p: 0x50,
    RemoteKey.q: 0x51, RemoteKey.r: 0x52, RemoteKey.s: 0x53, RemoteKey.t: 0x54,
    RemoteKey.u: 0x55, RemoteKey.v: 0x56, RemoteKey.w: 0x57, RemoteKey.x: 0x58,
    RemoteKey.y: 0x59, RemoteKey.z: 0x5a,
    RemoteKey.digit0: 0x30, RemoteKey.digit1: 0x31, RemoteKey.digit2: 0x32,
    RemoteKey.digit3: 0x33, RemoteKey.digit4: 0x34, RemoteKey.digit5: 0x35,
    RemoteKey.digit6: 0x36, RemoteKey.digit7: 0x37, RemoteKey.digit8: 0x38,
    RemoteKey.digit9: 0x39,
    RemoteKey.volumeUp: 0xaf, RemoteKey.volumeDown: 0xae, RemoteKey.mute: 0xad,
    RemoteKey.playPause: 0xb3, RemoteKey.nextTrack: 0xb0,
    RemoteKey.previousTrack: 0xb1, RemoteKey.stop: 0xb2,
    RemoteKey.printScreen: 0x2c,
    RemoteKey.browserBack: 0xa6, RemoteKey.browserForward: 0xa7,
  };

  static const _extendedKeys = {
    RemoteKey.delete, RemoteKey.insert, RemoteKey.up, RemoteKey.down, //
    RemoteKey.left, RemoteKey.right, RemoteKey.home, RemoteKey.end,
    RemoteKey.pageUp, RemoteKey.pageDown, RemoteKey.meta, RemoteKey.volumeUp,
    RemoteKey.volumeDown, RemoteKey.mute, RemoteKey.playPause,
    RemoteKey.nextTrack, RemoteKey.previousTrack, RemoteKey.stop,
    RemoteKey.printScreen, RemoteKey.browserBack, RemoteKey.browserForward,
  };

  static void _send(List<void Function(ByteData input)> fill) {
    final bytes = Uint8List(_size * fill.length);
    for (var i = 0; i < fill.length; i++) {
      fill[i](ByteData.sublistView(bytes, i * _size, (i + 1) * _size));
    }
    using((a) {
      final p = a<Uint8>(bytes.length);
      p.asTypedList(bytes.length).setAll(0, bytes);
      _sendInput(fill.length, p, _size);
    });
  }

  static void Function(ByteData) _mouse(
    int flags, {
    int dx = 0,
    int dy = 0,
    int data = 0,
  }) =>
      (b) => b
        ..setUint32(0, 0, Endian.little) // INPUT_MOUSE
        ..setInt32(8, dx, Endian.little)
        ..setInt32(12, dy, Endian.little)
        ..setInt32(16, data, Endian.little)
        ..setUint32(20, flags, Endian.little);

  static void Function(ByteData) _keyboard(int vk, int scan, int flags) =>
      (b) => b
        ..setUint32(0, 1, Endian.little) // INPUT_KEYBOARD
        ..setUint16(8, vk, Endian.little)
        ..setUint16(10, scan, Endian.little)
        ..setUint32(12, flags, Endian.little);

  @override
  void move(int dx, int dy) => _send([_mouse(0x0001, dx: dx, dy: dy)]);

  @override
  void scroll(int dx, int dy) => _send([
    if (dy != 0) _mouse(0x0800, data: -dy),
    if (dx != 0) _mouse(0x1000, data: dx),
  ]);

  @override
  void button(PointerButton button, bool down) {
    final flags = switch (button) {
      PointerButton.left => 0x0002,
      PointerButton.right => 0x0008,
      PointerButton.middle => 0x0020,
    };
    _send([_mouse(down ? flags : flags << 1)]);
  }

  @override
  void key(RemoteKey key, bool down) {
    final vk = keys[key];
    if (vk == null) return; // Windows has no brightness keys
    _send([
      _keyboard(
        vk,
        _mapVirtualKey(vk, 0),
        (_extendedKeys.contains(key) ? _extended : 0) | (down ? 0 : _keyUp),
      ),
    ]);
  }

  @override
  void text(String text) {
    for (final part in text.split(RegExp(r'(?=[\n\t])|(?<=[\n\t])'))) {
      if (part.isEmpty) continue;
      if (part == '\n' || part == '\t') {
        final k = part == '\n' ? RemoteKey.enter : RemoteKey.tab;
        key(k, true);
        key(k, false);
        continue;
      }
      _send([
        for (final unit in part.codeUnits) ...[
          _keyboard(0, unit, _unicode),
          _keyboard(0, unit, _unicode | _keyUp),
        ],
      ]);
    }
  }

  @override
  void close() {}
}
