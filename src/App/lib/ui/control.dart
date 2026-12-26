import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:remoteit_shared/protocol.dart';
import 'package:remoteit_shared/ui.dart';

import '../app_state.dart';
import '../bluetooth_remote.dart';
import '../outbox.dart';
import '../platform.dart';
import 'computer.dart';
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
  bool _fullscreen = false;
  bool? _capturing;
  bool _asking = false;

  static const _tabs = [
    (Icons.touch_app_outlined, Icons.touch_app_rounded, 'Touchpad'),
    (Icons.keyboard_outlined, Icons.keyboard_rounded, 'Keyboard'),
    (Icons.play_circle_outline_rounded, Icons.play_circle_rounded, 'Media'),
    (Icons.computer_outlined, Icons.computer_rounded, 'Computer'),
  ];

  // dispose cannot use the state object of a screen that is already gone.
  late final Remote _client = widget.state.remote;

  @override
  void initState() {
    super.initState();
    _client;
    unawaited(Device.controlling(true));
    Device.onVolumeKey = (up, down, repeat) {
      if (widget.state.airButtons.value case final click?) {
        // Down is the main button, which a left hand wants on the right.
        final main = up == widget.state.settings.leftHanded;
        if (!repeat) {
          click(main ? PointerButton.left : PointerButton.right, down);
        }
      } else if (down) {
        _client.press([up ? RemoteKey.volumeUp : RemoteKey.volumeDown]);
      }
    };
    widget.state.addListener(_sync);
    widget.state.airButtons.addListener(_sync);
    widget.state.shared.addListener(_sync);
    widget.state.outbox.addListener(_sync);
    _sync();
  }

  /// Things that follow the connection and the settings but are not drawn.
  void _sync() {
    final capture =
        _client.connected &&
        (widget.state.settings.volumeKeys ||
            widget.state.airButtons.value != null);
    if (capture != _capturing) {
      _capturing = capture;
      unawaited(Device.captureVolume(capture));
    }
    final outbox = widget.state.outbox;
    if (_client.connected && _client.hasServices && outbox.hasWaiting) {
      unawaited(outbox.run(_client));
    }
    final result = outbox.sending == null ? outbox.result : null;
    if (result != null) {
      outbox.result = null;
      scheduleMicrotask(() {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(result)));
      });
    }
    if (_client.connected && widget.state.shared.value != null && !_asking) {
      _asking = true;
      scheduleMicrotask(_offerShared);
    }
  }

  Future<void> _offerShared() async {
    final text = widget.state.shared.value;
    if (mounted && text != null) {
      await showSharedSheet(context, _client, text);
      if (mounted) widget.state.shared.value = null;
    }
    _asking = false;
  }

  void _setFullscreen(bool on) {
    setState(() => _fullscreen = on);
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      ),
    );
  }

  @override
  void dispose() {
    widget.state.removeListener(_sync);
    widget.state.shared.removeListener(_sync);
    widget.state.outbox.removeListener(_sync);
    widget.state.airButtons.removeListener(_sync);
    Device.onVolumeKey = null;
    unawaited(Device.captureVolume(false));
    unawaited(Device.controlling(false));
    if (_fullscreen) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    // Leaving the screen means letting go of the computer.
    scheduleMicrotask(_client.disconnect);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Read here: inside the Scaffold the keyboard is already discounted.
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (left, _) {
        if (!left) _setFullscreen(false);
      },
      child: Scaffold(
        body: SafeArea(
          child: ListenableBuilder(
            listenable: widget.state,
            builder: (context, _) => _content(_client, typing),
          ),
        ),
      ),
    );
  }

  Widget _content(Remote client, bool typing) => Column(
    children: [
      if (!_fullscreen) _TopBar(widget.state, client),
      if (!_fullscreen) _Sending(widget.state.outbox),
      Expanded(
        child: client.state == LinkState.idle
            ? Center(child: _Ended(widget.state))
            : Stack(
                fit: StackFit.expand,
                children: [
                  switch (_tab) {
                    0 => TouchpadTab(
                      widget.state,
                      fullscreen: _fullscreen,
                      onFullscreen: _setFullscreen,
                    ),
                    1 => KeyboardTab(widget.state),
                    2 => MediaTab(widget.state),
                    _ => ComputerTab(widget.state),
                  },
                  if (!client.connected) _Connecting(client),
                ],
              ),
      ),
      if (client.state != LinkState.idle && !typing && !_fullscreen)
        _BottomBar(
          tabs: _tabs,
          index: _tab,
          onSelected: (i) => setState(() => _tab = i),
        ),
    ],
  );
}

/// A file on its way to the computer: its name and how far it got.
class _Sending extends StatelessWidget {
  const _Sending(this.outbox);
  final Outbox outbox;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: outbox,
    builder: (context, _) {
      final file = outbox.sending;
      return AnimatedSize(
        duration: Motion.reduced(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: file == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.fromLTRB(
                  screenPadding,
                  0,
                  screenPadding,
                  12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            outbox.count > 1
                                ? 'Sending ${file.name}, ${outbox.count - 1} more after it'
                                : 'Sending ${file.name}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Txt.label,
                          ),
                        ),
                        Text(
                          '${(outbox.done * 100).round()}%',
                          style: Txt.label.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: outbox.done,
                        minHeight: 3,
                        color: accentInk,
                        backgroundColor: surfaceHigh,
                      ),
                    ),
                  ],
                ),
              ),
      );
    },
  );
}

