import 'dart:math';
import 'dart:ui';

/// Pointer acceleration: slow fingers are precise, fast ones cross the screen.
class PointerCurve {
  static const _slowest = 0.7, _fastest = 2.1;

  /// Finger speed, in logical pixels per millisecond, that gets [_fastest].
  static const _fast = 1.8;

  double _speed = 0;
  Duration? _last;

  void reset() => _last = null;

  Offset apply(Offset delta, Duration time) {
    final last = _last;
    _last = time;
    if (last == null) {
      _speed = 0;
    } else {
      final ms = ((time - last).inMicroseconds / 1000).clamp(0.5, 50.0);
      // Averaged over about 25 ms: one uneven sample must not cause a jump.
      _speed += (delta.distance / ms - _speed) * (1 - exp(-ms / 25));
    }
    final t = (_speed / _fast).clamp(0.0, 1.0);
    return delta * (_slowest + (_fastest - _slowest) * t * t * (3 - 2 * t));
  }
}
