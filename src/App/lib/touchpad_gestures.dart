import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:remoteit_shared/protocol.dart';

enum Swipe { left, right, up, down }

enum _Mode { undecided, point, scroll, zoom, swipe, spent }

/// Turns fingers into mouse actions, the way laptop touchpads do:
///
/// * one finger moves, tap clicks, tap-then-drag drags;
/// * two fingers scroll and pinch, tapping them is a right click;
/// * three fingers swipe, tapping them is a middle click;
/// * holding one finger still is a right click too.
class TouchpadGestures {
  TouchpadGestures({
    required this.onMove,
    required this.onScroll,
    required this.onButton,
    this.onZoom,
    this.onSwipe,
    this.onFeedback,
  });

  final void Function(Offset delta, Duration time) onMove;
  final void Function(Offset delta) onScroll;
  final void Function(PointerButton button, bool down) onButton;

  /// Change in the distance between two fingers.
  final void Function(double delta)? onZoom;
  final void Function(Swipe direction)? onSwipe;

  /// Something clicked: time for a vibration.
  final void Function()? onFeedback;

  /// Scrolling goes on after the fingers leave, and slows down.
  bool inertia = true;

  /// Without it a tap clicks at once; with it the button has to wait a moment
  /// to see whether the finger returns.
  bool tapAndDrag = true;
  bool holdForRightClick = true;

  static const slop = 4.0;
  static const _twoFingerSlop = 7.0, _pinchSlop = 18.0, _swipeLength = 45.0;
  static const tapTime = Duration(milliseconds: 220);
  static const dragWindow = Duration(milliseconds: 170);
  static const holdTime = Duration(milliseconds: 500);

  final _fingers = <int, Offset>{};
  _Mode _mode = _Mode.undecided;
  int _mostFingers = 0;
  Offset _pending = Offset.zero;
  double _spanStart = 0, _span = 0;

  /// This touch scrolls even with one finger (the strip at the edge).
  bool _strip = false;

  /// The pointer moved before a second finger came: never a tap.
  bool _pointed = false;

  /// Touching a page that is still sliding stops it and nothing else.
  bool _stoppedGlide = false;
  Offset _axis = const Offset(1, 1);
  Duration _startedAt = Duration.zero;
  Timer? _hold, _glide;
  final _recent = <(Duration, Offset)>[];

  /// After a tap the button stays down for a moment: if the finger comes back
  /// it becomes a drag (or a double click), otherwise it was a click.
  Timer? _release;
  bool _leftDown = false;
  bool _returned = false;

  bool get touching => _fingers.isNotEmpty;

  void down(int id, Offset position, Duration time, {bool strip = false}) {
    if (_fingers.isEmpty) {
      _stoppedGlide = _glide != null;
      _stopGlide();
      _mode = _Mode.undecided;
      _mostFingers = 0;
      _pending = Offset.zero;
      _strip = strip;
      _pointed = false;
      _startedAt = time;
      if (_release != null) {
        _release!.cancel();
        _release = null;
        _returned = true;
      }
    }
    _fingers[id] = position;
    _mostFingers = max(_mostFingers, _fingers.length);
    _spanStart = _span = _distance();
    // Fingers never land together: the first has often moved the pointer
    // already. A second one then starts a scroll or pinch, as on a laptop,
    // unless a drag is holding the button.
    if (_mode == _Mode.point && _fingers.length == 2 && !_leftDown) {
      _mode = _Mode.undecided;
      _pending = Offset.zero;
      _pointed = true;
    }
    _hold?.cancel();
    if (_fingers.length == 1 && !_returned && !strip && holdForRightClick) {
      _hold = Timer(holdTime, () {
        if (_mode != _Mode.undecided || _fingers.length != 1) return;
        _mode = _Mode.spent;
        _click(PointerButton.right);
      });
    }
  }

  double _distance() {
    if (_fingers.length != 2) return 0;
    final [a, b] = _fingers.values.toList();
    return (a - b).distance;
  }

