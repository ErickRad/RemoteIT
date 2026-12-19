import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_it/touchpad_gestures.dart';

void main() {
  late List<String> log;
  late Offset moved, scrolled;
  late TouchpadGestures g;

  setUp(() {
    log = [];
    moved = scrolled = Offset.zero;
    g = TouchpadGestures(
      onMove: (d) => moved += d,
      onScroll: (d) => scrolled += d,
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

  test('a shaky tap does not move the pointer, a real move loses nothing', () {
    run((t, now) {
      g.down(1, Offset.zero, now());
      g.move(1, const Offset(2, 2));
      g.up(1, now());
    });
    expect(moved, Offset.zero);
    log.clear();
    run((t, now) {
      g.down(1, Offset.zero, now());
      for (var i = 1; i <= 40; i++) {
        g.move(1, Offset(i / 2, 0));
      }
      g.up(1, now());
    });
    expect(moved, const Offset(20, 0));
    expect(log, isEmpty);
  });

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
      g.move(2, const Offset(50, 10));
      expect(log, ['left down']);
      expect(moved, const Offset(50, 10));
      g.up(2, now());
    });
    expect(log, ['left down', 'left up']);
  });

  test('two fingers scroll, and the last one does not move the pointer', () {
    run((t, now) {
      g.down(1, Offset.zero, now());
      g.down(2, const Offset(50, 0), now());
      for (var i = 1; i <= 10; i++) {
        g.move(1, Offset(0, i * 4));
        g.move(2, Offset(50, i * 4));
      }
      g.up(1, now());
      g.move(2, const Offset(90, 90));
      g.up(2, now());
    });
    expect(scrolled, const Offset(0, 40));
    expect(moved, Offset.zero);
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
      g.move(1, const Offset(30, 0)); // already spent
      g.up(1, now());
    });
    expect(log, ['right down', 'right up']);
    expect(moved, Offset.zero);
  });

  test('cancel releases a drag', () {
    run((t, now) {
      g.down(1, Offset.zero, now());
      g.up(1, now());
      g.down(2, Offset.zero, now());
      g.move(2, const Offset(40, 0));
      g.cancel();
    });
    expect(log, ['left down', 'left up']);
  });
}
