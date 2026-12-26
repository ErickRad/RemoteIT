import 'package:flutter/foundation.dart';

import 'wire.dart';

enum LinkState { idle, connecting, connected, reconnecting }

/// A computer under control, whatever connects it to this phone.
abstract class Remote extends ChangeNotifier {
  LinkState get state;
  bool get connected => state == LinkState.connected;

  /// The computer's name.
  String get name;
  HostOs? get os;

  /// Round trip in milliseconds, when it can be measured. On its own, so that
  /// a new sample does not rebuild the whole screen while a finger moves.
  ValueListenable<int?> get latency;

  /// Whether [request] works: clipboard, links, what is playing, power.
  bool get hasServices;

  /// Pixels; fractions add up instead of being lost.
  void move(double dx, double dy);

  /// Wheel notches; positive is right / down.
  void scroll(double dx, double dy);

  /// 1/120 of a wheel notch; positive zooms in.
  void zoom(int amount);
  void button(PointerButton b, bool down);
  void key(RemoteKey k, bool down);
  void type(String text);
  void disconnect();

  /// Asks the computer for something that is not input. The answer has an
  /// `error` to show when it did not work.
  Future<Map<String, dynamic>> request(
    String what, [
    Map<String, Object?> arguments = const {},
  ]);

  void click(PointerButton b) {
    button(b, true);
    button(b, false);
  }

  /// Presses [keys] in order and releases them in reverse, e.g. Ctrl+C.
  void press(List<RemoteKey> keys) {
    for (final k in keys) {
      key(k, true);
    }
    for (final k in keys.reversed) {
      key(k, false);
    }
  }
}