  void move(int id, Offset position, Duration time) {
    final before = _fingers[id];
    if (before == null) return;
    _fingers[id] = position;
    // Two fingers report one move each: half of it is the average.
    var delta = (position - before) / _fingers.length.toDouble();
    final span = _distance();
    final spread = span - _span;
    _span = span;
    if (_mode == _Mode.undecided) {
      _pending += delta;
      final limit = _mostFingers == 1 ? slop : _twoFingerSlop;
      final pinched = (span - _spanStart).abs();
      if (_mostFingers == 2 &&
          _fingers.length == 2 &&
          onZoom != null &&
          pinched > _pinchSlop &&
          pinched > 1.5 * _pending.distance) {
        _begin(_Mode.zoom);
        return;
      }
      if (_pending.distance < limit) return;
      // Still ambiguous: one finger may just be ahead of the other.
      if (_mostFingers == 2 &&
          onZoom != null &&
          pinched > 1.5 * _pending.distance) {
        return;
      }
      _begin(switch (_mostFingers) {
        1 => _strip ? _Mode.scroll : _Mode.point,
        2 => _Mode.scroll,
        _ => _Mode.swipe,
      });
      if (_mode == _Mode.swipe) return;
      // Goes on from here. Catching up with the slop would be a visible jump.
      delta = _pending * (1 - limit / _pending.distance);
      _axis = _pending.dy.abs() > 2 * _pending.dx.abs()
          ? const Offset(0, 1)
          : _pending.dx.abs() > 2 * _pending.dy.abs()
          ? const Offset(1, 0)
          : const Offset(1, 1);
    }
    switch (_mode) {
      case _Mode.point:
        onMove(delta, time);
      case _Mode.scroll:
        // A finger left over from scrolling does nothing.
        if (_fingers.length < 2 && !_strip) return;
        final d = delta.scale(_axis.dx, _axis.dy);
        _recent.add((time, d));
        onScroll(d);
      case _Mode.zoom:
        if (_fingers.length == 2) onZoom!(spread);
      case _Mode.swipe:
        _pending += delta;
        if (_pending.distance < _swipeLength) return;
        _mode = _Mode.spent;
        onSwipe?.call(
          _pending.dx.abs() > _pending.dy.abs()
              ? (_pending.dx > 0 ? Swipe.right : Swipe.left)
              : (_pending.dy > 0 ? Swipe.down : Swipe.up),
        );
        onFeedback?.call();
      case _Mode.undecided || _Mode.spent:
        return;
    }
  }

  void _begin(_Mode mode) {
    _mode = mode;
    _hold?.cancel();
    _recent.clear();
  }

  void up(int id, Duration time) {
    if (_fingers.remove(id) == null) return;
    if (_mode == _Mode.scroll && _fingers.length == (_strip ? 0 : 1)) {
      _startGlide(time);
    }
    if (_fingers.isNotEmpty) return;
    _hold?.cancel();
    final tapped =
        _mode == _Mode.undecided &&
        !_pointed &&
        !_stoppedGlide &&
        !_strip &&
        time - _startedAt < tapTime;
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
      case 1 when tapAndDrag:
        _setLeft(true);
        onFeedback?.call();
        _release = Timer(dragWindow, () {
          _release = null;
          _setLeft(false);
        });
      case 1:
        _click(PointerButton.left);
      case 2:
        _click(PointerButton.right);
      case 3:
        _click(PointerButton.middle);
    }
  }

  void _startGlide(Duration now) {
    _recent.removeWhere((s) => (now - s.$1).inMilliseconds > 80);
    if (!inertia || _recent.length < 3) return;
    // Fingers that rested before leaving meant to stop there.
    if ((now - _recent.last.$1).inMilliseconds > 40) return;
    final ms = max(8.0, (now - _recent.first.$1).inMicroseconds / 1000);
    var speed = _recent.skip(1).fold(Offset.zero, (a, s) => a + s.$2) / ms;
    if (speed.distance < 0.25) return;
    const step = 8;
    var ticks = 0;
    _glide = Timer.periodic(const Duration(milliseconds: step), (t) {
      final dt = (t.tick - ticks) * step; // late ticks cover for lost ones
      ticks = t.tick;
      onScroll(speed * dt.toDouble());
      speed *= exp(-dt / 325);
      if (speed.distance < 0.02) _stopGlide();
    });
  }

  void _stopGlide() {
    _glide?.cancel();
    _glide = null;
  }

  /// The system took the touch away: let go of everything, click nothing.
  void cancel() {
    _hold?.cancel();
    _release?.cancel();
    _release = null;
    _stopGlide();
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
