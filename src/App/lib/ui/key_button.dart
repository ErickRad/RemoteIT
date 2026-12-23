import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:remoteit_shared/ui.dart';

/// A key that repeats while held, like on a keyboard.
class KeyButton extends StatefulWidget {
  const KeyButton({
    super.key,
    this.label,
    this.icon,
    required this.semantics,
    required this.onPress,
    this.onRelease,
    this.haptics = true,
    this.selected = false,
    this.repeats = false,
    this.iconSize = 22,
    this.color = surfaceRaised,
  });

  final String? label;
  final IconData? icon;
  final String semantics;

  /// Called on touch, and again while held when [repeats].
  final VoidCallback onPress;
  final VoidCallback? onRelease;
  final bool haptics, selected, repeats;
  final double iconSize;
  final Color color;

  @override
  State<KeyButton> createState() => _KeyButtonState();
}

class _KeyButtonState extends State<KeyButton> {
  Timer? _repeat, _wait;
  bool _down = false;
  Offset _at = Offset.zero;

  /// Android waits 100 ms before a tap counts inside a list. Here the key goes
  /// down at once, or after just enough to tell a press from a scroll.
  void _pointerDown(PointerDownEvent e) {
    _at = e.position;
    final list = Scrollable.maybeOf(context)?.position;
    if (list != null && list.maxScrollExtent > 0) {
      _wait = Timer(const Duration(milliseconds: 35), _press);
    } else {
      _press();
    }
  }

  void _pointerMove(PointerMoveEvent e) {
    final moved = (e.position - _at).distance;
    if (_down ? moved > 40 : moved > 8) _pointerCancel();
  }

  void _pointerUp(PointerUpEvent _) {
    if (_wait?.isActive ?? false) {
      _wait!.cancel();
      _press();
    }
    _release();
  }

  void _pointerCancel([Object? _]) {
    _wait?.cancel();
    _release();
  }

  void _press() {
    if (widget.haptics) unawaited(HapticFeedback.lightImpact());
    setState(() => _down = true);
    widget.onPress();
    if (!widget.repeats) return;
    _repeat = Timer(const Duration(milliseconds: 420), () {
      _repeat = Timer.periodic(
        const Duration(milliseconds: 50),
        (_) => widget.onPress(),
      );
    });
  }

  void _release() {
    if (!_down) return;
    _repeat?.cancel();
    setState(() => _down = false);
    widget.onRelease?.call();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _repeat?.cancel();
    if (_down) widget.onRelease?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.selected ? onAccent : textPrimary;
    return Semantics(
      button: true,
      toggled: widget.selected ? true : null,
      label: widget.semantics,
      excludeSemantics: true,
      onTap: () {
        widget.onPress();
        widget.onRelease?.call();
      },
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _pointerDown,
        onPointerMove: _pointerMove,
        onPointerUp: _pointerUp,
        onPointerCancel: _pointerCancel,
        child: Keycap(
          down: _down,
          color: widget.selected ? accent : widget.color,
          child: Center(
            child: widget.icon != null
                ? Icon(widget.icon, size: widget.iconSize, color: color)
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        widget.label ?? '',
                        maxLines: 1,
                        style: Txt.legend.copyWith(color: color),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
