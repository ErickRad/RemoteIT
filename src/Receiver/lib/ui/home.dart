import 'dart:io';
import 'dart:ui' show AppExitType;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:remoteit_shared/protocol.dart';
import 'package:remoteit_shared/ui.dart';

import '../desktop.dart';
import '../input/input.dart';
import 'package:remoteit_shared/keyboard_layout.dart';
import '../receiver.dart';

/// Lets the user logged in at the screen open /dev/uinput, as Steam does.
/// Keep in sync with packaging/linux/60-remoteit.rules.
const uinputFix =
    r'''echo 'KERNEL=="uinput", SUBSYSTEM=="misc", TAG+="uaccess", OPTIONS+="static_node=uinput"' | sudo tee /etc/udev/rules.d/60-remoteit.rules && sudo modprobe uinput && sudo udevadm control --reload && sudo udevadm trigger --name-match=uinput''';

class ReceiverHome extends StatelessWidget {
  const ReceiverHome(this.receiver, {super.key});
  final Receiver receiver;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: receiver,
    builder: (context, _) {
      final request = receiver.host.pairingRequest;
      return Scaffold(
        body: Stack(
          children: [
            ExcludeFocus(
              excluding: request != null,
              child: Column(
                children: [
                  _TopBar(receiver.host),
                  Expanded(child: _Body(receiver)),
                ],
              ),
            ),
            if (request != null) ...[
              const ModalBarrier(dismissible: false, color: Colors.black54),
              _PairingPrompt(request, onAnswer: receiver.host.answerPairing),
            ],
          ],
        ),
      );
    },
  );
}

class _TopBar extends StatelessWidget {
  const _TopBar(this.host);
  final RemoteHost host;

  @override
  Widget build(BuildContext context) {
    final device = host.activeDevice;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
      child: Row(
        children: [
          Wordmark(
            fontSize: 22,
            suffix: MediaQuery.sizeOf(context).width < 560 ? null : 'Receiver',
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: Semantics(
                liveRegion: true,
                child: !host.listening
                    ? const StatusPill(label: 'Offline', color: statusCritical)
                    : device != null
                    ? StatusPill(
                        label: 'Controlled by $device',
                        color: statusGood,
                      )
                    : const StatusPill(
                        label: 'Waiting for a phone',
                        color: accentInk,
                        busy: true,
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body(this.receiver);
  final Receiver receiver;

  @override
  Widget build(BuildContext context) {
    final pair = _PairCard(receiver.host);
    final notices = _notices();
    final details = <Widget>[
      _Devices(receiver.host),
      if (Platform.isLinux) _Keyboard(receiver),
      _ThisComputer(receiver),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        const padding = EdgeInsets.fromLTRB(24, 4, 24, 28);
        if (c.maxWidth < 760) {
          return ListView(
            padding: padding,
            children: _spaced([...notices, pair, ...details]),
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 372,
              child: SingleChildScrollView(
                padding: padding.copyWith(right: 0),
                child: pair,
              ),
            ),
            Expanded(
              child: ListView(
                padding: padding,
                children: _spaced([...notices, ...details]),
              ),
            ),
          ],
        );
      },
    );
  }

  static List<Widget> _spaced(List<Widget> children) => [
    for (final (i, child) in children.indexed)
      Padding(
        padding: EdgeInsets.only(top: i == 0 ? 0 : 24),
        child: child,
      ),
  ];

  List<Widget> _notices() => [
    if (receiver.host.error case final error?)
      Notice(
        title: 'Phones cannot connect',
        message: error,
        color: statusCritical,
        action: OutlinedButton(
          onPressed: receiver.host.start,
          child: const Text('Try again'),
        ),
      ),
    if (receiver.inputProblem case final problem?)
      Notice(
        title: 'RemoteIT cannot move the mouse yet',
        message: switch (problem) {
          InputProblem.permission || InputProblem.missing =>
            'Linux only lets programs create a virtual mouse after you allow it. '
                'Run this once in a terminal, then check again:',
          InputProblem.unsupported => 'This system is not supported.',
        },
        action: problem == InputProblem.unsupported
            ? null
            : _UinputFix(onRetry: receiver.openInput),
      ),
    if (receiver.saveFailed)
      Notice(
        title: 'Changes were not saved',
        message:
            'Check the disk space and permissions of ${receiver.store.directory.path}.',
      ),
  ];
}

class _UinputFix extends StatelessWidget {
  const _UinputFix({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(controlRadius),
        ),
        child: const SelectableText(
          uinputFix,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 12.5,
            color: textSecondary,
            height: 1.45,
          ),
        ),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          FilledButton(
            onPressed: () {
              Clipboard.setData(const ClipboardData(text: uinputFix));
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('Command copied')));
            },
            child: const Text('Copy command'),
          ),
          OutlinedButton(onPressed: onRetry, child: const Text('Check again')),
        ],
      ),
    ],
  );
}

