import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'colors.dart';

/// Ported from Secatech's and Invicta Carbon's widget kits.

abstract final class Motion {
  static const fast = Duration(milliseconds: 180);
  static const medium = Duration(milliseconds: 320);
  static const curve = Curves.easeOutCubic;

  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}

abstract final class Txt {
  static const title = TextStyle(
    color: textPrimary,
    fontSize: 28,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
    height: 1.1,
  );
  static const sectionHeader = TextStyle(
    color: textPrimary,
    fontSize: 15,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.1,
  );
  static const cardTitle = TextStyle(
    color: textPrimary,
    fontSize: 17,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
  );
  static const rowTitle = TextStyle(
    color: textPrimary,
    fontSize: 16,
    fontWeight: FontWeight.w500,
  );
  static const label = TextStyle(
    color: textMuted,
    fontSize: 13,
    fontWeight: FontWeight.w500,
    height: 1.3,
  );
  static const body = TextStyle(
    color: textSecondary,
    fontSize: 14.5,
    height: 1.4,
  );

  static TextStyle number(double size, {Color color = textPrimary}) =>
      TextStyle(
        color: color,
        fontSize: size,
        fontWeight: FontWeight.w700,
        height: 1,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
}

class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.fontSize = 20, this.suffix});
  final double fontSize;
  final String? suffix;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        const TextSpan(text: 'Remote'),
        const TextSpan(
          text: 'IT',
          style: TextStyle(fontWeight: FontWeight.w800, color: accent),
        ),
        if (suffix != null)
          TextSpan(
            text: '  $suffix',
            style: TextStyle(color: textMuted, fontSize: fontSize * 0.7),
          ),
      ],
    ),
    maxLines: 1,
    style: TextStyle(
      fontSize: fontSize,
      color: textPrimary,
      letterSpacing: -0.2,
      height: 1,
    ),
  );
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

/// A titled group of rows on one card.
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
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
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
      Material(
        color: surface,
        borderRadius: BorderRadius.circular(cardRadius),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, child) in children.indexed) ...[
                if (i > 0)
                  const Divider(
                    height: 1,
                    thickness: 1,
                    indent: 16,
                    endIndent: 16,
                    color: hairline,
                  ),
                child,
              ],
            ],
          ),
        ),
      ),
    ],
  );
}

class ControlRow extends StatelessWidget {
  const ControlRow({
    super.key,
    required this.title,
    this.icon,
    this.iconColor = textSecondary,
    this.subtitle,
    this.subtitleColor = textMuted,
    this.control,
    this.below,
    this.onTap,
  });

  final String title;
  final IconData? icon;
  final Color iconColor;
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
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, color: iconColor, size: 22),
                const SizedBox(width: 16),
              ],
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
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          subtitle!,
                          style: Txt.label.copyWith(color: subtitleColor),
                        ),
                      ),
                  ],
                ),
              ),
              if (control != null) ...[const SizedBox(width: 12), control!],
            ],
          ),
          if (below != null) ...[const SizedBox(height: 8), below!],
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
    this.icon,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: ControlRow(
      title: title,
      subtitle: subtitle,
      icon: icon,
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
        width: 50,
        height: 30,
        padding: const EdgeInsets.all(3),
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(15),
          color: value ? accent : hairlineStrong,
        ),
        child: const SizedBox.square(
          dimension: 24,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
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
  Widget build(BuildContext context) => AnimatedContainer(
    duration: Motion.medium,
    padding: const EdgeInsets.fromLTRB(7, 5, 10, 5),
    decoration: BoxDecoration(
      color: tonal(color),
      borderRadius: BorderRadius.circular(100),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PulseDot(color: color, active: busy),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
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
    this.color = accent,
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
    decoration: const BoxDecoration(
      color: surfaceRaised,
      shape: BoxShape.circle,
    ),
    child: Icon(icon, color: color, size: size * 0.5),
  );
}

/// Something needs attention; [action] is how to fix it.
class Notice extends StatelessWidget {
  const Notice({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.error_outline_rounded,
    this.color = statusWarning,
    this.action,
  });

  final String title;
  final String message;
  final IconData icon;
  final Color color;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: tonal(color, amount: 0.1),
      borderRadius: BorderRadius.circular(cardRadius),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 22),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Txt.sectionHeader),
              const SizedBox(height: 4),
              Text(message, style: Txt.body),
              if (action != null) ...[const SizedBox(height: 12), action!],
            ],
          ),
        ),
      ],
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(28),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconBadge(icon: icon, size: 64),
        const SizedBox(height: 16),
        Text(title, textAlign: TextAlign.center, style: Txt.cardTitle),
        const SizedBox(height: 6),
        Text(message, textAlign: TextAlign.center, style: Txt.body),
        if (action != null) ...[const SizedBox(height: 20), action!],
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
