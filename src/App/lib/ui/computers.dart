import 'dart:async';

import 'package:flutter/material.dart';
import 'package:remoteit_shared/protocol.dart';
import 'package:remoteit_shared/ui.dart';

import '../app_state.dart';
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
    }
    _searching = false;
    if (!mounted) return;
    setState(() => _found.removeWhere((id, _) => !seen.contains(id)));
    // The computer may be turned on while this screen is open.
    _again = Timer(const Duration(seconds: 4), () {
      if (ModalRoute.of(context)?.isCurrent ?? true) {
        unawaited(_search());
      } else {
        _again = Timer(const Duration(seconds: 2), _search);
      }
    });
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
        listenable: state,
        builder: (context, _) {
          final paired = state.hosts;
          final known = {for (final h in paired) h.id};
          final nearby = [
            for (final MapEntry(:key, :value) in _found.entries)
              if (!known.contains(key)) value,
          ];
          return RefreshIndicator(
            color: accent,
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
                if (paired.isEmpty)
                  const AppCard(
                    padding: EdgeInsets.zero,
                    child: Center(
                      child: EmptyState(
                        icon: Icons.computer_rounded,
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
                          icon: osIcon(h.os),
                          iconColor: _found.containsKey(h.id)
                              ? accent
                              : textMuted,
                          title: h.name,
                          subtitle: _found.containsKey(h.id)
                              ? 'Ready to connect'
                              : 'Not found on this network',
                          subtitleColor: _found.containsKey(h.id)
                              ? statusGood
                              : textMuted,
                          onTap: () => _open(h),
                          control: IconButton(
                            tooltip: 'Forget ${h.name}',
                            onPressed: () => _forget(h),
                            icon: const Icon(Icons.delete_outline_rounded),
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
                const SizedBox(height: 28),
                Section(
                  title: 'Nearby',
                  children: [
                    for (final h in nearby)
                      ControlRow(
                        icon: osIcon(h.os),
                        title: h.name,
                        subtitle: h.address,
                        onTap: () => _pair(h),
                        control: const Text(
                          'Pair',
                          style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    if (nearby.isEmpty)
                      const ControlRow(
                        icon: Icons.wifi_find_rounded,
                        title: 'No new computers found',
                        subtitle:
                            'The phone and the computer must be on the same network, with RemoteIT Receiver open.',
                      ),
                    ControlRow(
                      icon: Icons.add_rounded,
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
