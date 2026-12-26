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
                    title: 'Pointer speed',
                    value: s.pointerSpeed,
                    onChanged: (v) =>
                        state.settings = s.copyWith(pointerSpeed: v),
                  ),
                  _Speed(
                    title: 'Scroll speed',
                    value: s.scrollSpeed,
                    onChanged: (v) =>
                        state.settings = s.copyWith(scrollSpeed: v),
                  ),
                  _Speed(
                    title: 'Air mouse speed',
                    value: s.airSpeed,
                    onChanged: (v) => state.settings = s.copyWith(airSpeed: v),
                  ),
                  SwitchRow(
                    title: 'Pointer acceleration',
                    subtitle: 'Fast fingers go further, slow ones are precise',
                    value: s.accelerate,
                    onChanged: (v) =>
                        state.settings = s.copyWith(accelerate: v),
                  ),
                  SwitchRow(
                    title: 'Scroll inertia',
                    subtitle: 'The page keeps sliding after a flick',
                    value: s.inertia,
                    onChanged: (v) => state.settings = s.copyWith(inertia: v),
                  ),
                  SwitchRow(
                    title: 'Natural scrolling',
                    subtitle: 'The page follows your fingers',
                    value: s.naturalScroll,
                    onChanged: (v) =>
                        state.settings = s.copyWith(naturalScroll: v),
                  ),
                  SwitchRow(
                    title: 'Scroll strip',
                    subtitle: 'Scroll with one finger on the right edge',
                    value: s.edgeScroll,
                    onChanged: (v) =>
                        state.settings = s.copyWith(edgeScroll: v),
                  ),
                  SwitchRow(
                    title: 'Tap and drag',
                    subtitle: 'Turn off to make taps click a little faster',
                    value: s.tapAndDrag,
                    onChanged: (v) =>
                        state.settings = s.copyWith(tapAndDrag: v),
                  ),
                  SwitchRow(
                    title: 'Hold for right click',
                    value: s.holdForRightClick,
                    onChanged: (v) =>
                        state.settings = s.copyWith(holdForRightClick: v),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              Section(
                title: 'Buttons',
                children: [
                  SwitchRow(
                    title: 'Volume buttons',
                    subtitle:
                        'Change the volume of the computer. With the air mouse on they click, down for left and up for right, and the middle key scrolls',
                    value: s.volumeKeys,
                    onChanged: (v) =>
                        state.settings = s.copyWith(volumeKeys: v),
                  ),
                  SwitchRow(
                    title: 'Swap left and right',
                    subtitle:
                        'For the left hand: the main button goes to the right, and so do the volume buttons',
                    value: s.leftHanded,
                    onChanged: (v) =>
                        state.settings = s.copyWith(leftHanded: v),
                  ),
                  SwitchRow(
                    title: 'Vibrate on clicks and keys',
                    value: s.haptics,
                    onChanged: (v) => state.settings = s.copyWith(haptics: v),
                  ),
                  SwitchRow(
                    title: 'Scroll ticks',
                    subtitle:
                        'A light tick while scrolling, like a wheel. Needs vibration on',
                    value: s.scrollTicks,
                    onChanged: (v) =>
                        state.settings = s.copyWith(scrollTicks: v),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              Section(
                title: 'Opening',
                children: [
                  SwitchRow(
                    title: 'Open the last computer',
                    subtitle:
                        'RemoteIT goes straight to it when it is on this network',
                    value: s.openLast,
                    onChanged: (v) => state.settings = s.copyWith(openLast: v),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              Section(
                title: 'Security',
                children: [
                  SwitchRow(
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
    required this.title,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => ControlRow(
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
