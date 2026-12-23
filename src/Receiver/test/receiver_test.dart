import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_receiver/autostart.dart';
import 'dart:convert';

import 'package:remote_receiver/desktop.dart';
import 'package:remote_receiver/inbox.dart';
import 'package:remote_receiver/input/input.dart';
import 'package:remoteit_shared/keyboard_layout.dart';
import 'package:remote_receiver/main.dart';
import 'package:remote_receiver/receiver.dart';
import 'package:remote_receiver/store.dart';
import 'package:remote_receiver/ui/home.dart';
import 'package:remoteit_shared/protocol.dart';

class FakeDesktop extends Desktop {
  FakeDesktop([this.folder]);
  final Directory? folder;
  final log = <String>[];
  @override
  Directory get downloads => folder!;
  @override
  Future<void> stayAwake(bool on) async => log.add('awake $on');
  @override
  Future<List<String>> macAddresses() async => ['aa:bb:cc:dd:ee:ff'];
  @override
  Future<String> readClipboard() async => 'copied';
  @override
  Future<void> writeClipboard(String text) async => log.add('copy $text');
  @override
  Future<void> openLink(Uri address) async => log.add('open $address');
  @override
  Future<void> power(PowerAction action) async => log.add(action.name);
  @override
  List<RemoteKey>? chord(RemoteKey key) =>
      key == RemoteKey.overview ? const [RemoteKey.meta, RemoteKey.w] : null;
}