class _TopBar extends StatelessWidget {
  const _TopBar(this.state, this.client);
  final AppState state;
  final Remote client;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (client.state) {
      LinkState.connected => ('Connected', statusGood),
      LinkState.connecting => ('Connecting', accentInk),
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
              client.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Txt.cardTitle,
            ),
          ),
          const SizedBox(width: 8),
          // Bounded, not flexible: a Flexible would take half the free space.
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: ValueListenableBuilder(
              valueListenable: client.latency,
              builder: (_, ms, _) => StatusPill(
                label: client.connected && ms != null ? '$ms ms' : label,
                color: color,
                busy:
                    client.state == LinkState.connecting ||
                    client.state == LinkState.reconnecting,
              ),
            ),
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
  final Remote client;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: background.withValues(alpha: 0.88),
    child: Center(
      child: switch (client) {
        RemoteClient(:final failedAttempts, :final name)
            when failedAttempts > 0 =>
          EmptyState(
            title: 'Looking for $name',
            message:
                'Check that the computer is on, RemoteIT Receiver is open and both are on the same network. It connects by itself.',
          ),
        BluetoothRemote(:final name, :final bluetooth, :final retry)
            when bluetooth != BluetoothState.connecting =>
          EmptyState(
            title: 'Not connected to $name',
            message:
                'Check that the computer is on and near, with Bluetooth on.',
            action: FilledButton(
              onPressed: retry,
              child: const Text('Try again'),
            ),
          ),
        _ => const CircularProgressIndicator(),
      },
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

/// Tabs with one indicator that slides to the chosen one and stretches on the
/// way: the edge in front leaves first, the one behind catches up.
class _BottomBar extends StatefulWidget {
  const _BottomBar({
    required this.tabs,
    required this.index,
    required this.onSelected,
  });

  final List<(IconData, IconData, String)> tabs;
  final int index;
  final ValueChanged<int> onSelected;

  @override
  State<_BottomBar> createState() => _BottomBarState();
}

class _BottomBarState extends State<_BottomBar>
    with SingleTickerProviderStateMixin {
  late final _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: 1,
  );

  /// Where the indicator starts from, in tabs; between two while it moves.
  late double _from = widget.index.toDouble();
  late double _at = _from;

  static const _lead = Interval(0, 0.7, curve: Curves.easeOutCubic);
  static const _trail = Interval(0.25, 1, curve: Curves.easeOutCubic);

  @override
  void didUpdateWidget(_BottomBar old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index) return;
    _from = _at; // a second tap mid-way starts from where it is
    if (Motion.reduced(context)) {
      _slide.value = 1;
    } else {
      unawaited(_slide.forward(from: 0));
    }
  }

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  Widget _tab(int i, (IconData, IconData, String) tab) {
    final (icon, activeIcon, label) = tab;
    final on = i == widget.index;
    final time = Motion.reduced(context) ? Duration.zero : Motion.fast;
    return Expanded(
      child: Semantics(
        selected: on,
        button: true,
        label: label,
        excludeSemantics: true,
        child: InkResponse(
          onTap: () => widget.onSelected(i),
          radius: 44,
          splashColor: rippleColor,
          highlightColor: Colors.transparent,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedSwitcher(
                duration: time,
                switchInCurve: Curves.easeOutBack,
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: ScaleTransition(
                    scale: Tween(begin: 0.7, end: 1.0).animate(a),
                    child: child,
                  ),
                ),
                child: Icon(
                  on ? activeIcon : icon,
                  key: ValueKey(on),
                  size: 23,
                  color: on ? textPrimary : textMuted,
                ),
              ),
              const SizedBox(height: 3),
              AnimatedDefaultTextStyle(
                duration: time,
                style: TextStyle(
                  fontFamily: displayFont,
                  fontSize: 13,
                  color: on ? textPrimary : textMuted,
                  fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                ),
                child: Text(label),
              ),
              const SizedBox(height: 9),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(screenPadding, 8, screenPadding, 12),
    child: Container(
      height: 66,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(cardRadius),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth / widget.tabs.length;
          return Stack(
            children: [
              Row(
                children: [
                  for (final (i, tab) in widget.tabs.indexed) _tab(i, tab),
                ],
              ),
              AnimatedBuilder(
                animation: _slide,
                builder: (context, _) {
                  final to = widget.index.toDouble();
                  final t = _slide.value;
                  final ahead = to > _from ? _lead : _trail;
                  final behind = to > _from ? _trail : _lead;
                  double x(double tabs) => (tabs + 0.5) * width;
                  final left = x(_from + (to - _from) * behind.transform(t));
                  final right = x(_from + (to - _from) * ahead.transform(t));
                  _at = _from + (to - _from) * t;
                  return Positioned(
                    left: left - 9,
                    width: right - left + 18,
                    bottom: 9,
                    height: 3,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        color: accentInk,
                        borderRadius: BorderRadius.all(Radius.circular(2)),
                      ),
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    ),
  );
}
