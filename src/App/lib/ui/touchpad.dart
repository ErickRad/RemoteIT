import 'dart:async';
import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart';
import 'package:remoteit_shared/protocol.dart';
import 'package:remoteit_shared/ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../air_mouse.dart';
import '../app_state.dart';
import '../pointer_curve.dart';
import '../touchpad_gestures.dart';

class TouchpadTab extends StatefulWidget {
  const TouchpadTab(
    this.state, {
    super.key,
    this.fullscreen = false,
    this.onFullscreen,
  });
  final AppState state;

  /// Only the pad, edge to edge.
  final bool fullscreen;
  final ValueChanged<bool>? onFullscreen;

  @override
  State<TouchpadTab> createState() => _TouchpadTabState();
}

class _TouchpadTabState extends State<TouchpadTab> {
  /// Finger travel, in logical pixels, for one wheel notch.
  static const _notch = 28.0;

  /// Change of distance between two fingers for one notch of zoom.
  static const _zoomNotch = 55.0;

  Remote get _client => widget.state.remote;
  Settings get _settings => widget.state.settings;

  final _curve = PointerCurve();

  /// Finger travel since the last scroll tick.
  double _travel = 0;
  DateTime _tickedAt = DateTime(0);

  /// A light tick per notch, like a wheel; never faster than the motor.
  void _tick(double distance) {
    if (!_settings.haptics || !_settings.scrollTicks) return;
    _travel += distance;
    if (_travel < _notch * 1.5) return;
    _travel = 0;
    final now = DateTime.now();
    if (now.difference(_tickedAt) < const Duration(milliseconds: 35)) return;
    _tickedAt = now;
    unawaited(HapticFeedback.selectionClick());
  }

  /// The middle key held with the air mouse on: tilting scrolls.
  bool _airScrolling = false;
  bool _airScrolled = false;

  void _airScroll(bool down) {
    if (down) {
      _airScrolling = true;
      _airScrolled = false;
      _buzz();
      return;
    }
    _airScrolling = false;
    if (!_airScrolled) _client.click(PointerButton.middle); // just a tap
  }

  double _zoom = 0;

  late final _gestures = TouchpadGestures(
    onMove: (d, time) {
      final moved = _settings.accelerate ? _curve.apply(d, time) : d;
      _client.move(
        moved.dx * _settings.pointerSpeed,
        moved.dy * _settings.pointerSpeed,
      );
    },
    onScroll: (d) {
      final k =
          _settings.scrollSpeed / _notch * (_settings.naturalScroll ? -1 : 1);
      _client.scroll(d.dx * k, d.dy * k);
      _tick(d.distance);
    },
    onZoom: (d) {
      _zoom += d * 120 / _zoomNotch * _settings.scrollSpeed;
      if (_zoom.abs() < 10) return;
      final amount = _zoom.truncate();
      _zoom -= amount;
      _client.zoom(amount);
    },
    onSwipe: (s) => _client.press(switch (s) {
      Swipe.up => const [RemoteKey.overview],
      Swipe.down => const [RemoteKey.showDesktop],
      Swipe.right => const [RemoteKey.alt, RemoteKey.tab],
      Swipe.left => const [RemoteKey.alt, RemoteKey.shift, RemoteKey.tab],
    }),
    onButton: _client.button,
    onFeedback: _buzz,
  );

  // --- air mouse -------------------------------------------------------------

  final _air = AirMouse();
  StreamSubscription<GyroscopeEvent>? _gyro;
  StreamSubscription<AccelerometerEvent>? _gravity;
  bool _noGyro = false;
  bool _wasOn = false;
  DateTime _pressedAt = DateTime(0);

