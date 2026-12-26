import 'dart:math';
import 'dart:ui';

/// Turns the phone's rotation into pointer movement.
///
/// Left and right follow the turn around the vertical of the room, whatever
/// way the phone is rolled in the hand, so it needs to know where up is.
class AirMouse {
  /// Pixels for one radian at normal speed.
  static const _pixelsPerRadian = 1500.0;

  /// Under this rate (rad/s) movement fades out smoothly, so small noise
  /// vanishes. Cutting it off instead makes the pointer stick and then jump.
  static const _steady = 0.08;

  /// How long a click softens the filter, fading back to normal.
  static const _soft = Duration(milliseconds: 300);

  final _yaw = _Tracker(), _pitch = _Tracker();
  (double, double, double)? _up;
  var _bias = (0.0, 0.0, 0.0);
  double _still = 0;
  Duration? _last;
  Duration? _clickedAt;

  /// Call on pressing and releasing a button. The pointer keeps following
  /// the hand, but the jolt of the thumb is smoothed out like a tremor.
  void steady() => _clickedAt = _last;

  /// Forgets the movement, not the calibration.
  void pause() {
    _last = null;
    _clickedAt = null;
    _yaw.reset();
    _pitch.reset();
  }

  /// Accelerometer, in m/s². At rest it points up.
  void onGravity(double x, double y, double z) {
    final n = sqrt(x * x + y * y + z * z);
    // Far from 1 g the hand is accelerating and this is not the vertical.
    if (n < 7 || n > 12.5) return;
    final up = _up;
    if (up == null) {
      _up = (x / n, y / n, z / n);
    } else {
      const k = 0.03; // the gyroscope leads, gravity corrects
      _up = _unit(
        up.$1 + (x / n - up.$1) * k,
        up.$2 + (y / n - up.$2) * k,
        up.$3 + (z / n - up.$3) * k,
      );
    }
  }

  /// Gyroscope, in rad/s. Returns how far the pointer moves, in pixels.
  /// [held] keeps following the hand but moves nothing.
  Offset onRotation(
    double x,
    double y,
    double z,
    Duration time, {
    bool held = false,
  }) {
    final last = _last;
    _last = time;
    if (last == null) return Offset.zero;
    final dt = ((time - last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    if (dt == 0) return Offset.zero;
    _learnBias(x, y, z, dt);
    final gx = x - _bias.$1, gy = y - _bias.$2, gz = z - _bias.$3;

    var up = _up ?? (0.0, 0.0, 1.0);
    // The room turns the other way seen from the phone.
    up = _up = _unit(
      up.$1 + (up.$2 * gz - up.$3 * gy) * dt,
      up.$2 + (up.$3 * gx - up.$1 * gz) * dt,
      up.$3 + (up.$1 * gy - up.$2 * gx) * dt,
    );

    // The phone points with its top edge (y). Nodding turns around the
    // horizontal axis across that; held upright there is none, so use x.
    final flat = sqrt(up.$1 * up.$1 + up.$3 * up.$3);
    final w = up.$3 <= 0 ? 0.0 : _smooth((flat - 0.3) / 0.3);
    final across = flat < 1e-6
        ? (1.0, 0.0, 0.0)
        : _unit(up.$3 / flat * w + (1 - w), 0, -up.$1 / flat * w);

    final clicked = _clickedAt;
    final soft = clicked == null
        ? 0.0
        : 1 - _smooth((time - clicked).inMicroseconds / _soft.inMicroseconds);
    final yaw = _yaw.filter(gx * up.$1 + gy * up.$2 + gz * up.$3, dt, soft);
    final pitch = _pitch.filter(gx * across.$1 + gz * across.$3, dt, soft);
    final rate = sqrt(yaw * yaw + pitch * pitch);
    var gain = _smooth(rate / _steady);
    gain *= 1 + 0.7 * _smooth((rate - 0.8) / 2.5);
    if (held) return Offset.zero;
    final k = _pixelsPerRadian * gain * dt;
    return Offset(-yaw * k, -pitch * k);
  }

  /// What the sensor reports while the phone lies still is its error.
  void _learnBias(double x, double y, double z, double dt) {
    final dx = x - _bias.$1, dy = y - _bias.$2, dz = z - _bias.$3;
    if (dx * dx + dy * dy + dz * dz > 0.03 * 0.03) {
      _still = 0;
      return;
    }
    _still += dt;
    if (_still < 0.5) return;
    final k = dt; // one second to settle
    _bias = (_bias.$1 + dx * k, _bias.$2 + dy * k, _bias.$3 + dz * k);
  }

  static double _smooth(double v) {
    final t = v.clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  static (double, double, double) _unit(double x, double y, double z) {
    final n = sqrt(x * x + y * y + z * z);
    return n < 1e-9 ? (0, 0, 1) : (x / n, y / n, z / n);
  }
}

/// Takes the tremor out of the turn rate.
///
/// A spring and damper (the P and D of a PID; an I term would overshoot when
/// the hand stops) pull the output toward the hand, critically damped so it
/// never wobbles. That is two equal low-pass stages in a row: a tremor of
/// 8 to 12 Hz drops twice as steeply as with one. Like a One Euro filter
/// (Casiez et al., 2012), speed opens it, so a fast turn does not trail.
/// [soft] (0 to 1) shuts it down to a calm glide, after a click.
class _Tracker {
  static const _minCutoff = 3.8, _beta = 14.0, _derivativeCutoff = 5.0;
  static const _softCutoff = 2.0;
  double? _a, _b, _input;
  double _slope = 0;

  void reset() {
    _a = _b = _input = null;
    _slope = 0;
  }

  static double _alpha(double cutoff, double dt) =>
      1 / (1 + 1 / (2 * pi * cutoff * dt));

  double filter(double v, double dt, double soft) {
    final a = _a, b = _b, input = _input;
    _input = v;
    if (a == null || b == null || input == null) return _a = _b = v;
    // How fast the hand changes its turn: a flick opens the filter at once.
    _slope += ((v - input) / dt - _slope) * _alpha(_derivativeCutoff, dt);
    final open = _minCutoff + _beta * v.abs() + 0.5 * _slope.abs();
    // Blended in ratio, not in hertz: the jolt itself must not open it.
    final k = _alpha(open * pow(_softCutoff / open, soft), dt);
    final next = _a = a + (v - a) * k;
    return _b = b + (next - b) * k;
  }
}
