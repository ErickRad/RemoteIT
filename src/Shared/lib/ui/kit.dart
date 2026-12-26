import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'colors.dart';

/// Keys, pads and quiet cards: the parts of a keyboard and a trackpad.

abstract final class Motion {
  static const fast = Duration(milliseconds: 180);
  static const medium = Duration(milliseconds: 320);
  static const curve = Curves.easeOutCubic;

  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}

abstract final class Txt {
  // Scale: 13 · 15 · 17 · 20 · 32, condensed for headings like key legends.
  static const title = TextStyle(
    fontFamily: displayFont,
    color: textPrimary,
    fontSize: 32,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.3,
    height: 1.05,
  );
  static const sectionHeader = TextStyle(
    fontFamily: displayFont,
    color: textSecondary,
    fontSize: 17,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.1,
  );
  static const cardTitle = TextStyle(
    fontFamily: displayFont,
    color: textPrimary,
    fontSize: 20,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
  );
  static const rowTitle = TextStyle(
    fontFamily: bodyFont,
    color: textPrimary,
    fontSize: 17,
    fontWeight: FontWeight.w500,
  );
  static const label = TextStyle(
    fontFamily: bodyFont,
    color: textMuted,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.3,
  );
  static const body = TextStyle(
    fontFamily: bodyFont,
    color: textSecondary,
    fontSize: 15.5,
    height: 1.45,
  );

  /// What is printed on a key.
  static const legend = TextStyle(
    fontFamily: displayFont,
    color: textPrimary,
    fontSize: 16,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.2,
  );

  static TextStyle number(double size, {Color color = textPrimary}) =>
      TextStyle(
        fontFamily: displayFont,
        color: color,
        fontSize: size,
        fontWeight: FontWeight.w700,
        height: 1,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
}

/// The name, with "IT" set on a small key.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.fontSize = 20, this.suffix});
  final double fontSize;
  final String? suffix;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontFamily: displayFont,
      fontSize: fontSize,
      fontWeight: FontWeight.w600,
      color: textPrimary,
      height: 1,
    );
    return Semantics(
      label: suffix == null ? 'RemoteIT' : 'RemoteIT $suffix',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Remote', style: style),
          SizedBox(width: fontSize * 0.2),
          Container(
            padding: EdgeInsets.fromLTRB(
              fontSize * 0.24,
              fontSize * 0.14,
              fontSize * 0.24,
              fontSize * 0.1,
            ),
            decoration: BoxDecoration(
              border: Border.all(color: textSecondary, width: 1.2),
              borderRadius: BorderRadius.circular(fontSize * 0.22),
            ),
            child: Text('IT', style: style.copyWith(fontSize: fontSize * 0.78)),
          ),
          if (suffix != null) ...[
            SizedBox(width: fontSize * 0.45),
            Text(
              suffix!,
              style: style.copyWith(
                color: textMuted,
                fontWeight: FontWeight.w500,
                fontSize: fontSize * 0.8,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A key: a plain face that settles a little and darkens under the finger.
class Keycap extends StatelessWidget {
  const Keycap({
    super.key,
    required this.child,
    this.down = false,
    this.color = surfaceRaised,
    this.radius = controlRadius,
  });

  final Widget child;
  final bool down;
  final Color color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final time = Motion.reduced(context)
        ? Duration.zero
        : const Duration(milliseconds: 70);
    return AnimatedScale(
      scale: down ? 0.97 : 1,
      duration: time,
      curve: Curves.easeOut,
      child: AnimatedContainer(
        duration: time,
        decoration: BoxDecoration(
          color: down ? Color.lerp(color, Colors.black, 0.18) : color,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: child,
      ),
    );
  }
}

class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.onTap,
    this.color = surface,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Material(
    color: color,
    borderRadius: BorderRadius.circular(cardRadius),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      splashColor: rippleColor,
      highlightColor: rippleColor,
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// A titled group of rows, set on the page itself and divided by hairlines.
class Section extends StatelessWidget {
  const Section({super.key, this.title, this.trailing, required this.children});

  final String? title;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (title != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(title!, style: Txt.sectionHeader),
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      for (final (i, child) in children.indexed) ...[
        if (i > 0) const Divider(height: 1, thickness: 1, color: hairline),
        child,
      ],
    ],
  );
}

class ControlRow extends StatelessWidget {
  const ControlRow({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleColor = textMuted,
    this.control,
    this.below,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final Color subtitleColor;
  final Widget? control;
  final Widget? below;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true, // each row is read and tapped on its own
    child: _row(),
  );

  Widget _row() => InkWell(
    onTap: onTap,
    splashColor: rippleColor,
    highlightColor: rippleColor,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Txt.rowTitle,
                    ),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          subtitle!,
                          style: Txt.label.copyWith(color: subtitleColor),
                        ),
                      ),
                  ],
                ),
              ),
              if (control != null) ...[
                const SizedBox(width: 16),
                control!,
              ] else if (onTap != null)
                // Rows sit on the page, so the arrow is what says "tap me".
                const Icon(
                  Icons.chevron_right_rounded,
                  color: textMuted,
                  size: 22,
                ),
            ],
          ),
          if (below != null) ...[const SizedBox(height: 10), below!],
        ],
      ),
    ),
  );
}

