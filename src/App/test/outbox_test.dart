import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_it/outbox.dart';
import 'package:remote_it/wake.dart';
import 'package:remoteit_shared/protocol.dart';

class FakeRemote extends Remote {
  final pieces = <Map<String, Object?>>[];
  String? failAt;
  var linked = true;
  @override
  LinkState get state => linked ? LinkState.connected : LinkState.idle;
  @override
  Future<Map<String, dynamic>> request(
    String what, [
    Map<String, Object?> arguments = const {},
  ]) async {
    pieces.add(arguments);
    if (arguments['offset'] == 0 && arguments['name'] == failAt) {
      return {'error': 'Disk full'};
    }
    return {if (arguments['last'] == true) 'saved': 'x ${arguments['name']}'};
  }

  @override
  dynamic noSuchMethod(Invocation i) => null;
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('outbox'));
  tearDown(() => dir.deleteSync(recursive: true));

  OutgoingFile file(String name, int size) {
    final f = File('${dir.path}/$name')
      ..writeAsBytesSync(List.generate(size, (i) => i % 251));
    return (path: f.path, name: name);
  }

  test('a file goes in pieces that put it back together', () async {
    final remote = FakeRemote();
    final f = file('big.bin', filePiece * 2 + 10);
    final steps = <double>[];
    expect(await sendFile(remote, f, steps.add), 'x big.bin');
    expect(
      [for (final p in remote.pieces) p['offset']],
      [0, filePiece, filePiece * 2],
    );
    expect([for (final p in remote.pieces) p['last']], [false, false, true]);
    final joined = [
      for (final p in remote.pieces) ...base64.decode(p['data']! as String),
    ];
    expect(joined, File(f.path).readAsBytesSync());
    expect(steps.last, 1);
    remote.pieces.clear();
    expect(await sendFile(remote, file('empty', 0), (_) {}), 'x empty');
    expect(remote.pieces.single['last'], true);
  });

  test('the outbox sends one after another and reports a failure', () async {
    final remote = FakeRemote()..failAt = 'b';
    final box = Outbox()..add([file('a', 3), file('b', 3), file('c', 3)]);
    await box.run(remote);
    expect(box.hasWaiting, isFalse);
    expect(box.result, 'b was not sent: Disk full');
    expect(File('${dir.path}/a').existsSync(), isFalse); // the cached copy
    // Losing the computer keeps the file for next time.
    remote.linked = false;
    box.add([file('d', 3)]);
    await box.run(remote);
    expect(box.hasWaiting, isTrue);
    // A file the phone could not read is reported, not sent.
    final other = Outbox()..add([(path: '', name: 'locked.pdf')]);
    expect(other.hasWaiting, isFalse);
    expect(other.result, 'Could not read locked.pdf');
  });

  test('wake-up packet', () {
    final p = magicPacket('AA:bb:cc:00:11:22')!;
    expect(p.length, 102);
    expect(p.take(6), everyElement(0xFF));
    expect(p.sublist(6, 12), [0xAA, 0xBB, 0xCC, 0, 0x11, 0x22]);
    expect(p.sublist(96), p.sublist(6, 12));
    expect(magicPacket('aa-bb-cc-00-11-22'), p);
    expect(magicPacket('not a mac'), isNull);
  });
}
