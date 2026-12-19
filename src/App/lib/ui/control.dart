import 'dart:async';

import 'package:flutter/material.dart';
import 'package:remoteit_shared/protocol.dart';
import 'package:remoteit_shared/ui.dart';

import '../app_state.dart';
import '../platform.dart';
import 'keyboard.dart';
import 'media.dart';
import 'settings.dart';
import 'touchpad.dart';

class ControlScreen extends StatefulWidget {
  const ControlScreen(this.state, {super.key});
  final AppState state;

  @override
  State<ControlScreen> createState() => _ControlScreenState();
}

class _ControlScreenState extends State<ControlScreen> {
  int _tab = 0;

  static const _tabs = [
    (Icons.touch_app_outlined, Icons.touch_app_rounded, 'Touchpad'),
    (Icons.keyboard_outlined, Icons.keyboard_rounded, 'Keyboard'),
    (Icons.play_circle_outline_rounded, Icons.play_circle_rounded, 'Media'),
  ];

  // dispose cannot use the state object of a screen that is already gone.
  late final RemoteClient _client = widget.state.client;

  @override
  void initState() {
    super.initState();
    _client;
    unawaited(keepAwake(true));
  }

  @override
  void dispose() {
    unawaited(keepAwake(false));
    // Leaving the screen means letting go of the computer.
    scheduleMicrotask(_client.disconnect);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Read here: inside the Scaffold the keyboard is already discounted.
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.state,
          builder: (context, _) => _content(widget.state.client, typing),
        ),
      ),
    );
  }

  Widget _content(RemoteClient client, bool typing) => Column(
    children: [
      _TopBar(widget.state),
      Expanded(
        child: client.state == LinkState.idle
            ? Center(child: _Ended(widget.state))
            : Stack(
                fit: StackFit.expand,
                children: [
                  switch (_tab) {
                    0 => TouchpadTab(widget.state),
                    1 => KeyboardTab(widget.state),
                    _ => MediaTab(widget.state),
                  },
                  if (!client.connected) _Connecting(client),
                ],
              ),
      ),
      if (client.state != LinkState.idle && !typing)
        _BottomBar(
          tabs: _tabs,
          index: _tab,
          onSelected: (i) => setState(() => _tab = i),
        ),
    ],
  );
}

class _TopBar extends StatelessWidget {
  const _TopBar(this.state);
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final client = state.client;
    final ms = client.latency?.inMilliseconds;
    final (label, color) = switch (client.state) {
      LinkState.connected => (ms == null ? 'Connected' : '$ms ms', statusGood),
      LinkState.connecting => ('Connecting', accent),
      LinkState.reconnecting => ('Reconnecting', statusWarning),
      LinkState.idle => ('Disconnected', statusCritical),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back to computers',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              client.host?.name ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Txt.cardTitle,
            ),
          ),
          const SizedBox(width: 8),
          StatusPill(
            label: label,
            color: color,
            busy:
                client.state == LinkState.connecting ||
                client.state == LinkState.reconnecting,
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => SettingsScreen(state)),
            ),
            icon: const Icon(Icons.tune_rounded),
          ),
        ],
      ),
    );
  }
}

class _Connecting extends StatelessWidget {
  const _Connecting(this.client);
  final RemoteClient client;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: background.withValues(alpha: 0.88),
    child: Center(
      child: client.failedAttempts == 0
          ? const CircularProgressIndicator()
          : EmptyState(
              icon: Icons.wifi_find_rounded,
              title: 'Looking for ${client.host?.name}',
              message:
                  'Check that the computer is on, RemoteIT Receiver is open and both are on the same network. It connects by itself.',
            ),
    ),
  );
}

class _Ended extends StatelessWidget {
  const _Ended(this.state);
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final client = state.client;
    final host = client.host;
    if (host == null) return const SizedBox();
    final unpaired =
        client.refused != null || client.farewell == ByeReason.revoked;
    return EmptyState(
      icon: unpaired ? Icons.link_off_rounded : Icons.devices_other_rounded,
      title: unpaired ? 'Not paired anymore' : 'Another phone took over',
      message: unpaired
          ? '${host.name} no longer accepts this phone. Pair with it again.'
          : '${host.name} is being controlled by another phone now.',
      action: unpaired
          ? FilledButton(
              onPressed: () {
                state.forget(host);
                Navigator.pop(context);
              },
              child: const Text('Back to computers'),
            )
          : FilledButton(
              onPressed: () => client.connect(host),
              child: const Text('Take control back'),
            ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.tabs,
    required this.index,
    required this.onSelected,
  });

  final List<(IconData, IconData, String)> tabs;
  final int index;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(screenPadding, 8, screenPadding, 12),
    child: Container(
      height: 64,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: hairlineStrong),
      ),
      child: Row(
        children: [
          for (final (i, (icon, activeIcon, label)) in tabs.indexed)
            Expanded(
              child: Semantics(
                selected: i == index,
                button: true,
                label: label,
                excludeSemantics: true,
                child: InkResponse(
                  onTap: () => onSelected(i),
                  radius: 44,
                  splashColor: rippleColor,
                  highlightColor: Colors.transparent,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        i == index ? activeIcon : icon,
                        size: 23,
                        color: i == index ? accent : textMuted,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: i == index ? textPrimary : textMuted,
                          fontWeight: i == index
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
