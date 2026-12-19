import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:remoteit_shared/protocol.dart';
import 'package:remoteit_shared/ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../app_state.dart';
import '../touchpad_gestures.dart';

class TouchpadTab extends StatefulWidget {
  const TouchpadTab(this.state, {super.key});
  final AppState state;

  @override
  State<TouchpadTab> createState() => _TouchpadTabState();
}

class _TouchpadTabState extends State<TouchpadTab> {
  /// Finger travel, in logical pixels, for one wheel notch.
  static const _notch = 28.0;

  RemoteClient get _client => widget.state.client;
  Settings get _settings => widget.state.settings;

  late final _gestures = TouchpadGestures(
    onMove: (d) => _client.move(
      d.dx * _settings.pointerSpeed,
      d.dy * _settings.pointerSpeed,
    ),
    onScroll: (d) {
      final k =
          _settings.scrollSpeed / _notch * (_settings.naturalScroll ? -1 : 1);
      _client.scroll(d.dx * k, d.dy * k);
    },
    onButton: _client.button,
    onFeedback: _buzz,
  );

  StreamSubscription<GyroscopeEvent>? _gyro;
  DateTime? _lastSample;
  bool _noGyro = false;
  late final AppLifecycleListener _lifecycle;

  void _buzz() {
    if (_settings.haptics) unawaited(HapticFeedback.lightImpact());
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onPause: () {
        _gestures.cancel();
        _stopAir();
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _gestures.cancel();
    unawaited(_gyro?.cancel());
    super.dispose();
  }

  void _stopAir() {
    unawaited(_gyro?.cancel());
    if (mounted) setState(() => _gyro = null);
  }

  void _toggleAir() {
    if (_gyro != null) return _stopAir();
    _lastSample = null;
    setState(() {
      _noGyro = false;
      _gyro = gyroscopeEventStream(samplingPeriod: SensorInterval.gameInterval)
          .listen(
            _onGyro,
            onError: (Object _) {
              _stopAir();
              if (mounted) setState(() => _noGyro = true);
            },
            cancelOnError: true,
          );
    });
  }

  void _onGyro(GyroscopeEvent e) {
    final last = _lastSample;
    _lastSample = e.timestamp;
    if (last == null) return;
    final seconds = (e.timestamp.difference(last).inMicroseconds / 1e6).clamp(
      0.0,
      0.1,
    );
    // Below this the hand is still and the sensor only drifts.
    double rate(double v) => v.abs() < 0.02 ? 0 : v;
    final k = 1600 * _settings.airSpeed * seconds; // pixels per radian
    final dx = -rate(e.z) * k, dy = -rate(e.x) * k;
    if (dx != 0 || dy != 0) _client.move(dx, dy);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.orientationOf(context) == Orientation.landscape;
    final pad = Semantics(
      label: 'Touchpad',
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) =>
            _gestures.down(e.pointer, e.localPosition, e.timeStamp),
        onPointerMove: (e) => _gestures.move(e.pointer, e.localPosition),
        onPointerUp: (e) => _gestures.up(e.pointer, e.timeStamp),
        onPointerCancel: (_) => _gestures.cancel(),
        child: Container(
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(cardRadius),
          ),
          alignment: Alignment.bottomCenter,
          padding: const EdgeInsets.all(18),
          child: Text(
            _noGyro
                ? 'This phone has no gyroscope'
                : 'Tap to click · two fingers scroll · tap and drag to hold',
            textAlign: TextAlign.center,
            style: Txt.label,
          ),
        ),
      ),
    );
    final left = _MouseButton('Left', PointerButton.left, _client, _buzz);
    final middle = _MouseButton('', PointerButton.middle, _client, _buzz);
    final right = _MouseButton('Right', PointerButton.right, _client, _buzz);
    final air = Semantics(
      toggled: _gyro != null,
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        color: _gyro != null ? tonal(accent, amount: 0.2) : surface,
        onTap: _toggleAir,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.screen_rotation_alt_rounded,
              size: 20,
              color: _gyro != null ? accent : textSecondary,
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                _gyro != null
                    ? 'Air mouse on: point with the phone'
                    : 'Air mouse',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Txt.label.copyWith(
                  color: _gyro != null ? accent : textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (wide) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: screenPadding),
        child: Row(
          children: [
            Expanded(flex: 4, child: pad),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                children: [
                  Expanded(child: left),
                  const SizedBox(height: 10),
                  Expanded(child: right),
                  const SizedBox(height: 10),
                  air,
                ],
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: screenPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: pad),
          const SizedBox(height: 12),
          SizedBox(
            height: 84,
            child: Row(
              children: [
                Expanded(flex: 5, child: left),
                const SizedBox(width: 10),
                Expanded(flex: 2, child: middle),
                const SizedBox(width: 10),
                Expanded(flex: 5, child: right),
              ],
            ),
          ),
          const SizedBox(height: 10),
          air,
        ],
      ),
    );
  }
}

/// A real button: down when touched, up when released, so it can hold a drag
/// while another finger moves on the pad.
class _MouseButton extends StatefulWidget {
  const _MouseButton(this.label, this.button, this.client, this.buzz);
  final String label;
  final PointerButton button;
  final RemoteClient client;
  final VoidCallback buzz;

  @override
  State<_MouseButton> createState() => _MouseButtonState();
}

class _MouseButtonState extends State<_MouseButton> {
  bool _down = false;

  void _set(bool down) {
    if (_down == down) return;
    _down = down;
    widget.client.button(widget.button, down);
    if (down) widget.buzz();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (_down) widget.client.button(widget.button, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '${widget.button.name} mouse button',
    excludeSemantics: true,
    onTap: () => widget.client.click(widget.button),
    child: Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 70),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _down ? surfaceHigh : surface,
          borderRadius: BorderRadius.circular(cardRadius),
        ),
        child: widget.label.isEmpty
            ? Container(
                width: 5,
                height: 26,
                decoration: BoxDecoration(
                  color: textMuted,
                  borderRadius: BorderRadius.circular(3),
                ),
              )
            : Text(
                widget.label,
                style: Txt.label.copyWith(color: textSecondary),
              ),
      ),
    ),
  );
}
