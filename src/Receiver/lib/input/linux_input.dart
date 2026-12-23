import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:remoteit_shared/protocol.dart';

import 'input.dart';
import 'package:remoteit_shared/keyboard_layout.dart';

/// A virtual mouse and keyboard made with the kernel's uinput, which works the
/// same on Wayland and X11. Constants come from linux/uinput.h and
/// linux/input-event-codes.h.
class LinuxInput implements InputDriver {
  LinuxInput._(this._fd, this._layout);

  static const devicePath = '/dev/uinput';
  static const deviceName = 'RemoteIT virtual input';

  static const _evSyn = 0, _evKey = 1, _evRel = 2;
  static const _relX = 0, _relY = 1, _relHWheel = 6, _relWheel = 8;
  static const _relWheelHiRes = 11, _relHWheelHiRes = 12;
  static const _leftShift = 42, _rightAlt = 100;

  static const buttons = {
    PointerButton.left: 0x110,
    PointerButton.right: 0x111,
    PointerButton.middle: 0x112,
  };

  static const keys = {
    RemoteKey.escape: 1, RemoteKey.tab: 15, RemoteKey.enter: 28, //
    RemoteKey.backspace: 14, RemoteKey.delete: 111, RemoteKey.insert: 110,
    RemoteKey.space: 57, RemoteKey.up: 103, RemoteKey.down: 108,
    RemoteKey.left: 105, RemoteKey.right: 106, RemoteKey.home: 102,
    RemoteKey.end: 107, RemoteKey.pageUp: 104, RemoteKey.pageDown: 109,
    RemoteKey.control: 29, RemoteKey.shift: 42, RemoteKey.alt: 56,
    RemoteKey.meta: 125,
    RemoteKey.f1: 59, RemoteKey.f2: 60, RemoteKey.f3: 61, RemoteKey.f4: 62,
    RemoteKey.f5: 63, RemoteKey.f6: 64, RemoteKey.f7: 65, RemoteKey.f8: 66,
    RemoteKey.f9: 67, RemoteKey.f10: 68, RemoteKey.f11: 87, RemoteKey.f12: 88,
    RemoteKey.a: 30, RemoteKey.b: 48, RemoteKey.c: 46, RemoteKey.d: 32,
    RemoteKey.e: 18, RemoteKey.f: 33, RemoteKey.g: 34, RemoteKey.h: 35,
    RemoteKey.i: 23, RemoteKey.j: 36, RemoteKey.k: 37, RemoteKey.l: 38,
    RemoteKey.m: 50, RemoteKey.n: 49, RemoteKey.o: 24, RemoteKey.p: 25,
    RemoteKey.q: 16, RemoteKey.r: 19, RemoteKey.s: 31, RemoteKey.t: 20,
    RemoteKey.u: 22, RemoteKey.v: 47, RemoteKey.w: 17, RemoteKey.x: 45,
    RemoteKey.y: 21, RemoteKey.z: 44,
    RemoteKey.digit1: 2, RemoteKey.digit2: 3, RemoteKey.digit3: 4,
    RemoteKey.digit4: 5, RemoteKey.digit5: 6, RemoteKey.digit6: 7,
    RemoteKey.digit7: 8, RemoteKey.digit8: 9, RemoteKey.digit9: 10,
    RemoteKey.digit0: 11,
    RemoteKey.volumeUp: 115, RemoteKey.volumeDown: 114, RemoteKey.mute: 113,
    RemoteKey.playPause: 164, RemoteKey.nextTrack: 163,
    RemoteKey.previousTrack: 165, RemoteKey.stop: 166,
    RemoteKey.printScreen: 99,
    RemoteKey.browserBack: 158, RemoteKey.browserForward: 159,
    RemoteKey.brightnessUp: 225, RemoteKey.brightnessDown: 224,
  };

  static final _libc = DynamicLibrary.process();
  static final _open = _libc
      .lookupFunction<
        Int Function(Pointer<Utf8>, Int),
        int Function(Pointer<Utf8>, int)
      >('open');
  static final _close = _libc
      .lookupFunction<Int Function(Int), int Function(int)>('close');
  static final _write = _libc
      .lookupFunction<
        IntPtr Function(Int, Pointer<Uint8>, Size),
        int Function(int, Pointer<Uint8>, int)
      >('write');
  static final _ioctlInt = _libc
      .lookupFunction<
        Int Function(Int, UnsignedLong, VarArgs<(Long,)>),
        int Function(int, int, int)
      >('ioctl');
  static final _ioctlPtr = _libc
      .lookupFunction<
        Int Function(Int, UnsignedLong, VarArgs<(Pointer<Uint8>,)>),
        int Function(int, int, Pointer<Uint8>)
      >('ioctl');

  final int _fd;
  final KeyboardLayout Function() _layout;
  int _wheelX = 0, _wheelY = 0;

