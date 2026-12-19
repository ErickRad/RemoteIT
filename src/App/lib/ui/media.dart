import 'package:flutter/material.dart';
import 'package:remoteit_shared/protocol.dart';
import 'package:remoteit_shared/ui.dart';

import '../app_state.dart';
import 'key_button.dart';

class MediaTab extends StatelessWidget {
  const MediaTab(this.state, {super.key});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    Widget key(
      RemoteKey key,
      IconData icon,
      String label, {
      double size = 30,
      bool repeats = false,
      Color color = surface,
    }) => KeyButton(
      icon: icon,
      iconSize: size,
      semantics: label,
      color: color,
      haptics: state.settings.haptics,
      repeats: repeats,
      onPress: () => state.client.press([key]),
    );

    Widget row(double height, List<Widget> keys) => SizedBox(
      height: height,
      child: Row(
        children: [
          for (final (i, k) in keys.indexed) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(child: k),
          ],
        ],
      ),
    );

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: screenPadding),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row(120, [
                key(
                  RemoteKey.previousTrack,
                  Icons.skip_previous_rounded,
                  'Previous track',
                ),
                key(
                  RemoteKey.playPause,
                  Icons.play_arrow_rounded,
                  'Play or pause',
                  size: 52,
                  color: surfaceRaised,
                ),
                key(RemoteKey.nextTrack, Icons.skip_next_rounded, 'Next track'),
              ]),
              const SizedBox(height: 12),
              row(84, [
                key(
                  RemoteKey.volumeDown,
                  Icons.volume_down_rounded,
                  'Volume down',
                  repeats: true,
                ),
                key(RemoteKey.mute, Icons.volume_off_rounded, 'Mute'),
                key(
                  RemoteKey.volumeUp,
                  Icons.volume_up_rounded,
                  'Volume up',
                  repeats: true,
                ),
              ]),
              const SizedBox(height: 28),
              const Text('Presentation', style: Txt.sectionHeader),
              const SizedBox(height: 10),
              row(84, [
                key(
                  RemoteKey.pageUp,
                  Icons.chevron_left_rounded,
                  'Previous slide',
                ),
                key(
                  RemoteKey.f5,
                  Icons.slideshow_rounded,
                  'Start presentation',
                ),
                key(
                  RemoteKey.pageDown,
                  Icons.chevron_right_rounded,
                  'Next slide',
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
