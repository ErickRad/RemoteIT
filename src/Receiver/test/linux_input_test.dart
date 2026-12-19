import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_receiver/input/input.dart';
import 'package:remote_receiver/input/keyboard_layout.dart';
import 'package:remote_receiver/input/linux_input.dart';
import 'package:remoteit_shared/protocol.dart';

void main() {
  test('every key and button has a code', () {
    for (final k in RemoteKey.values) {
      expect(LinuxInput.keys[k], isNotNull, reason: k.name);
    }
    for (final b in PointerButton.values) {
      expect(LinuxInput.buttons[b], isNotNull, reason: b.name);
    }
  });

  // Needs access to /dev/uinput, which CI machines do not give.
  test(
    'the kernel sees a mouse and a keyboard, and forgets them on close',
    () {
      final InputDriver driver;
      try {
        driver = LinuxInput.open(() => KeyboardLayout.us);
      } on InputException catch (e) {
        markTestSkipped('no uinput here: ${e.problem.name}');
        return;
      }
      String devices() => File('/proc/bus/input/devices').readAsStringSync();
      final block = devices()
          .split('\n\n')
          .firstWhere((d) => d.contains(LinuxInput.deviceName));
      expect(block, contains('mouse'));
      expect(block, contains('kbd'));
      // X, Y, both wheels and both high resolution wheels.
      expect(block, contains('REL=1943'));
      driver.close();
      expect(devices(), isNot(contains(LinuxInput.deviceName)));
    },
    skip: !Platform.isLinux,
  );
}
