import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_it/air_mouse.dart';
import 'package:remote_it/pointer_curve.dart';

const step = Duration(microseconds: 5000);

void main() {
  /// Runs [seconds] of 200 Hz samples and adds up the pointer movement.
  Offset run(
    AirMouse m,
    (double, double, double) Function(double t) gyro, {
    (double, double, double) up = (0, 0, 9.81),
    double seconds = 0.5,
    Duration from = Duration.zero,
  }) {
    var total = Offset.zero;
    for (var i = 0; i < seconds * 200; i++) {
      m.onGravity(up.$1, up.$2, up.$3);
      final (x, y, z) = gyro(i / 200);
      total += m.onRotation(x, y, z, from + step * i);
    }
    return total;
  }

  test('turning right goes right and nodding up goes up', () {
    final right = run(AirMouse(), (_) => (0, 0, -1));
    expect(right.dx, greaterThan(500));
    expect(right.dy.abs(), lessThan(1));
    final up = run(AirMouse(), (_) => (0.6, 0, 0));
    expect(up.dy, lessThan(-300));
    expect(up.dx.abs(), lessThan(1));
  });

  test('the same turn gives the same movement with the phone rolled', () {
    // Rolled 45 degrees: the vertical of the room is between x and z.
    final s = sqrt1_2;
    final flat = run(AirMouse(), (_) => (0, 0, -1));
    final rolled = run(
      AirMouse(),
      (_) => (-s, 0, -s),
      up: (9.81 * s, 0, 9.81 * s),
    );
    expect(rolled.dx, closeTo(flat.dx, flat.dx * 0.05));
    expect(rolled.dy.abs(), lessThan(flat.dx * 0.05));
    final upright = run(AirMouse(), (_) => (0, -1, 0), up: (0, 9.81, 0));
    expect(upright.dx, closeTo(flat.dx, flat.dx * 0.05));
  });

  test('sensor drift and tremor stay still, and slow aim still works', () {
    final m = AirMouse();
    run(m, (_) => (0.01, -0.012, 0.015), seconds: 5);
    final drift = run(
      m,
      (_) => (0.01, -0.012, 0.015),
      seconds: 5,
      from: const Duration(seconds: 5),
    );
    expect(drift.distance, lessThan(3));
    final random = Random(3);
    final tremor = run(
      AirMouse(),
      (t) => (
        0.05 * sin(2 * pi * 10 * t),
        0,
        0.05 * sin(2 * pi * 9 * t) + 0.01 * (random.nextDouble() - 0.5),
      ),
      seconds: 5,
    );
    expect(tremor.distance, lessThan(4));
    final slow = run(AirMouse(), (_) => (0, 0, -0.05), seconds: 1);
    expect(slow.dx, greaterThan(25));
  });

  test('a click smooths the jolt of the thumb but never stops the pointer', () {
    /// The thumb tips the phone and it springs back, while the hand aims.
    (double, double, double) click(double t) =>
        (t < 0.04 ? 0.9 : (t < 0.08 ? -0.9 : 0.0), 0, -0.2);
    double peak(bool steadied) {
      final m = AirMouse();
      run(m, (_) => (0, 0, -0.2), seconds: 0.5);
      if (steadied) m.steady();
      var y = 0.0, top = 0.0, aim = 0.0;
      for (var i = 0; i < 60; i++) {
        final d = m.onRotation(
          click(i / 200).$1,
          0,
          -0.2,
          const Duration(milliseconds: 500) + step * i,
        );
        y += d.dy;
        aim += d.dx;
        top = max(top, y.abs());
        expect(d.dx, greaterThan(0)); // still following the hand
      }
      expect(aim, greaterThan(40));
      return top;
    }

    expect(peak(true), lessThan(peak(false) * 0.25));
  });

  test('a finger on the pad holds the pointer', () {
    final m = AirMouse();
    run(m, (_) => (0, 0, 0), seconds: 0.1);
    final d = m.onRotation(
      0,
      0,
      -1,
      const Duration(milliseconds: 100),
      held: true,
    );
    expect(d, Offset.zero);
  });

  test('the pointer curve grows smoothly with speed', () {
    double gain(double pixelsPerEvent) {
      final c = PointerCurve();
      var out = Offset.zero;
      for (var i = 0; i < 50; i++) {
        out = c.apply(
          Offset(pixelsPerEvent, 0),
          const Duration(milliseconds: 4) * i,
        );
      }
      return out.dx / pixelsPerEvent;
    }

    final gains = [0.1, 1.0, 2.0, 4.0, 8.0, 20.0].map(gain).toList();
    for (var i = 1; i < gains.length; i++) {
      expect(gains[i], greaterThanOrEqualTo(gains[i - 1]));
    }
    expect(gains.first, closeTo(0.7, 0.02));
    expect(gains.last, closeTo(2.1, 0.02));
  });
}
