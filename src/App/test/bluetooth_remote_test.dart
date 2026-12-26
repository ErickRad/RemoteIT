import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_it/bluetooth_remote.dart';
import 'package:remoteit_shared/keyboard_layout.dart';
import 'package:remoteit_shared/protocol.dart';

class FakePort implements BluetoothPort {
  void Function(String, String?, String?)? listener;
  final sent = <(int, List<int>)>[];
  bool fine = true, full = false;
  int starts = 0, stops = 0;
  String? asked;
  @override
  void listen(void Function(String, String?, String?)? l) => listener = l;
  @override
  Future<void> start() async => starts++;
  @override
  Future<void> stop() async => stops++;
  @override
  Future<void> connect(String address) async => asked = address;
  @override
  Future<bool> send(int id, Uint8List data) async {
    if (full) return false;
    sent.add((id, data));
    return true;
  }

  @override
  Future<List<bool>> fineWheels() async => [fine, fine];
}

void main() {
  void run(
    void Function(BluetoothRemote r, FakePort p, FakeAsync t) body, {
    bool fine = true,
  }) => fakeAsync((t) {
    final p = FakePort()..fine = fine;
    final r = BluetoothRemote(p, layout: () => KeyboardLayout.br)..start();
    p.listener!('ready', null, null);
    p.listener!('connected', 'Desk', 'AA');
    t.elapse(const Duration(seconds: 3));
    expect(r.connected, isTrue);
    body(r, p, t);
    r.dispose();
  });

  (int, int, int, int, int) mouse(List<int> d) {
    final b = ByteData.sublistView(Uint8List.fromList(d));
    int at(int i) => b.getInt16(i, Endian.little);
    return (d[0], at(1), at(3), at(5), at(7));
  }

  test('movement adds up, keeps fractions and is paced', () {
    run((r, p, t) {
      for (var i = 0; i < 100; i++) {
        r.move(0.5, -0.25);
        t.elapse(const Duration(milliseconds: 1));
      }
      t.elapse(const Duration(milliseconds: 50));
      final all = p.sent.map((s) => mouse(s.$2));
      expect(all.fold(0, (a, m) => a + m.$2), 50);
      expect(all.fold(0, (a, m) => a + m.$3), -25);
      expect(p.sent.length, lessThan(20));
    });
  });

  test('clicks land after the movement before them', () {
    run((r, p, t) {
      r
        ..move(10, 0)
        ..move(20, 0)
        ..click(PointerButton.right);
      t.elapse(const Duration(milliseconds: 100));
      expect(p.sent.map((s) => mouse(s.$2)), [
        (0, 10, 0, 0, 0),
        (0, 20, 0, 0, 0),
        (2, 0, 0, 0, 0),
        (0, 0, 0, 0, 0),
      ]);
    });
  });

  test('wheels are fine, or whole notches when the computer cannot', () {
    run((r, p, t) {
      r.scroll(0, 0.25);
      t.elapse(const Duration(milliseconds: 50));
      expect(mouse(p.sent.single.$2).$4, -30);
      p.sent.clear();
      r.zoom(30);
      t.elapse(const Duration(milliseconds: 50));
      expect(p.sent.map((s) => s.$1), [2, 1, 2]);
      expect(mouse(p.sent[1].$2).$4, 30);
    });
    run(fine: false, (r, p, t) {
      for (var i = 0; i < 5; i++) {
        r.scroll(0, 0.25);
        r.zoom(10);
      }
      t.elapse(const Duration(milliseconds: 100));
      expect(p.sent.map((s) => mouse(s.$2).$4), [-1]);
    });
  });

  test('keys, shortcuts, media and text', () {
    run((r, p, t) {
      r.press(const [RemoteKey.control, RemoteKey.c]);
      t.elapse(const Duration(milliseconds: 50));
      expect(p.sent.map((s) => s.$2.take(3).toList()), [
        [1, 0, 0],
        [1, 0, 6],
        [1, 0, 0],
        [0, 0, 0],
      ]);
      p.sent.clear();
      r.press(const [RemoteKey.volumeUp]);
      r.type('Aç');
      t.elapse(const Duration(milliseconds: 100));
      expect(p.sent.map((s) => (s.$1, s.$2[0], s.$2.elementAtOrNull(2))), [
        (3, 0xe9, null),
        (3, 0, null),
        (2, 2, 0),
        (2, 2, 4),
        (2, 2, 0),
        (2, 0, 0),
        (2, 0, 0x33), // ç is where US keyboards have ;
        (2, 0, 0),
      ]);
    });
  });

  test('every layout only uses keys that exist over Bluetooth', () {
    for (final layout in KeyboardLayout.values) {
      fakeAsync((t) {
        final p = FakePort();
        final r = BluetoothRemote(p, layout: () => layout)..start();
        p.listener!('connected', 'Desk', 'AA');
        for (final c in layout.characters) {
          p.sent.clear();
          r.type(c);
          t.elapse(const Duration(milliseconds: 100));
          expect(
            p.sent.where((s) => s.$2[2] != 0).length,
            layout.strokesFor(c)!.length,
            reason: '${layout.name} $c',
          );
        }
        r.dispose();
      });
    }
  });

  test('a full queue loses nothing, and nothing stays pressed', () {
    run((r, p, t) {
      p.full = true;
      r.click(PointerButton.left);
      t.elapse(const Duration(milliseconds: 100));
      expect(p.sent, isEmpty);
      p.full = false;
      t.elapse(const Duration(milliseconds: 100));
      expect(p.sent.length, 2);
      r.button(PointerButton.left, true);
      p.listener!('ready', null, null);
      expect(r.state, LinkState.reconnecting);
      p.listener!('connected', 'Desk', 'AA');
      t.elapse(const Duration(seconds: 3));
      p.sent.clear();
      r.move(5, 0);
      t.elapse(const Duration(milliseconds: 50));
      expect(mouse(p.sent.single.$2), (0, 5, 0, 0, 0));
      r.resume();
      t.flushMicrotasks();
      expect(p.asked, 'AA');
    });
  });
}
