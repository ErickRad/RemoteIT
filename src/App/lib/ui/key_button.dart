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
    this.color = surface,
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
  Timer? _repeat;
  bool _down = false;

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
    _repeat?.cancel();
    if (_down) widget.onRelease?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.selected ? accent : textPrimary;
    return Semantics(
      button: true,
      toggled: widget.selected ? true : null,
      label: widget.semantics,
      excludeSemantics: true,
      onTap: () {
        widget.onPress();
        widget.onRelease?.call();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _press(),
        onTapUp: (_) => _release(),
        onTapCancel: _release,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 80),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _down
                ? surfaceHigh
                : widget.selected
                ? tonal(accent, amount: 0.22)
                : widget.color,
            borderRadius: BorderRadius.circular(controlRadius),
          ),
          child: widget.icon != null
              ? Icon(widget.icon, size: widget.iconSize, color: color)
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      widget.label ?? '',
                      maxLines: 1,
                      style: TextStyle(
                        color: color,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