class _PairCard extends StatelessWidget {
  const _PairCard(this.host);
  final RemoteHost host;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: const EdgeInsets.all(24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Pair a phone', style: Txt.cardTitle),
        const SizedBox(height: 6),
        const Text(
          'Open RemoteIT on a phone in the same network and scan this code.',
          style: Txt.body,
        ),
        const SizedBox(height: 20),
        AspectRatio(
          aspectRatio: 1,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(controlRadius),
            ),
            child: host.listening
                ? QrImageView(
                    data: host.pairingLink.toString(),
                    padding: EdgeInsets.zero,
                    semanticsLabel: 'Pairing QR Code',
                  )
                : const Icon(
                    Icons.wifi_off_rounded,
                    size: 64,
                    color: background,
                  ),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'No camera? Pick this computer in the app and compare the 6 digits.',
          style: Txt.label,
        ),
      ],
    ),
  );
}

class _Devices extends StatelessWidget {
  const _Devices(this.host);
  final RemoteHost host;

  Future<void> _remove(BuildContext context, PairedDevice d) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${d.name}?'),
        content: const Text(
          'It stops controlling this computer now and has to pair again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: statusCritical,
              foregroundColor: background,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (sure ?? false) host.removeDevice(d);
  }

  @override
  Widget build(BuildContext context) => Section(
    title: 'Paired phones',
    children: [
      if (host.devices.isEmpty)
        const ControlRow(
          title: 'No phones yet',
          subtitle: 'Only phones you pair here can control this computer.',
        ),
      for (final d in host.devices)
        ControlRow(
          title: d.name,
          subtitle: 'Last used ${_ago(d.lastSeen)}',
          control: IconButton(
            tooltip: 'Remove ${d.name}',
            onPressed: () => _remove(context, d),
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ),
    ],
  );

  static String _ago(DateTime? t) {
    if (t == null) return 'never';
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    return d.inDays == 1 ? 'yesterday' : '${d.inDays} days ago';
  }
}

class _Keyboard extends StatelessWidget {
  const _Keyboard(this.receiver);
  final Receiver receiver;

  @override
  Widget build(BuildContext context) => Section(
    title: 'Keyboard',
    children: [
      ControlRow(
        title: 'Layout of this computer',
        subtitle:
            'Pick the one your desktop uses, so typed text comes out right.',
        below: Segmented(
          value: receiver.layout,
          options: [for (final l in KeyboardLayout.values) (l, l.label)],
          onChanged: receiver.setLayout,
        ),
      ),
    ],
  );
}

String _clock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

class _ThisComputer extends StatelessWidget {
  const _ThisComputer(this.receiver);
  final Receiver receiver;
  RemoteHost get host => receiver.host;

  @override
  Widget build(BuildContext context) => Section(
    title: 'This computer',
    children: [
      ControlRow(title: host.name, subtitle: 'Name'),
      ControlRow(
        title: host.addresses.isEmpty ? 'Not connected' : host.addresses.first,
        subtitle: host.addresses.length > 1
            ? 'Address, UDP port ${host.boundPort ?? host.port}. Also ${host.addresses.skip(1).join(', ')}'
            : 'Address, UDP port ${host.boundPort ?? host.port}',
      ),
      if (receiver.timerAction case final action?)
        ControlRow(
          title:
              '${action == PowerAction.sleep ? 'Sleeps' : 'Shuts down'} at '
              '${_clock(DateTime.now().add(receiver.timerLeft!))}',
          subtitle: 'Asked by the phone',
          control: TextButton(
            onPressed: receiver.cancelTimer,
            child: const Text('Cancel'),
          ),
        ),
      if (receiver.awake)
        SwitchRow(
          title: 'Kept awake',
          subtitle: 'The phone asked to keep the screen on',
          value: true,
          onChanged: (_) => receiver.setAwake(false),
        ),
      SwitchRow(
        title: 'Open when I log in',
        subtitle: 'So your phone can connect without touching the computer',
        value: receiver.startsAtLogin,
        onChanged: receiver.setStartsAtLogin,
      ),
      ControlRow(
        title: 'Quit RemoteIT Receiver',
        subtitle: 'Closing the window keeps it running, so phones still work',
        onTap: () {
          receiver.host.stop();
          ServicesBinding.instance.exitApplication(AppExitType.required);
        },
      ),
    ],
  );
}

class _PairingPrompt extends StatelessWidget {
  const _PairingPrompt(this.request, {required this.onAnswer});
  final PairingRequest request;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: AppCard(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Pair with ${request.deviceName}?', style: Txt.cardTitle),
            const SizedBox(height: 6),
            const Text(
              'Allow only if the phone in your hand shows these same digits.',
              style: Txt.body,
            ),
            const SizedBox(height: 18),
            PairingDigits(request.code),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => onAnswer(false),
                    child: const Text('Refuse'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => onAnswer(true),
                    child: const Text('Digits match'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