class FakeDriver implements InputDriver {
  final log = <String>[];
  @override
  void key(RemoteKey key, bool down) =>
      log.add('${key.name} ${down ? 'down' : 'up'}');
  @override
  void close() {}
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

void main() {
  late Directory directory;
  setUp(() => directory = Directory.systemTemp.createTempSync('remoteit'));
  tearDown(() => directory.deleteSync(recursive: true));

  PairedDevice phone(String name) => PairedDevice(
    publicKey: KeyPair.generate().public,
    name: name,
    pairedAt: DateTime(2026),
  );

  group('store', () {
    test('keeps identity, phones and layout, and stays private', () {
      final a = Store(directory)..load();
      a
        ..devices = [phone('Pixel')]
        ..layout = KeyboardLayout.br
        ..save();
      final b = Store(directory)..load();
      expect(b.identity.public, a.identity.public);
      expect(b.devices.single.name, 'Pixel');
      expect(b.devices.single.publicKey, a.devices.single.publicKey);
      expect(b.layout, KeyboardLayout.br);
      if (!Platform.isWindows) {
        expect(directory.statSync().modeString(), 'rwx------');
      }
    });

    test('survives a damaged file without deleting it', () {
      File('${directory.path}/receiver.json').writeAsStringSync('{"key": ');
      final s = Store(directory)..load();
      expect(s.devices, isEmpty);
      expect(
        File('${directory.path}/receiver.json.damaged').existsSync(),
        isTrue,
      );
      expect((Store(directory)..load()).identity.public, s.identity.public);
    });
  });

  test('requests: only web links open, and bad ones are refused', () async {
    final desktop = FakeDesktop();
    final driver = FakeDriver();
    final r = Receiver(
      Store(directory)..identity = KeyPair.generate(),
      openDriver: (_) => driver,
      desktop: desktop,
    )..openInput();
    addTearDown(r.dispose);
    expect(await r.answer({'do': 'clipboard.read'}), {'text': 'copied'});
    await r.answer({'do': 'clipboard.write', 'text': 'a'});
    await r.answer({'do': 'open', 'address': 'https://example.com/?a=1'});
    for (final bad in ['file:///etc/passwd', 'calc.exe', '-x', 'http:', '']) {
      expect(
        (await r.answer({'do': 'open', 'address': bad}))['error'],
        isNotNull,
        reason: bad,
      );
    }
    await r.answer({'do': 'power', 'action': 'sleep'});
    await expectLater(
      r.answer({'do': 'power', 'action': 'explode'}),
      throwsArgumentError,
    );
    expect(
      (await r.answer({'do': 'volume', 'percent': 5}))['error'],
      isNotNull,
    );
    expect((await r.answer({'do': 'future'}))['error'], contains('Update'));
    expect(desktop.log, ['copy a', 'open https://example.com/?a=1', 'sleep']);
    r
      ..key(RemoteKey.overview, true)
      ..key(RemoteKey.overview, false);
    expect(driver.log, ['meta down', 'w down', 'w up', 'meta up']);
  });

  test(
    'files from the phone land whole, and never outside the folder',
    () async {
      final inbox = Inbox(() => Directory('${directory.path}/Downloads'));
      String b64(String s) => base64.encode(utf8.encode(s));
      expect(await inbox.take('../../photo.jpg', 0, b64('ab'), false), isNull);
      expect(
        await inbox.take('../../photo.jpg', 2, b64('cd'), true),
        'photo.jpg',
      );
      expect(
        await inbox.take('photo.jpg', 0, b64('new'), true),
        'photo (1).jpg',
      );
      final saved = File('${directory.path}/Downloads/photo.jpg');
      expect(saved.readAsStringSync(), 'abcd');
      await expectLater(
        inbox.take('x.txt', 5, b64('lost'), true),
        throwsFormatException,
      );
      await inbox.take('y.txt', 0, b64('a'), false);
      await expectLater(
        inbox.take('y.txt', 3, b64('gap'), true),
        throwsFormatException,
      );
      expect(cleanFileName(r'C:\Windows\..\evil.exe'), 'evil.exe');
      expect(cleanFileName('...hidden'), 'hidden');
      expect(cleanFileName('a:b?.txt'), 'a_b_.txt');
      expect(cleanFileName('..'), 'file');
      expect(
        Directory('${directory.path}/Downloads')
            .listSync()
            .map((f) => f.uri.pathSegments.last)
            .where((n) => !n.startsWith('.')),
        unorderedEquals(['photo.jpg', 'photo (1).jpg']),
      );
    },
  );

  test('timer, info and staying awake', () async {
    final desktop = FakeDesktop(directory);
    final r = Receiver(
      Store(directory)..identity = KeyPair.generate(),
      openDriver: (_) => FakeDriver(),
      desktop: desktop,
    );
    addTearDown(r.dispose);
    final set = await r.answer({
      'do': 'timer',
      'action': 'shutdown',
      'minutes': 30,
    });
    expect(set['timer'], {
      'action': 'shutdown',
      'seconds': inInclusiveRange(1795, 1800),
    });
    expect(r.timerAction, PowerAction.shutdown);
    expect(
      (await r.answer({
        'do': 'timer',
        'action': 'restart',
        'minutes': 1,
      }))['error'],
      isNotNull,
    );
    expect((await r.answer({'do': 'timer', 'minutes': 0}))['timer'], {});
    expect(r.timerAction, isNull);
    expect(await r.answer({'do': 'awake', 'on': true}), {'awake': true});
    final info = await r.answer({'do': 'info'});
    expect(info['macs'], ['aa:bb:cc:dd:ee:ff']);
    expect(info['awake'], true);
    expect(info['battery'], {});
    expect((await r.answer({'do': 'seek', 'by': 10000}))['error'], isNotNull);
    expect(desktop.log, ['awake true']);
  });

  test('reads players and volume', () {
    DBusValue v(DBusValue x) => DBusVariant(x);
    expect(
      describePlayer({
        'PlaybackStatus': const DBusString('Playing'),
        'Metadata': DBusDict.stringVariant({
          'xesam:title': const DBusString('Song'),
          'xesam:artist': DBusArray.string(['A', 'B']),
          'xesam:album': const DBusString('Record'),
          'mpris:length': const DBusInt64(200000000),
        }),
        'Position': const DBusInt64(61500000),
      }),
      {
        'title': 'Song',
        'artist': 'A, B',
        'album': 'Record',
        'playing': true,
        'length': 200000,
        'position': 61500,
      },
    );
    expect(
      describePlayer({
        'Metadata': DBusDict.stringVariant({
          'xesam:title': const DBusString('Stream'),
        }),
        'Position': const DBusInt64(5000000),
      }),
      {'title': 'Stream', 'playing': false},
      reason: 'a position means nothing without a length',
    );
    expect(describePlayer({'Metadata': v(const DBusString('odd'))}), isNull);
    expect(describePlayer({}), isNull);
    expect(parseVolume('Volume: 0.40 [MUTED]\n'), 40);
    expect(parseVolume('Volume: front-left: 26214 /  40% / -23,88 dB'), 40);
    expect(parseVolume('nothing'), isNull);
  });

  test('opens at login and stops doing so', () async {
    final a = DesktopFile(
      Directory('${directory.path}/autostart'),
      program: r'/opt/my "app" 100%/$x',
    );
    expect(await a.enabled, isFalse);
    await a.set(true);
    expect(await a.enabled, isTrue);
    expect(
      a.directory.listSync().whereType<File>().single.readAsStringSync(),
      contains(r'Exec="/opt/my \\"app\\" 100%%/\\$x"'),
    );
    await a.set(false);
    expect(await a.enabled, isFalse);
  }, skip: Platform.isWindows);

  testWidgets('tells how to fix missing permission and removes phones', (
    tester,
  ) async {
    for (final size in const [Size(1000, 720), Size(420, 800)]) {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = Store(directory)
        ..identity = KeyPair.generate()
        ..devices = [phone('Pixel')];
      final receiver = Receiver(
        store,
        openDriver: (_) => throw const InputException(InputProblem.permission),
      )..openInput();
      await tester.pumpWidget(
        ReceiverApp(key: ValueKey(size), home: ReceiverHome(receiver)),
      );
      expect(find.text('Pair a phone'), findsOneWidget);
      expect(find.text('Copy command'), findsOneWidget);

      final remove = find.byTooltip('Remove Pixel');
      await tester.scrollUntilVisible(
        remove,
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(remove);
      await tester.pump();
      await tester.tap(remove);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(receiver.host.devices, isEmpty);
      expect(find.text('No phones yet'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      receiver.dispose();
    }
  });
}
