import 'package:flutter/material.dart';
import 'package:remoteit_shared/ui.dart';

import '../app_state.dart';
import 'lock.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen(this.state, {super.key});
  final AppState state;

  Future<void> _setLock(BuildContext context, bool on) async {
    // Turning it on proves it works; turning it off proves who is asking.
    final ok = await authenticate(
      state,
      on ? 'Turn on the lock' : 'Turn off the lock',
    );
    if (ok ?? !on) {
      state.settings = state.settings.copyWith(requireUnlock: on);
    } else if (ok == null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Set up a screen lock on this phone first'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final s = state.settings;
          return ListView(
            padding: const EdgeInsets.fromLTRB(
              screenPadding,
              8,
              screenPadding,
              28,
            ),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  tooltip: 'Back',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
              ),
              const SizedBox(height: 10),
              Semantics(
                header: true,
                child: const Text('Settings', style: Txt.title),
              ),
              const SizedBox(height: 20),
              Section(
                title: 'Touchpad',
                children: [
                  _Speed(
                    icon: Icons.mouse_outlined,
                    title: 'Pointer speed',
                    value: s.pointerSpeed,
                    onChanged: (v) =>
                        state.settings = s.copyWith(pointerSpeed: v),
                  ),
                  _Speed(
                    icon: Icons.swap_vert_rounded,
                    title: 'Scroll speed',
                    value: s.scrollSpeed,
                    onChanged: (v) =>
                        state.settings = s.copyWith(scrollSpeed: v),
                  ),
                  _Speed(
                    icon: Icons.screen_rotation_alt_rounded,
                    title: 'Air mouse speed',
                    value: s.airSpeed,
                    onChanged: (v) => state.settings = s.copyWith(airSpeed: v),
                  ),
                  SwitchRow(
                    icon: Icons.touch_app_outlined,
                    title: 'Natural scrolling',
                    subtitle: 'The page follows your fingers',
                    value: s.naturalScroll,
                    onChanged: (v) =>
                        state.settings = s.copyWith(naturalScroll: v),
                  ),
                  SwitchRow(
                    icon: Icons.vibration_rounded,
                    title: 'Vibrate on clicks and keys',
                    value: s.haptics,
                    onChanged: (v) => state.settings = s.copyWith(haptics: v),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              Section(
                title: 'Security',
                children: [
                  SwitchRow(
                    icon: Icons.fingerprint_rounded,
                    title: 'Lock RemoteIT',
                    subtitle:
                        'Ask for fingerprint, face or screen lock every time it opens',
                    value: s.requireUnlock,
                    onChanged: (v) => _setLock(context, v),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    ),
  );
}

class _Speed extends StatelessWidget {
  const _Speed({
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => ControlRow(
    icon: icon,
    title: title,
    control: Text(
      '${value.toStringAsFixed(2)}×',
      style: Txt.number(14, color: textSecondary),
    ),
    below: Slider(
      min: 0.25,
      max: 4,
      divisions: 15,
      value: value,
      label: title,
      onChanged: onChanged,
    ),
  );
}
