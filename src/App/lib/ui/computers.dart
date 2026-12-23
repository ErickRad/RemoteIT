import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:remoteit_shared/protocol.dart';
import 'package:remoteit_shared/ui.dart';

import '../app_state.dart';
import '../wake.dart';
import 'bluetooth.dart';
import 'control.dart';
import 'pair_by_code.dart';
import 'scan.dart';
import 'settings.dart';

IconData osIcon(HostOs os) => switch (os) {
  HostOs.windows => Icons.window_rounded,
  HostOs.linux => Icons.terminal_rounded,
  HostOs.other => Icons.computer_rounded,
};

Route<void> _page(Widget child) => MaterialPageRoute(builder: (_) => child);

class ComputersScreen extends StatefulWidget {
  const ComputersScreen(this.state, {super.key});
  final AppState state;

  @override
  State<ComputersScreen> createState() => _ComputersScreenState();
}

class _ComputersScreenState extends State<ComputersScreen> {
  final _found = <String, FoundHost>{};
  Timer? _again;
  late final AppLifecycleListener _lifecycle;
  bool _searching = false;

  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: _search,
      onPause: () => _again?.cancel(),
    );
    unawaited(_search());
  }

  @override
  void dispose() {
    _again?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    _again?.cancel();
    if (_searching) return;
    _searching = true;
    final seen = <String>{};
    await for (final h in discoverHosts(
      alsoAsk: state.hosts.map((h) => h.address),
    )) {
      if (!mounted) return;
      final id = base64Key(h.publicKey);
      seen.add(id);
      if (_found[id]?.address != h.address || _found[id]?.name != h.name) {
        setState(() => _found[id] = h);
      }
      _openLast(id);
    }
    _searching = false;
    state.autoOpened = true; // only right after RemoteIT opens
    if (!mounted) return;
    setState(() => _found.removeWhere((id, _) => !seen.contains(id)));
    // The computer may be turned on while this screen is open.
    _searchLater(const Duration(seconds: 4));
  }

  /// Never while another screen is open: controlling needs the radio.
  void _searchLater(Duration wait) => _again = Timer(wait, () {
    if (ModalRoute.of(context)?.isCurrent ?? true) {
      unawaited(_search());
    } else {
      _searchLater(const Duration(seconds: 1));
    }
  });

  /// Straight to the computer used last, when it turns out to be on.
  void _openLast(String id) {
    if (state.autoOpened ||
        !state.settings.openLast ||
        state.lastHost != id ||
        state.locked ||
        state.shared.value != null ||
        state.outbox.hasWaiting ||
        !(ModalRoute.of(context)?.isCurrent ?? false)) {
      return;
    }
    state.autoOpened = true;
    for (final h in state.hosts) {
      if (h.id == id) _open(h);
    }
  }

  Future<void> _wake(PairedHost host) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await wake(state.macsOf(host), host.address);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Waking ${host.name}. It shows up here when it is on, if Wake-on-LAN is turned on in it.',
          ),
        ),
      );
    } on SocketException {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Connect this phone to the network first'),
        ),
      );
    }
  }

  void _open(PairedHost host) {
    final seen = _found[host.id];
    state.client.connect(
      seen == null
          ? host
          : PairedHost(
              publicKey: host.publicKey,
              name: seen.name,
              os: seen.os,
              address: seen.address,
              port: seen.port,
            ),
    );
    Navigator.push(context, _page(ControlScreen(state)));
  }

  Future<void> _pair(FoundHost host) async {
    final paired = await showPairByCode(context, state.client, host);
    if (paired != null && mounted) _connected(paired);
  }

  void _connected(PairedHost host) {
    state.addAndConnect(host);
    Navigator.push(context, _page(ControlScreen(state)));
  }

  Future<void> _scan() async {
    final paired = await Navigator.push(
      context,
      MaterialPageRoute<PairedHost>(builder: (_) => ScanScreen(state.client)),
    );
    if (paired != null && mounted) _connected(paired);
  }

  Future<void> _byAddress() async {
    final host = await showDialog<FoundHost>(
      context: context,
      builder: (_) => const AddressDialog(),
    );
    if (host != null && mounted) await _pair(host);
  }

  Future<void> _forget(PairedHost host) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Forget ${host.name}?'),
        content: const Text(
          'You will have to pair with it again to control it.',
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
            child: const Text('Forget'),
          ),
        ],
      ),
    );
    if (sure ?? false) state.forget(host);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([state, state.shared, state.outbox]),
        builder: (context, _) {
          final paired = state.hosts;
          final known = {for (final h in paired) h.id};
          final nearby = [
            for (final MapEntry(:key, :value) in _found.entries)
              if (!known.contains(key)) value,
          ];
          return RefreshIndicator(
            color: accentInk,
            backgroundColor: surfaceHigh,
            onRefresh: _search,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                screenPadding,
                8,
                screenPadding,
                28,
              ),
              children: [
                Row(
                  children: [
                    const Wordmark(),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Settings',
                      onPressed: () =>
                          Navigator.push(context, _page(SettingsScreen(state))),
                      icon: const Icon(Icons.tune_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Semantics(
                  header: true,
                  child: const Text('Computers', style: Txt.title),
                ),
                const SizedBox(height: 20),
                if (state.shared.value case final shared?) ...[
                  Notice(
                    color: accentInk,
                    title: 'Pick the computer to send this to',
                    message: shared.length > 120
                        ? '${shared.characters.take(120)}…'
                        : shared,
                    action: TextButton(
                      onPressed: () => state.shared.value = null,
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                if (state.outbox.hasWaiting) ...[
                  Notice(
                    color: accentInk,
                    title: state.outbox.count == 1
                        ? 'Pick the computer to send the file to'
                        : 'Pick the computer to send ${state.outbox.count} files to',
                    message: 'They go to its Downloads folder.',
                    action: TextButton(
                      onPressed: state.outbox.clear,
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                if (paired.isEmpty)
                  const AppCard(
                    padding: EdgeInsets.zero,
                    child: Center(
                      child: EmptyState(
                        title: 'Pair your first computer',
                        message:
                            'Open RemoteIT Receiver on the computer and scan the code it shows.',
                      ),
                    ),
                  )
                else
                  Section(
                    children: [
                      for (final h in paired)
                        ControlRow(
                          title: h.name,
                          subtitle: _found.containsKey(h.id)
                              ? 'Ready to connect'
                              : 'Not found on this network',
                          subtitleColor: _found.containsKey(h.id)
                              ? statusGood
                              : textMuted,
                          onTap: () => _open(h),
                          control: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!_found.containsKey(h.id) &&
                                  state.macsOf(h).isNotEmpty)
                                IconButton(
                                  tooltip: 'Wake ${h.name}',
                                  onPressed: () => _wake(h),
                                  icon: const Icon(
                                    Icons.power_settings_new_rounded,
                                  ),
                                ),
                              IconButton(
                                tooltip: 'Forget ${h.name}',
                                onPressed: () => _forget(h),
                                icon: const Icon(Icons.delete_outline_rounded),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _scan,
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
                  label: const Text('Scan QR Code'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () =>
                      Navigator.push(context, _page(BluetoothScreen(state))),
                  icon: const Icon(Icons.bluetooth_rounded, size: 20),
                  label: const Text('Use as a Bluetooth mouse'),
                ),
                const SizedBox(height: 28),
                Section(
                  title: 'Nearby',
                  children: [
                    for (final h in nearby)
                      ControlRow(
                        title: h.name,
                        subtitle: h.address,
                        onTap: () => _pair(h),
                        control: const Text(
                          'Pair',
                          style: TextStyle(
                            color: accentInk,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    if (nearby.isEmpty)
                      const ControlRow(
                        title: 'No new computers found',
                        subtitle:
                            'The phone and the computer must be on the same network, with RemoteIT Receiver open.',
                      ),
                    ControlRow(
                      title: 'Add by address',
                      subtitle: 'For networks that block discovery',
                      onTap: _byAddress,
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}
