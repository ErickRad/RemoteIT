@TestOn('windows')
library;

import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_receiver/input/windows_input.dart';
import 'package:remoteit_shared/protocol.dart';

/// Runs on the Windows CI machine, against the real user32.
void main() {
  late final user32 = DynamicLibrary.open('user32.dll');
  late final getCursor = user32
      .lookupFunction<
        Int32 Function(Pointer<Int32>),
        int Function(Pointer<Int32>)
      >('GetCursorPos');
  late final setCursor = user32
      .lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>(
        'SetCursorPos',
      );
  late final keyState = user32
      .lookupFunction<Int16 Function(Int32), int Function(int)>(
        'GetAsyncKeyState',
      );

  (int, int) cursor() => using((a) {
    final p = a<Int32>(2);
    getCursor(p);
    return (p[0], p[1]);
  });

  test('moves the cursor in the right direction', () async {
    setCursor(200, 200);
    WindowsInput().move(40, -30);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final (x, y) = cursor();
    expect(x, greaterThan(200));
    expect(y, lessThan(200));
  });

  test('holds and releases keys', () async {
    final input = WindowsInput();
    input.key(RemoteKey.shift, true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(keyState(0x10) & 0x8000, isNot(0));
    input.key(RemoteKey.shift, false);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(keyState(0x10) & 0x8000, 0);
  });

  test('every key has a code', () {
    const none = {
      RemoteKey.overview,
      RemoteKey.showDesktop,
      RemoteKey.brightnessUp,
      RemoteKey.brightnessDown,
    };
    for (final k in RemoteKey.values) {
      if (none.contains(k)) continue;
      expect(WindowsInput.keys[k], isNotNull, reason: k.name);
    }
  });
}
