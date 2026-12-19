import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_receiver/input/input.dart';
import 'package:remote_receiver/input/keyboard_layout.dart';
import 'package:remote_receiver/main.dart';
import 'package:remote_receiver/receiver.dart';
import 'package:remote_receiver/store.dart';
import 'package:remote_receiver/ui/home.dart';
import 'package:remoteit_shared/protocol.dart';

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