  bool get _airOn => _gyro != null;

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
    _releaseAirButtons();
    unawaited(_gyro?.cancel());
    unawaited(_gravity?.cancel());
    super.dispose();
  }

  /// Mouse buttons held through the volume keys.
  final _airHeld = <PointerButton>{};

  void _airButton(PointerButton b, bool down) {
    if (down == _airHeld.contains(b)) return;
    _steady(down);
    if (down) {
      _airHeld.add(b);
    } else {
      _airHeld.remove(b);
    }
    _client.button(b, down);
  }

  /// Pressing and releasing a button shake the phone a little.
  void _steady(bool down) {
    _air.steady();
    if (down) _buzz();
  }

  void _releaseAirButtons() {
    for (final b in _airHeld) {
      _client.button(b, false);
    }
    _airHeld.clear();
    widget.state.airButtons.value = null;
  }

  void _stopAir() {
    _releaseAirButtons();
    _airScrolling = false;
    unawaited(_gyro?.cancel());
    unawaited(_gravity?.cancel());
    _gyro = null;
    _gravity = null;
    if (mounted) setState(() {});
  }

  void _startAir() {
    _air.pause();
    widget.state.airButtons.value = _airButton;
    setState(() {
      _noGyro = false;
      // Above 200 Hz needs HIGH_SAMPLING_RATE_SENSORS, see the manifest.
      _gyro =
          gyroscopeEventStream(
            samplingPeriod: const Duration(milliseconds: 4),
          ).listen(
            _onGyro,
            onError: (Object _) {
              _stopAir();
              if (mounted) setState(() => _noGyro = true);
            },
            cancelOnError: true,
          );
      _gravity =
          accelerometerEventStream(
            samplingPeriod: const Duration(milliseconds: 10),
          ).listen(
            (e) => _air.onGravity(e.x, e.y, e.z),
            onError: (Object _) {}, // works without, holding the phone flat
            cancelOnError: true,
          );
    });
  }

  void _onGyro(GyroscopeEvent e) {
    final d = _air.onRotation(
      e.x,
      e.y,
      e.z,
      Duration(microseconds: e.timestamp.microsecondsSinceEpoch),
      // A finger on the pad holds the pointer, so taps and scrolls do not
      // shake it and the hand can return to a comfortable position.
      held: _gestures.touching,
    );
    if (d == Offset.zero) return;
    if (_airScrolling) {
      final k = _settings.scrollSpeed * _settings.airSpeed / _notch;
      _client.scroll(d.dx * k, d.dy * k);
      if (d.distance > 0.5) _airScrolled = true;
      _tick(d.distance);
      return;
    }
    _client.move(d.dx * _settings.airSpeed, d.dy * _settings.airSpeed);
  }

  void _airDown() {
    _wasOn = _airOn;
    _pressedAt = DateTime.now();
    if (!_wasOn) _startAir();
    _buzz();
  }

  /// A tap leaves it on; holding works only while held.
  void _airUp() {
    final held =
        DateTime.now().difference(_pressedAt) >
        const Duration(milliseconds: 350);
    if (_wasOn || held) _stopAir();
  }

  // --- layout ----------------------------------------------------------------

  void _down(PointerDownEvent e, {bool strip = false}) {
    _curve.reset();
    _zoom = 0;
    _gestures
      ..inertia = _settings.inertia
      ..tapAndDrag = _settings.tapAndDrag
      ..holdForRightClick = _settings.holdForRightClick
      ..down(e.pointer, e.localPosition, e.timeStamp, strip: strip);
  }

  Widget _surface(Widget child, {bool strip = false}) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: (e) => _down(e, strip: strip),
    onPointerMove: (e) =>
        _gestures.move(e.pointer, e.localPosition, e.timeStamp),
    onPointerUp: (e) => _gestures.up(e.pointer, e.timeStamp),
    onPointerCancel: (_) => _gestures.cancel(),
    child: child,
  );

  Widget _pad() => _PadFace(
    child: Stack(
      fit: StackFit.expand,
      children: [
        Semantics(
          label: 'Touchpad',
          child: _surface(
            Container(
              alignment: Alignment.bottomCenter,
              padding: const EdgeInsets.fromLTRB(44, 18, 44, 20),
              child: Text(
                _noGyro
                    ? 'This phone has no gyroscope'
                    : 'Two fingers scroll and zoom.\nThree fingers switch windows.',
                textAlign: TextAlign.center,
                style: Txt.label,
              ),
            ),
          ),
        ),
        if (_settings.edgeScroll)
          Positioned(
            right: 0,
            top: 56,
            bottom: 0,
            width: 44,
            child: Semantics(
              label: 'Scroll strip',
              child: _surface(
                strip: true,
                Center(
                  child: Container(
                    width: 4,
                    margin: const EdgeInsets.symmetric(vertical: 20),
                    decoration: BoxDecoration(
                      color: surfaceHigh,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (widget.onFullscreen case final toggle?)
          Positioned(
            right: 4,
            top: 4,
            child: IconButton(
              tooltip: widget.fullscreen ? 'Leave full screen' : 'Full screen',
              color: textMuted,
              onPressed: () => toggle(!widget.fullscreen),
              icon: Icon(
                widget.fullscreen
                    ? Icons.close_fullscreen_rounded
                    : Icons.open_in_full_rounded,
                size: 20,
              ),
            ),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.orientationOf(context) == Orientation.landscape;
    var left = _MouseButton('Left', PointerButton.left, _client, _steady);
    final middle = _MouseButton(
      '',
      PointerButton.middle,
      _client,
      _steady,
      hold: _airOn ? _airScroll : null,
    );
    var right = _MouseButton('Right', PointerButton.right, _client, _steady);
    if (_settings.leftHanded) (left, right) = (right, left);
    final air = Semantics(
      button: true,
      toggled: _airOn,
      label: 'Air mouse',
      excludeSemantics: true,
      onTap: _airOn ? _stopAir : _startAir,
      child: Listener(
        onPointerDown: (_) => _airDown(),
        onPointerUp: (_) => _airUp(),
        onPointerCancel: (_) => _airUp(),
        child: Keycap(
          // A latching key: it stays down while on.
          down: _airOn,
          radius: cardRadius,
          color: _airOn ? accent : surfaceRaised,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.screen_rotation_alt_rounded,
                  size: 20,
                  color: _airOn ? onAccent : textSecondary,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    _airOn
                        ? 'Air mouse on. Volume keys click, middle scrolls'
                        : 'Air mouse: tap to turn on, or hold',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Txt.label.copyWith(
                      color: _airOn ? onAccent : textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (widget.fullscreen) {
      return Padding(padding: const EdgeInsets.all(8), child: _pad());
    }
    if (wide) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: screenPadding),
        child: Row(
          children: [
            Expanded(flex: 4, child: _pad()),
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
          Expanded(child: _pad()),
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
  const _MouseButton(
    this.label,
    this.button,
    this.client,
    this.buzz, {
    this.hold,
  });

  /// Takes the press instead of the button, as air scrolling does.
  final void Function(bool down)? hold;
  final String label;
  final PointerButton button;
  final Remote client;

  /// Runs before the button changes.
  final void Function(bool down) buzz;

  @override
  State<_MouseButton> createState() => _MouseButtonState();
}

class _MouseButtonState extends State<_MouseButton> {
  bool _down = false;

  void _set(bool down) {
    if (_down == down) return;
    _down = down;
    if (widget.hold case final hold?) {
      hold(down);
    } else {
      widget.buzz(down);
      widget.client.button(widget.button, down);
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (_down && widget.hold == null) {
      widget.client.button(widget.button, false);
    }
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
      child: Keycap(
        down: _down,
        radius: cardRadius,

        child: Center(
          child: widget.label.isEmpty
              ? Container(
                  width: 4,
                  height: 24,
                  decoration: BoxDecoration(
                    color: textMuted,
                    borderRadius: BorderRadius.circular(2),
                  ),
                )
              : Text(
                  widget.label,
                  style: Txt.legend.copyWith(color: textSecondary),
                ),
        ),
      ),
    ),
  );
}

/// The pad's surface: a fine grid of dots that lights up under each finger,
/// so the hand sees where the pad feels it.
class _PadFace extends StatefulWidget {
  const _PadFace({required this.child});
  final Widget child;

  @override
  State<_PadFace> createState() => _PadFaceState();
}

class _Touch {
  _Touch(this.at);
  Offset at;
  double strength = 1;
  bool lifted = false;
}

class _PadFaceState extends State<_PadFace>
    with SingleTickerProviderStateMixin {
  final _touches = <int, _Touch>{};
  final _repaint = ValueNotifier(0);
  late final Ticker _fade;

  @override
  void initState() {
    super.initState();
    _fade = createTicker(_tick);
  }

  Duration _last = Duration.zero;
  bool _reduced = false; // read in build: a lifted finger may outlive the page

  void _put(PointerEvent e) {
    (_touches[e.pointer] ??= _Touch(e.localPosition))
      ..at = e.localPosition
      ..strength = 1
      ..lifted = false;
    _repaint.value++;
  }

  void _lift(PointerEvent e) {
    final touch = _touches[e.pointer];
    if (touch == null) return;
    if (_reduced) {
      _touches.remove(e.pointer);
    } else {
      touch.lifted = true;
      if (!_fade.isActive) {
        _last = Duration.zero;
        unawaited(_fade.start());
      }
    }
    _repaint.value++;
  }

  void _tick(Duration now) {
    final dt = (now - _last).inMicroseconds / 1e6;
    _last = now;
    for (final t in _touches.values.where((t) => t.lifted)) {
      t.strength -= dt / 0.28;
    }
    _touches.removeWhere((_, t) => t.strength <= 0);
    if (!_touches.values.any((t) => t.lifted)) _fade.stop();
    _repaint.value++;
  }

  @override
  void dispose() {
    _fade.dispose();
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _reduced = Motion.reduced(context);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _put,
      onPointerMove: _put,
      onPointerUp: _lift,
      onPointerCancel: _lift,
      child: CustomPaint(
        painter: _DotGrid(_touches, _repaint),
        child: widget.child,
      ),
    );
  }
}

class _DotGrid extends CustomPainter {
  _DotGrid(this.touches, Listenable repaint) : super(repaint: repaint);
  final Map<int, _Touch> touches;

  static const _gap = 18.0, _reach = 84.0;
  static final _base = Paint()
    ..color = hairlineStrong
    ..strokeWidth = 2.4
    ..strokeCap = StrokeCap.round;

  Size? _size;
  List<Offset> _dots = const [];

  @override
  void paint(Canvas canvas, Size size) {
    final pad = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(cardRadius),
    );
    canvas.drawRRect(pad, Paint()..color = surface);
    final cols = (size.width / _gap).floor(),
        rows = (size.height / _gap).floor();
    final x0 = (size.width - (cols - 1) * _gap) / 2;
    final y0 = (size.height - (rows - 1) * _gap) / 2;
    if (_size != size) {
      _size = size;
      _dots = [
        for (var r = 0; r < rows; r++)
          for (var c = 0; c < cols; c++) Offset(x0 + c * _gap, y0 + r * _gap),
      ];
    }
    canvas.drawPoints(PointMode.points, _dots, _base);
    // Under a finger the dots come up a little, so the hand sees where it is.
    final lit = Paint();
    for (final t in touches.values) {
      final s = t.strength.clamp(0.0, 1.0);
      final c0 = ((t.at.dx - _reach - x0) / _gap).ceil().clamp(0, cols);
      final c1 = ((t.at.dx + _reach - x0) / _gap).floor().clamp(-1, cols - 1);
      final r0 = ((t.at.dy - _reach - y0) / _gap).ceil().clamp(0, rows);
      final r1 = ((t.at.dy + _reach - y0) / _gap).floor().clamp(-1, rows - 1);
      for (var r = r0; r <= r1; r++) {
        for (var c = c0; c <= c1; c++) {
          final dot = Offset(x0 + c * _gap, y0 + r * _gap);
          final near = 1 - (dot - t.at).distance / _reach;
          if (near <= 0) continue;
          final k = near * near * s;
          lit.color = Color.lerp(hairlineStrong, textSecondary, k)!;
          canvas.drawCircle(dot, 1.2 + 0.6 * k, lit);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_DotGrid old) => false;
}
