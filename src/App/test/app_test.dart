import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_it/app_state.dart';
import 'package:remote_it/live_text.dart';
import 'package:remote_it/ui/control.dart';
import 'package:remote_it/ui/keyboard.dart';
import 'package:remote_it/ui/media.dart';
import 'package:remote_it/ui/settings.dart';
import 'package:remote_it/ui/touchpad.dart';
import 'package:remoteit_shared/protocol.dart';
import 'package:remoteit_shared/ui.dart';

class MemoryVault implements Vault {
  final data = <String, String>{};
  bool broken = false;
  @override
  Future<String?> read(String key) async =>
      broken ? throw StateError('keystore reset') : data[key];
  @override
  Future<void> write(String key, String value) async => data[key] = value;
  @override
  Future<void> clear() async => data.clear();
}

PairedHost desk() => PairedHost(
  publicKey: KeyPair.generate().public,
  name: 'Desk',
  os: HostOs.linux,
  address: '127.0.0.1',
  port: 9,
);

void main() {
  const mark = LiveText.mark;

  test('live text', () {
    ({int backspaces, String text}) d(String a, String b) =>
        LiveText.diff(a, b);
    expect(d(mark, '${mark}a'), (backspaces: 0, text: 'a'));
    expect(d('${mark}helo', '${mark}hello '), (backspaces: 1, text: 'lo '));
    expect(d('${mark}nao', '${mark}não'), (backspaces: 2, text: 'ão'));
    expect(d('${mark}ab', '${mark}a'), (backspaces: 1, text: ''));
    expect(d(mark, ''), (backspaces: 1, text: ''));
    expect(d('${mark}ab', 'c'), (backspaces: 2, text: 'c'));
    expect(d('$mark👋', mark), (backspaces: 1, text: ''));
    expect(LiveText.keyFor('C'), RemoteKey.c);
    expect(LiveText.keyFor('7'), RemoteKey.digit7);
    expect(LiveText.keyFor('ç'), isNull);
  });

  test('state survives a restart, and a broken keystore', () async {
    final vault = MemoryVault();
    final a = await AppState.load(vault, 'Phone');
    a
      ..addAndConnect(desk())
      ..settings = a.settings.copyWith(pointerSpeed: 2, requireUnlock: true);
    await Future<void>.delayed(Duration.zero);
    final b = await AppState.load(vault, 'Phone');
    expect(b.hosts.single.id, a.hosts.single.id);
    expect(b.client.identity.public, a.client.identity.public);
    expect(b.settings.pointerSpeed, 2);
    expect(b.locked, isTrue);

    vault.data['state'] = jsonEncode({
      'settings': {'pointerSpeed': 9000},
    });
    expect((await AppState.load(vault, 'Phone')).settings.pointerSpeed, 4);

    vault.broken = true;
    final c = await AppState.load(vault, 'Phone');
    expect(c.hosts, isEmpty);
    expect(vault.data['identity'], isNotNull);
    a.dispose();
  });

  for (final (name, size, scale) in const [
    ('small phone', Size(320, 568), 1.0),
    ('phone with large text', Size(412, 915), 1.6),
    ('landscape', Size(800, 360), 1.0),
  ]) {
    testWidgets('screens fit: $name', (tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final state = (await tester.runAsync(
        () => AppState.load(MemoryVault(), 'Phone'),
      ))!;
      for (final screen in [
        SettingsScreen(state),
        ControlScreen(state),
        Scaffold(body: TouchpadTab(state)),
        Scaffold(body: KeyboardTab(state)),
        Scaffold(body: MediaTab(state)),
      ]) {
        await tester.pumpWidget(
          MaterialApp(key: UniqueKey(), theme: remoteItTheme(), home: screen),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$screen');
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  }
}
