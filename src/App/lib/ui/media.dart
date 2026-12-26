import 'dart:async';

import 'package:flutter/material.dart';
import 'package:remoteit_shared/protocol.dart';
import 'package:remoteit_shared/ui.dart';

import '../app_state.dart';
import 'key_button.dart';

class MediaTab extends StatefulWidget {
  const MediaTab(this.state, {super.key});
  final AppState state;

  @override
  State<MediaTab> createState() => _MediaTabState();
}

class _MediaTabState extends State<MediaTab> {
  AppState get state => widget.state;
  Map<String, dynamic> _now = const {};
  Timer? _poll;
  bool _asking = false;

  /// Set while the finger is on the slider; the computer's answer waits.
  double? _volume;
  bool _sending = false, _dragging = false;

  /// Where the finger is taking the track, while it drags the bar.
  int? _scrub;

  /// Redraws the presentation clock.
  Timer? _talkTick;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
    if (state.talk.isRunning) _tickTalk();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _clock?.cancel();
    _talkTick?.cancel();
    super.dispose();
  }

  void _tickTalk() => _talkTick ??= Timer.periodic(
    const Duration(seconds: 1),
    (_) => setState(() {}),
  );

  void _slide(RemoteKey key) {
    state.remote.press([key]);
    state.startTalk();
    _tickTalk();
  }

  void _resetTalk() {
    _talkTick?.cancel();
    _talkTick = null;
    state.resetTalk();
  }

  Future<void> _seek(int by, int from, int length) async {
    final to = (from + by).clamp(0, length);
    setState(() {
      _now = {..._now, 'position': to};
      _at = DateTime.now();
    });
    final answer = await state.remote.request('seek', {'by': to - from});
    if (!mounted) return;
    if (answer['error'] case final String error) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error)));
    }
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    if (_asking || !state.remote.hasServices || !state.remote.connected) return;
    _asking = true;
    final now = await state.remote.request('media');
    _asking = false;
    if (mounted && now['error'] == null) {
      setState(() {
        _now = now;
        _at = DateTime.now();
      });
      _keepTime();
    }
  }

  /// One request at a time, always ending with the newest value.
  Future<void> _sendVolume(double value) async {
    setState(() => _volume = value);
    if (_sending) return;
    _sending = true;
    int? sent;
    while (mounted && _volume!.round() != sent) {
      sent = _volume!.round();
      await state.remote.request('volume', {'percent': sent});
    }
    _sending = false;
    if (mounted && !_dragging) setState(() => _volume = null);
  }

  /// When [_now] came, to move the progress on between answers.
  DateTime _at = DateTime.now();
  Timer? _clock;

  void _keepTime() {
    final moving = _now['playing'] == true && _now['length'] is int;
    if (moving && _clock == null) {
      _clock = Timer.periodic(
        const Duration(milliseconds: 500),
        (_) => setState(() {}),
      );
    } else if (!moving) {
      _clock?.cancel();
      _clock = null;
    }
  }

  static String _time(int ms) {
    final s = ms ~/ 1000;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  Widget _playing() {
    final title = _now['title'] as String?;
    final player = _now['player'] as String?;
    final length = _now['length'] as int?;
    var position = _now['position'] as int?;
    if (position != null && length != null && _now['playing'] == true) {
      position += DateTime.now().difference(_at).inMilliseconds;
      position = position.clamp(0, length);
    }
    if (title == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              state.remote.hasServices ? 'Nothing playing' : 'Media keys',
              style: Txt.title.copyWith(color: textSecondary),
            ),
            const SizedBox(height: 8),
            Text(
              state.remote.hasServices
                  ? 'Start something on the computer and it shows here.'
                  : 'They work with any player. The song shows here when RemoteIT Receiver is on the computer.',
              style: Txt.body,
            ),
          ],
        ),
      );
    }
    return Semantics(
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (player != null) ...[
            Text(
              player[0].toUpperCase() + player.substring(1),
              style: Txt.label,
            ),
            const SizedBox(height: 6),
          ],
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Txt.title,
          ),
          if (_now['artist'] case final String artist) ...[
            const SizedBox(height: 6),
            Text(
              artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Txt.rowTitle.copyWith(color: textSecondary),
            ),
          ],
          if (_now['album'] case final String album)
            Text(
              album,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Txt.label,
            ),
          if (length != null && length > 0 && position != null) ...[
            const SizedBox(height: 8),
            _bar(position, length),
            Row(
              children: [
                Text(
                  _time(_scrub ?? position),
                  style: Txt.number(13, color: textMuted),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Back 10 seconds',
                  onPressed: () => _seek(-10000, position!, length),
                  icon: const Icon(Icons.replay_10_rounded, size: 22),
                ),
                IconButton(
                  tooltip: 'Forward 10 seconds',
                  onPressed: () => _seek(10000, position!, length),
                  icon: const Icon(Icons.forward_10_rounded, size: 22),
                ),
                const Spacer(),
                Text(_time(length), style: Txt.number(13, color: textMuted)),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// The progress of the track; dragging it or tapping it seeks.
  Widget _bar(int position, int length) => LayoutBuilder(
    builder: (context, box) {
      int at(Offset p) =>
          (p.dx / box.maxWidth * length).round().clamp(0, length);
      final shown = _scrub ?? position;
      return Semantics(
        slider: true,
        label: 'Position in the track',
        value: _time(shown),
        onIncrease: () => _seek(10000, position, length),
        onDecrease: () => _seek(-10000, position, length),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (d) =>
              setState(() => _scrub = at(d.localPosition)),
          onHorizontalDragUpdate: (d) =>
              setState(() => _scrub = at(d.localPosition)),
          onHorizontalDragEnd: (_) {
            final to = _scrub;
            setState(() => _scrub = null);
            if (to != null) unawaited(_seek(to - position, position, length));
          },
          onHorizontalDragCancel: () => setState(() => _scrub = null),
          onTapUp: (d) => unawaited(
            _seek(at(d.localPosition) - position, position, length),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: AnimatedContainer(
              duration: Motion.reduced(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              height: _scrub == null ? 3 : 7,
              decoration: BoxDecoration(
                color: surfaceHigh,
                borderRadius: BorderRadius.circular(4),
              ),
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: shown / length,
                heightFactor: 1,
                child: const ColoredBox(color: textPrimary),
              ),
            ),
          ),
        ),
      );
    },
  );

  /// A fader: the whole bar is the control, so a thumb finds it at once.
  Widget _fader(int volume) {
    final value = (_volume ?? volume.toDouble()).clamp(0.0, 100.0);
    return LayoutBuilder(
      builder: (context, box) {
        double at(Offset p) => (p.dx / box.maxWidth * 100).clamp(0.0, 100.0);
        return Semantics(
          slider: true,
          label: 'Volume',
          value: '${value.round()}%',
          increasedValue: '${(value + 5).clamp(0, 100).round()}%',
          decreasedValue: '${(value - 5).clamp(0, 100).round()}%',
          onIncrease: () => _sendVolume((value + 5).clamp(0, 100)),
          onDecrease: () => _sendVolume((value - 5).clamp(0, 100)),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (d) {
              _dragging = true;
              unawaited(_sendVolume(at(d.localPosition)));
            },
            onHorizontalDragUpdate: (d) =>
                unawaited(_sendVolume(at(d.localPosition))),
            onHorizontalDragEnd: (_) {
              _dragging = false;
              final v = _volume ?? value;
              _now = {..._now, 'volume': v.round()};
              unawaited(_sendVolume(v));
            },
            onTapUp: (d) {
              final v = at(d.localPosition);
              _now = {..._now, 'volume': v.round()};
              unawaited(_sendVolume(v));
            },
            child: Container(
              height: 56,
              decoration: BoxDecoration(
                color: surfaceRaised,
                borderRadius: BorderRadius.circular(controlRadius),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: value / 100,
                      child: Container(
                        decoration: const BoxDecoration(
                          color: surfaceHigh,
                          border: Border(
                            right: BorderSide(color: textPrimary, width: 2),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Text(
                            'Volume',
                            style: Txt.legend.copyWith(color: textSecondary),
                          ),
                          const Spacer(),
                          Text('${value.round()}%', style: Txt.number(17)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget key(
      RemoteKey key,
      String semantics, {
      IconData? icon,
      String? label,
      double size = 28,
      bool repeats = false,
      Color color = surfaceRaised,
    }) => KeyButton(
      icon: icon,
      label: label,
      iconSize: size,
      semantics: semantics,
      color: color,
      haptics: state.settings.haptics,
      repeats: repeats,
      onPress: () => state.remote.press([key]),
    );

    Widget slide(RemoteKey k, String semantics, String label) => KeyButton(
      label: label,
      semantics: semantics,
      haptics: state.settings.haptics,
      onPress: () => _slide(k),
    );

    Widget row(double height, List<(int, Widget)> keys) => SizedBox(
      height: height,
      child: Row(
        children: [
          for (final (i, (flex, k)) in keys.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(flex: flex, child: k),
          ],
        ],
      ),
    );

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          screenPadding,
          12,
          screenPadding,
          16,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _playing(),
              const SizedBox(height: 28),
              row(92, [
                (
                  2,
                  key(
                    RemoteKey.previousTrack,
                    'Previous track',
                    icon: Icons.skip_previous_rounded,
                  ),
                ),
                (
                  3,
                  key(
                    RemoteKey.playPause,
                    'Play or pause',
                    icon: _now['playing'] == true
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 44,
                    color: accent,
                  ),
                ),
                (
                  2,
                  key(
                    RemoteKey.nextTrack,
                    'Next track',
                    icon: Icons.skip_next_rounded,
                  ),
                ),
              ]),
              const SizedBox(height: 24),
              if (_now['volume'] case final int volume) ...[
                _fader(volume),
                const SizedBox(height: 8),
              ],
              row(52, [
                (
                  1,
                  key(
                    RemoteKey.volumeDown,
                    'Volume down',
                    icon: Icons.remove_rounded,
                    size: 24,
                    repeats: true,
                  ),
                ),
                (
                  1,
                  key(
                    RemoteKey.mute,
                    'Mute',
                    icon: Icons.volume_off_outlined,
                    size: 22,
                  ),
                ),
                (
                  1,
                  key(
                    RemoteKey.volumeUp,
                    'Volume up',
                    icon: Icons.add_rounded,
                    size: 24,
                    repeats: true,
                  ),
                ),
              ]),
              const SizedBox(height: 32),
              const Text('Slides', style: Txt.sectionHeader),
              const SizedBox(height: 10),
              row(52, [
                (1, slide(RemoteKey.pageUp, 'Previous slide', 'Previous')),
                (1, slide(RemoteKey.f5, 'Start presentation', 'Start')),
                (1, slide(RemoteKey.pageDown, 'Next slide', 'Next')),
              ]),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      state.talk.isRunning
                          ? 'On for ${_time(state.talk.elapsedMilliseconds)}'
                          : 'A clock starts with the slides and buzzes every 5 minutes.',
                      style: state.talk.isRunning ? Txt.number(17) : Txt.label,
                    ),
                  ),
                  if (state.talk.isRunning)
                    TextButton(
                      onPressed: _resetTalk,
                      child: const Text('Reset'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
