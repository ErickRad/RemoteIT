import 'dart:async';

import 'package:flutter/material.dart';
import 'package:remoteit_shared/keyboard_layout.dart';
import 'package:remoteit_shared/ui.dart';

import '../app_state.dart';
import '../bluetooth_remote.dart';
import '../platform.dart';
import 'control.dart';

/// Turns the phone into a Bluetooth mouse and waits for a computer.
class BluetoothScreen extends StatefulWidget {
  const BluetoothScreen(this.state, {super.key});
  final AppState state;

  @override
  State<BluetoothScreen> createState() => _BluetoothScreenState();
}

class _BluetoothScreenState extends State<BluetoothScreen> {
  late final BluetoothRemote _bluetooth = widget.state.bluetooth;
  late final AppLifecycleListener _lifecycle;
  List<(String, String)> _computers = const [];
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _bluetooth.addListener(_onChange);
    // The system asks on top of this screen; look again when it is done.
    _lifecycle = AppLifecycleListener(onResume: _bluetooth.start);
    unawaited(_bluetooth.start());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _bluetooth.removeListener(_onChange);
    if (!_leaving) scheduleMicrotask(_bluetooth.disconnect);
    super.dispose();
  }

  void _onChange() {
    if (!mounted || _leaving) return;
    if (_bluetooth.connected) {
      _leaving = true;
      unawaited(
        Navigator.pushReplacement(
          context,
          MaterialPageRoute<void>(builder: (_) => ControlScreen(widget.state)),
        ),
      );
    } else {
      setState(() {});
      unawaited(_list());
    }
  }

  Future<void> _list() async {
    final found = await Device.bluetooth<List<Object?>>('computers') ?? [];
    if (!mounted) return;
    setState(
      () => _computers = [
        for (final c in found.cast<Map<Object?, Object?>>())
          (
            c['address'] as String,
            c['name'] as String? ?? c['address'] as String,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = _bluetooth.bluetooth;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            screenPadding,
            8,
            screenPadding,
            28,
          ),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                tooltip: 'Back',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
            ),
            const SizedBox(height: 10),
            Semantics(
              header: true,
              child: const Text('Bluetooth mouse', style: Txt.title),
            ),
            const SizedBox(height: 10),
            const Text(
              'Works with any computer or TV, with nothing to install there and no Wi-Fi. Clipboard, links and what is playing need the Receiver.',
              style: Txt.body,
            ),
            const SizedBox(height: 20),
            switch (state) {
              BluetoothState.unsupported => const Notice(
                title: 'This phone cannot do it',
                message:
                    'Its manufacturer left out the part of Bluetooth that acts as a mouse.',
              ),
              BluetoothState.denied => Notice(
                title: 'Permission needed',
                message: 'Allow "Nearby devices" so computers can connect.',
                action: OutlinedButton(
                  onPressed: _bluetooth.start,
                  child: const Text('Ask again'),
                ),
              ),
              _ => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Section(
                    title: 'First time with a computer',
                    children: [
                      ControlRow(
                        title: 'Make this phone visible',
                        subtitle:
                            'Then add a Bluetooth device on the computer and pick this phone',
                        onTap: () => Device.bluetooth<void>('visible'),
                      ),
                    ],
                  ),
                  if (_computers.isNotEmpty) ...[
                    const SizedBox(height: 28),
                    Section(
                      title: 'Paired computers',
                      children: [
                        for (final (address, name) in _computers)
                          ControlRow(
                            title: name,
                            subtitle:
                                state == BluetoothState.connecting &&
                                    _bluetooth.name == name
                                ? 'Connecting'
                                : 'Tap to connect',
                            onTap: () => _bluetooth.connect(address, name),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            },
            const SizedBox(height: 28),
            ListenableBuilder(
              listenable: widget.state,
              builder: (context, _) => Section(
                title: 'Keyboard',
                children: [
                  ControlRow(
                    title: 'Layout of the computer',
                    subtitle: 'So typed text comes out right',
                    below: Segmented(
                      value: widget.state.bluetoothLayout,
                      options: [
                        for (final l in KeyboardLayout.values) (l, l.label),
                      ],
                      onChanged: (l) => widget.state.settings = widget
                          .state
                          .settings
                          .copyWith(bluetoothLayout: l),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