  static LinuxInput open(KeyboardLayout Function() layout) {
    final fd = using(
      (a) => _open(devicePath.toNativeUtf8(allocator: a), 0x801),
    ); // O_WRONLY | O_NONBLOCK
    if (fd < 0) {
      throw InputException(
        FileSystemEntity.typeSync(devicePath) == FileSystemEntityType.notFound
            ? InputProblem.missing
            : InputProblem.permission,
      );
    }
    var ok = true;
    void set(int request, int value) =>
        ok &= _ioctlInt(fd, request, value) >= 0;
    const setEvent = 0x40045564, setKey = 0x40045565, setRel = 0x40045566;
    const setup = 0x405c5503, create = 0x5501;
    set(setEvent, _evKey);
    set(setEvent, _evRel);
    // Codes 1..255 are the whole keyboard, which layouts may use freely.
    for (var code = 1; code < 256; code++) {
      set(setKey, code);
    }
    for (final code in buttons.values) {
      set(setKey, code);
    }
    for (final code in [
      _relX,
      _relY,
      _relHWheel,
      _relWheel,
      _relWheelHiRes,
      _relHWheelHiRes,
    ]) {
      set(setRel, code);
    }
    using((a) {
      // struct uinput_setup: input_id, char name[80], u32.
      final info = a<Uint8>(92);
      info.asTypedList(92)
        ..fillRange(0, 92, 0)
        ..setRange(8, 8 + deviceName.length, deviceName.codeUnits);
      info.cast<Uint16>()[0] = 6; // BUS_VIRTUAL
      info.cast<Uint16>()[1] = 0x5249;
      info.cast<Uint16>()[2] = 2;
      info.cast<Uint16>()[3] = 1;
      ok &= _ioctlPtr(fd, setup, info) >= 0;
    });
    set(create, 0);
    if (!ok) {
      _close(fd);
      throw const InputException(InputProblem.unsupported);
    }
    return LinuxInput._(fd, layout);
  }

  /// Writes (type, code, value) triples followed by a sync.
  void _emit(List<(int, int, int)> events) {
    const size = 24; // struct input_event on 64-bit: timeval, type, code, value
    final bytes = ByteData(size * (events.length + 1));
    for (var i = 0; i < events.length; i++) {
      final (type, code, value) = events[i];
      bytes
        ..setUint16(i * size + 16, type, Endian.host)
        ..setUint16(i * size + 18, code, Endian.host)
        ..setInt32(i * size + 20, value, Endian.host);
    }
    bytes.setUint16(events.length * size + 16, _evSyn, Endian.host);
    using((a) {
      final p = a<Uint8>(bytes.lengthInBytes);
      p.asTypedList(bytes.lengthInBytes).setAll(0, bytes.buffer.asUint8List());
      _write(_fd, p, bytes.lengthInBytes);
    });
  }

  @override
  void move(int dx, int dy) => _emit([
    if (dx != 0) (_evRel, _relX, dx),
    if (dy != 0) (_evRel, _relY, dy),
  ]);

  @override
  void scroll(int dx, int dy) {
    // The kernel wants up to be positive, and old programs want whole notches.
    _wheelX += dx;
    _wheelY -= dy;
    final nx = _wheelX ~/ 120, ny = _wheelY ~/ 120;
    _wheelX -= nx * 120;
    _wheelY -= ny * 120;
    _emit([
      if (dy != 0) (_evRel, _relWheelHiRes, -dy),
      if (ny != 0) (_evRel, _relWheel, ny),
      if (dx != 0) (_evRel, _relHWheelHiRes, dx),
      if (nx != 0) (_evRel, _relHWheel, nx),
    ]);
  }

  @override
  void button(PointerButton button, bool down) =>
      _emit([(_evKey, buttons[button]!, down ? 1 : 0)]);

  @override
  void key(RemoteKey key, bool down) {
    if (keys[key] case final code?) _emit([(_evKey, code, down ? 1 : 0)]);
  }

  @override
  void text(String text) {
    final layout = _layout();
    for (final rune in text.runes) {
      for (final s
          in layout.strokesFor(String.fromCharCode(rune)) ?? const <Stroke>[]) {
        if (s.shift) _emit([(_evKey, _leftShift, 1)]);
        if (s.altGr) _emit([(_evKey, _rightAlt, 1)]);
        _emit([(_evKey, s.code, 1)]);
        _emit([(_evKey, s.code, 0)]);
        if (s.altGr) _emit([(_evKey, _rightAlt, 0)]);
        if (s.shift) _emit([(_evKey, _leftShift, 0)]);
      }
    }
  }

  @override
  void close() {
    _ioctlInt(_fd, 0x5502, 0); // UI_DEV_DESTROY
    _close(_fd);
  }
}
