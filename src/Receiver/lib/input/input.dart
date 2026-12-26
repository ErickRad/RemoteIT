import 'dart:io';

import 'package:remoteit_shared/protocol.dart';

import 'package:remoteit_shared/keyboard_layout.dart';
import 'linux_input.dart';
import 'windows_input.dart';

enum InputProblem { permission, missing, unsupported }

class InputException implements Exception {
  const InputException(this.problem);
  final InputProblem problem;
}

abstract interface class InputDriver implements InputSink {
  void close();
}

/// Throws [InputException] when this system cannot be controlled.
InputDriver openInputDriver(KeyboardLayout Function() layout) {
  if (Platform.isLinux) return LinuxInput.open(layout);
  if (Platform.isWindows) return WindowsInput();
  throw const InputException(InputProblem.unsupported);
}
