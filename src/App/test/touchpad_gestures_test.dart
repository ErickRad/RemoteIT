import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_it/touchpad_gestures.dart';

void main() {
  late List<String> log;
  late Offset moved, scrolled;
  late double zoomed;
  late TouchpadGestures g;

  setUp(() {
    log = [];
    zoomed = 0;
    moved = scrolled = Offset.zero;
    g = TouchpadGestures(
      onMove: (d, _) => moved += d,
      onScroll: (d) => scrolled += d,
      onZoom: (d) => zoomed += d,
      onSwipe: (s) => log.add(s.name),
      onButton: (b, down) => log.add('${b.name} ${down ? 'down' : 'up'}'),
    );
  });

  void run(void Function(FakeAsync t, Duration Function() now) body) =>
      fakeAsync((t) {
        body(t, () => t.elapsed);
        t.elapse(const Duration(seconds: 2));
      });
  const ms = Duration(milliseconds: 1);

  test('tap clicks once', () {
    run((t, now) {
      g.down(1, Offset.zero, now());
      t.elapse(ms * 60);
      g.up(1, now());
    });
    expect(log, ['left down', 'left up']);
    expect(moved, Offset.zero);
  });

  test(
    'a shaky tap does not move the pointer, a real move starts without a jump',
    () {
      run((t, now) {
        g.down(1, Offset.zero, now());
        g.move(1, const Offset(2, 2), now());
        g.up(1, now());
      });
      expect(moved, Offset.zero);
      log.clear();
      run((t, now) {
        g.down(1, Offset.zero, now());
        for (var i = 1; i <= 40; i++) {
          g.move(1, Offset(i / 2, 0), now());
        }
        g.up(1, now());
      });
      expect(moved, const Offset(16, 0)); // minus the slop
      expect(log, isEmpty);
    },
  );

  test('double tap double-clicks', () {
    run((t, now) {
      for (var i = 0; i < 2; i++) {
        g.down(1, Offset.zero, now());
        t.elapse(ms * 50);
        g.up(1, now());
        t.elapse(ms * 80);
      }
    });
    expect(log, ['left down', 'left up', 'left down', 'left up']);
  });

  test('tap then drag holds the button while moving', () {
    run((t, now) {
      g.down(1, Offset.zero, now());
      t.elapse(ms * 50);
      g.up(1, now());
      t.elapse(ms * 80);
      g.down(2, Offset.zero, now());
      t.elapse(ms * 700); // resting first must not become a right click
      g.move(2, const Offset(50, 10), now());
      expect(log, ['left down']);
      expect(moved.dx, closeTo(46, 0.2));
      g.up(2, now());
    });
    expect(log, ['left down', 'left up']);
  });

  test('two fingers scroll, and the last one does not move the pointer', () {
    g.inertia = false;
    run((t, now) {
      g.down(1, Offset.zero, now());
      g.down(2, const Offset(50, 0), now());
      for (var i = 1; i <= 10; i++) {
        g.move(1, Offset(0, i * 4), now());
        g.move(2, Offset(50, i * 4), now());
      }
      g.up(1, now());
      g.move(2, const Offset(90, 90), now());
      g.up(2, now());
    });
    expect(scrolled, const Offset(0, 33)); // minus the slop
    expect(moved, Offset.zero);
    expect(log, isEmpty);
  });

  test('a second finger that comes late still scrolls, and never clicks', () {
    run((t, now) {
      g.down(1, Offset.zero, now());
      for (var i = 1; i <= 10; i++) {
        g.move(1, Offset(i.toDouble(), 0), now());
      }
      final pointed = moved;
      g.down(2, const Offset(40, 0), now());
      for (var i = 1; i <= 20; i++) {
        t.elapse(ms * 8);
        g.move(1, Offset(10, i * 2.0), now());
        g.move(2, Offset(40, i * 2.0), now());
      }
      expect(moved, pointed, reason: 'two fingers do not move the pointer');
      g.up(1, now());
      g.up(2, now());
    });
    expect(scrolled.dy, greaterThan(25));
    expect(log, isEmpty);
    // Lifted before moving: still no right click, the pointer moved first.
    run((t, now) {
      g.down(1, Offset.zero, now());
      g.move(1, const Offset(10, 0), now());
      g.down(2, const Offset(40, 0), now());
      g.up(1, now());
      g.up(2, now());
    });
    expect(log, isEmpty);
  });

  test('two and three finger taps, and holding still', () {
    run((t, now) {
      g.down(1, Offset.zero, now());
      g.down(2, const Offset(50, 0), now());
      g.up(1, now());
      g.up(2, now());
    });
    expect(log, ['right down', 'right up']);
    log.clear();
    run((t, now) {
      for (var i = 1; i <= 3; i++) {
        g.down(i, Offset(i * 50, 0), now());
      }
      for (var i = 1; i <= 3; i++) {
        g.up(i, now());
      }
    });
    expect(log, ['middle down', 'middle up']);
    log.clear();
    run((t, now) {
      g.down(1, Offset.zero, now());
      t.elapse(ms * 600);
      g.move(1, const Offset(30, 0), now()); // already spent
      g.up(1, now());
    });
    expect(log, ['right down', 'right up']);
    expect(moved, Offset.zero);
  });

  test('scrolling glides on, and a touch stops it without clicking', () {
    run((t, now) {
      void flick() {
        g.down(1, Offset.zero, now());
        g.down(2, const Offset(50, 0), now());
        for (var i = 1; i <= 10; i++) {
          t.elapse(ms * 8);
          g.move(1, Offset(0, i * 10), now());
          g.move(2, Offset(50, i * 10), now());
        }
        g.up(1, now());
        g.up(2, now());
      }

      flick();
      final lifted = scrolled.dy;
      t.elapse(ms * 100);
      expect(scrolled.dy, greaterThan(lifted + 50));
      g.down(3, Offset.zero, now());
      final stopped = scrolled.dy;
      t.elapse(ms * 50);
      g.up(3, now());
      expect(scrolled.dy, stopped);
      expect(log, isEmpty);

      g.inertia = false;
      flick();
      final end = scrolled.dy;
      t.elapse(ms * 100);
      expect(scrolled.dy, end);
    });
  });

  test('pinch zooms and does not scroll', () {
    run((t, now) {
      g.down(1, const Offset(100, 0), now());
      g.down(2, const Offset(200, 0), now());
      for (var i = 1; i <= 20; i++) {
        g.move(1, Offset(100.0 - i * 3, 0), now());
        g.move(2, Offset(200.0 + i * 3, 0), now());
      }
      g.up(1, now());
      g.up(2, now());
    });
    expect(zoomed, greaterThan(90));
    expect(scrolled, Offset.zero);
    expect(log, isEmpty);
  });

  test('three fingers swipe once', () {
    run((t, now) {
      for (var f = 1; f <= 3; f++) {
        g.down(f, Offset(f * 60, 0), now());
      }
      for (var i = 1; i <= 30; i++) {
        for (var f = 1; f <= 3; f++) {
          g.move(f, Offset(f * 60, -i * 6), now());
        }
      }
      for (var f = 1; f <= 3; f++) {
        g.up(f, now());
      }
    });
    expect(log, ['up']);
    expect(moved + scrolled, Offset.zero);
  });

  test('the strip scrolls with one finger; taps can click at once', () {
    run((t, now) {
      g.down(1, Offset.zero, now(), strip: true);
      for (var i = 1; i <= 10; i++) {
        g.move(1, Offset(0, i * 4), now());
      }
      t.elapse(ms * 100);
      g.up(1, now());
      expect(scrolled.dy, 36);
      g.tapAndDrag = false;
      g.down(1, Offset.zero, now());
      g.up(1, now());
      expect(log, ['left down', 'left up']);
    });
  });

  test('cancel releases a drag', () {
    run((t, now) {
      g.down(1, Offset.zero, now());
      g.up(1, now());
      g.down(2, Offset.zero, now());
      g.move(2, const Offset(40, 0), now());
      g.cancel();
    });
    expect(log, ['left down', 'left up']);
  });
}