class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: ControlRow(
      title: title,
      subtitle: subtitle,
      onTap: () => onChanged(!value),
      control: AppSwitch(value: value, onChanged: onChanged),
    ),
  );
}

class AppSwitch extends StatelessWidget {
  const AppSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: value,
    child: GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        onChanged(!value);
      },
      child: AnimatedContainer(
        duration: Motion.fast,
        curve: Motion.curve,
        width: 46,
        height: 28,
        padding: const EdgeInsets.all(4),
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: value ? accent : surfaceHigh,
        ),
        child: SizedBox.square(
          dimension: 20,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: value ? onAccent : textMuted,
            ),
          ),
        ),
      ),
    ),
  );
}

class Segmented<T> extends StatelessWidget {
  const Segmented({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    height: 48,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: surfaceRaised,
      borderRadius: BorderRadius.circular(controlRadius),
    ),
    child: Row(
      children: [
        for (final (option, label) in options)
          Expanded(
            child: Semantics(
              selected: option == value,
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(option),
                child: AnimatedContainer(
                  duration: Motion.fast,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: option == value ? surfaceHigh : surfaceRaised,
                    borderRadius: BorderRadius.circular(controlRadius - 3),
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: option == value ? textPrimary : textMuted,
                      fontSize: 13,
                      fontWeight: option == value
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// The state of the link: a dot and a word, nothing around them.
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    this.busy = false,
  });

  final String label;
  final Color color;
  final bool busy;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      PulseDot(color: color, active: busy),
      const SizedBox(width: 2),
      Flexible(
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Txt.label.copyWith(color: textSecondary),
        ),
      ),
    ],
  );
}

class PulseDot extends StatefulWidget {
  const PulseDot({super.key, required this.color, this.active = false});
  final Color color;
  final bool active;

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  void _sync() {
    final run = widget.active && !Motion.reduced(context);
    if (run && !_c.isAnimating) _c.repeat(reverse: true);
    if (!run && _c.isAnimating) _c.animateBack(0, duration: Motion.fast);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(PulseDot old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 15,
    child: Center(
      child: FadeTransition(
        opacity: Tween(begin: 1.0, end: 0.35).animate(_c),
        child: AnimatedContainer(
          duration: Motion.medium,
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: widget.color,
            shape: BoxShape.circle,
          ),
        ),
      ),
    ),
  );
}

class IconBadge extends StatelessWidget {
  const IconBadge({
    super.key,
    required this.icon,
    this.color = textSecondary,
    this.size = 44,
  });

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: surfaceRaised,
      borderRadius: BorderRadius.circular(controlRadius),
    ),
    child: Icon(icon, color: color, size: size * 0.46),
  );
}

/// Something needs attention; [action] is how to fix it. A coloured rule at the
/// side says how serious it is.
class Notice extends StatelessWidget {
  const Notice({
    super.key,
    required this.title,
    required this.message,
    this.color = statusWarning,
    this.action,
  });

  final String title;
  final String message;
  final Color color;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 2, 0, 2),
    decoration: BoxDecoration(
      border: Border(left: BorderSide(color: color, width: 2)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Txt.rowTitle),
        const SizedBox(height: 4),
        Text(message, style: Txt.body),
        if (action != null) ...[const SizedBox(height: 14), action!],
      ],
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    required this.message,
    this.action,
  });

  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(28),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, textAlign: TextAlign.center, style: Txt.cardTitle),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Text(message, textAlign: TextAlign.center, style: Txt.body),
        ),
        if (action != null) ...[const SizedBox(height: 22), action!],
      ],
    ),
  );
}

/// The 6 digits of a pairing, spaced to be read aloud.
class PairingDigits extends StatelessWidget {
  const PairingDigits(this.code, {super.key});
  final String code;

  @override
  Widget build(BuildContext context) => Semantics(
    label: code.split('').join(' '),
    excludeSemantics: true,
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 20),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: surfaceRaised,
        borderRadius: BorderRadius.circular(controlRadius),
      ),
      child: FittedBox(
        child: Text(
          '${code.substring(0, 3)} ${code.substring(3)}',
          style: Txt.number(40).copyWith(letterSpacing: 4),
        ),
      ),
    ),
  );
}
