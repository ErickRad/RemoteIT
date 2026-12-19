import 'dart:async';
import 'dart:ui';

import 'package:remoteit_shared/protocol.dart';

/// Turns fingers into mouse actions, the way laptop touchpads do:
///
/// * one finger moves, tap clicks, tap-then-drag drags;
/// * two fingers scroll, tapping them is a right click;
/// * three-finger tap is a middle click;
/// * holding one finger still is a right click too.
class TouchpadGestures {
  TouchpadGestures({
    required this.onMove,
    required this.onScroll,
    required this.onButton,
    this.onFeedback,
  });

  final void Function(Offset delta) onMove;
  final void Function(Offset delta) onScroll;
  final void Function(PointerButton button, bool down) onButton;

  /// Something clicked: time for a vibration.
  final void Function()? onFeedback;

  static const slop = 6.0;
  static const tapTime = Duration(milliseconds: 220);
  static const dragWindow = Duration(milliseconds: 200);
  static const holdTime = Duration(milliseconds: 500);

  final _fingers = <int, Offset>{};
  int _mostFingers = 0;
  Offset _pending = Offset.zero;
  bool _moved = false;
  bool _spent = false;
  Duration _startedAt = Duration.zero;
  Timer? _hold;

  /// After a tap the button stays down for a moment: if the finger comes back
  /// it becomes a drag (or a double click), otherwise it was a click.
  Timer? _release;
  bool _leftDown = false;
  bool _returned = false;

  void down(int id, Offset position, Duration time) {
    if (_fingers.isEmpty) {
      _mostFingers = 0;
      _pending = Offset.zero;
      _moved = _spent = false;
      _startedAt = time;
      if (_release != null) {
        _release!.cancel();
        _release = null;
        _returned = true;
      }
    }
    _fingers[id] = position;
    if (_fingers.length > _mostFingers) _mostFingers = _fingers.length;
    _hold?.cancel();
    if (_fingers.length == 1 && !_returned) {
      _hold = Timer(holdTime, () {
        if (_moved || _fingers.length != 1) return;
        _spent = true;
        _click(PointerButton.right);
      });
    }
  }

  void move(int id, Offset position) {
    final before = _fingers[id];
    if (before == null) return;
    _fingers[id] = position;
    // Two fingers report one move each: half of it is the average.
    var delta = (position - before) / _fingers.length.toDouble();
    if (_spent) return;
    if (!_moved) {
      _pending += delta;
      if (_pending.distance < slop) return;
      _moved = true;
      _hold?.cancel();
      delta = _pending; // nothing the finger did is thrown away
    }
    if (_mostFingers == 1) {
      onMove(delta);
    } else if (_fingers.length >= 2) {
      onScroll(delta);
    }
    // A finger left over from scrolling does not move the pointer.
  }

  void up(int id, Duration time) {
    if (_fingers.remove(id) == null || _fingers.isNotEmpty) return;
    _hold?.cancel();
    final tapped = !_moved && !_spent && time - _startedAt < tapTime;
    if (_returned) {
      _returned = false;
      _setLeft(false);
      if (tapped && _mostFingers == 1) {
        _click(PointerButton.left); // double click
      }
      return;
    }
    if (!tapped) return;
    switch (_mostFingers) {
      case 1:
        _setLeft(true);
        onFeedback?.call();
        _release = Timer(dragWindow, () {
          _release = null;
          _setLeft(false);
        });
      case 2:
        _click(PointerButton.right);
      case 3:
        _click(PointerButton.middle);
    }
  }

  /// The system took the touch away: let go of everything, click nothing.
  void cancel() {
    _hold?.cancel();
    _release?.cancel();
    _release = null;
    _returned = false;
    _fingers.clear();
    _setLeft(false);
  }

  void _setLeft(bool down) {
    if (_leftDown == down) return;
    _leftDown = down;
    onButton(PointerButton.left, down);
  }

  void _click(PointerButton b) {
    onButton(b, true);
    onButton(b, false);
    onFeedback?.call();
  }
}
