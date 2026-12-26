import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:remoteit_shared/protocol.dart';
import 'package:remoteit_shared/ui.dart';

import '../app_state.dart';
import '../platform.dart';
import 'key_button.dart';
import 'shortcut_editor.dart';

/// Runs a request and tells the user how it went. Returns the answer, or null
/// when it failed.
Future<Map<String, dynamic>?> ask(
  BuildContext context,
  Remote client,
  String what, {
  Map<String, Object?> arguments = const {},
  String? done,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final answer = await client.request(what, arguments);
  final error = answer['error'] as String?;
  if (error ?? done case final message?) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
  return error == null ? answer : null;
}

/// The first web address in [text], as apps share "Title https://...".
String? linkIn(String text) =>
    RegExp(r'https?://[^\s<>"]+', caseSensitive: false).stringMatch(text);

/// What to do with text that another app shared.
Future<void> showSharedSheet(BuildContext context, Remote client, String text) {
  final link = linkIn(text);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: background,
    isScrollControlled: true,
    builder: (sheet) {
      Widget choice(IconData icon, String title, VoidCallback run) =>
          ControlRow(
            title: title,
            onTap: () {
              Navigator.pop(sheet);
              run();
            },
          );
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(screenPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Send to ${client.name}', style: Txt.cardTitle),
              const SizedBox(height: 6),
              Text(
                text,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Txt.body,
              ),
              const SizedBox(height: 16),
              Section(
                children: [
                  if (link != null && client.hasServices)
                    choice(
                      Icons.open_in_browser_rounded,
                      'Open the link there',
                      () => ask(
                        context,
                        client,
                        'open',
                        arguments: {'address': link},
                        done: 'Opened on the computer',
                      ),
                    ),
                  if (client.hasServices)
                    choice(
                      Icons.content_copy_rounded,
                      'Copy to its clipboard',
                      () => ask(
                        context,
                        client,
                        'clipboard.write',
                        arguments: {'text': text},
                        done: 'Copied on the computer',
                      ),
                    ),
                  choice(
                    Icons.keyboard_outlined,
                    'Type it where the cursor is',
                    () => client.type(text),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

class ComputerTab extends StatefulWidget {
  const ComputerTab(this.state, {super.key});
  final AppState state;

  @override
  State<ComputerTab> createState() => _ComputerTabState();
}

class _ComputerTabState extends State<ComputerTab> {
  final _address = TextEditingController();
  Remote get _client => widget.state.remote;

  @override
  void initState() {
    super.initState();
    // The timer counts down and the battery drains: read them fresh.
    if (_client.hasServices) unawaited(widget.state.refreshInfo());
  }

  Future<void> _sendFiles() async {
    final files = await Device.pickFiles();
    if (files.isNotEmpty) widget.state.outbox.add(files);
  }

  Future<void> _awake(bool on) async {
    final answer = await ask(context, _client, 'awake', arguments: {'on': on});
    if (answer == null) return;
    final info = widget.state.info;
    info.value = {...info.value, 'awake': answer['awake']};
  }

  Future<void> _timer() async {
    final running = (widget.state.info.value['timer'] as Map?)?.isNotEmpty;
    final choice = await showModalBottomSheet<(String, int)>(
      context: context,
      backgroundColor: background,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(screenPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Sleep timer', style: Txt.cardTitle),
              const SizedBox(height: 6),
              const Text(
                'For a film in bed: the computer stops by itself.',
                style: Txt.body,
              ),
              const SizedBox(height: 12),
              if (running ?? false)
                Section(
                  children: [
                    ControlRow(
                      title: 'Cancel the timer',
                      onTap: () => Navigator.pop(sheet, ('', 0)),
                    ),
                  ],
                ),
              for (final (action, title) in const [
                ('sleep', 'Sleep in'),
                ('shutdown', 'Shut down in'),
              ]) ...[
                const SizedBox(height: 12),
                Text(title, style: Txt.sectionHeader),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final m in const [15, 30, 45, 60, 90, 120])
                      ActionChip(
                        label: Text(
                          m < 60
                              ? '$m min'
                              : '${m / 60} h'.replaceAll('.0', ''),
                        ),
                        onPressed: () => Navigator.pop(sheet, (action, m)),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    final (action, minutes) = choice;
    final answer = await ask(
      context,
      _client,
      'timer',
      arguments: {'action': ?(minutes > 0 ? action : null), 'minutes': minutes},
      done: minutes == 0 ? 'Timer cancelled' : null,
    );
    if (answer == null) return;
    final info = widget.state.info;
    info.value = {...info.value, 'timer': answer['timer']};
    _timerRead = DateTime.now();
  }

  /// When the timer was read, to count from there.
  DateTime _timerRead = DateTime.now();

  String? _timerText(Map<String, dynamic> info) {
    if (info['timer'] case {
      'action': final String action,
      'seconds': final int seconds,
    }) {
      final t = _timerRead.add(Duration(seconds: seconds));
      final at =
          '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
      return action == 'sleep' ? 'Sleeps at $at' : 'Shuts down at $at';
    }
    return null;
  }

  bool get _cannotWake {
    final host = widget.state.client.host;
    return host == null || widget.state.macsOf(host).isEmpty;
  }

  void _remember(String address) {
    final settings = widget.state.settings;
    widget.state.settings = settings.copyWith(
      links: [
        address,
        ...settings.links.where((l) => l != address),
      ].take(5).toList(),
    );
  }

  void _forgetLink(String address) {
    final settings = widget.state.settings;
    widget.state.settings = settings.copyWith(
      links: [...settings.links.where((l) => l != address)],
    );
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (!mounted) return;
    if (text == null || text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('There is no text copied on this phone')),
      );
      return;
    }
    await ask(
      context,
      _client,
      'clipboard.write',
      arguments: {'text': text},
      done: 'Copied on the computer',
    );
  }

  Future<void> _fetch() async {
    final messenger = ScaffoldMessenger.of(context);
    final answer = await ask(context, _client, 'clipboard.read');
    final text = answer?['text'] as String?;
    if (text == null) return;
    if (text.isNotEmpty) await Clipboard.setData(ClipboardData(text: text));
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          text.isEmpty
              ? 'There is no text copied on the computer'
              : 'Copied on this phone',
        ),
      ),
    );
  }

  Future<void> _open([String? again]) async {
    var address = again ?? _address.text.trim();
    if (address.isEmpty) return;
    if (!address.contains('://')) address = 'https://$address';
    final ok = await ask(
      context,
      _client,
      'open',
      arguments: {'address': address},
      done: 'Opened on the computer',
    );
    if (ok == null) return;
    if (again == null) _address.clear();
    _remember(address);
  }

  Future<void> _power(String action, {String? title}) async {
    if (title != null &&
        !await confirm(
          context,
          title: title,
          message: 'Programs close, and work that was not saved is lost.',
          action: title.startsWith('Restart') ? 'Restart' : 'Shut down',
        )) {
      return;
    }
    if (!mounted) return;
    await ask(context, _client, 'power', arguments: {'action': action});
  }

  @override
  Widget build(BuildContext context) {
    Widget key(IconData icon, String label, List<RemoteKey> keys) => Column(
      children: [
        SizedBox(
          height: 60,
          width: double.infinity,
          child: KeyButton(
            icon: icon,
            iconSize: 24,
            semantics: label,
            haptics: widget.state.settings.haptics,
            onPress: () => _client.press(keys),
          ),
        ),
        const SizedBox(height: 6),
        ExcludeSemantics(
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Txt.label.copyWith(fontSize: 12),
          ),
        ),
      ],
    );
    final windows = [
      key(Icons.view_cozy_outlined, 'All windows', [RemoteKey.overview]),
      key(Icons.desktop_windows_outlined, 'Desktop', [RemoteKey.showDesktop]),
      key(Icons.swap_horiz_rounded, 'Switch', [RemoteKey.alt, RemoteKey.tab]),
      key(Icons.close_rounded, 'Close', [RemoteKey.alt, RemoteKey.f4]),
      key(Icons.arrow_back_rounded, 'Back', [RemoteKey.browserBack]),
      key(Icons.arrow_forward_rounded, 'Forward', [RemoteKey.browserForward]),
      key(Icons.refresh_rounded, 'Reload', [RemoteKey.f5]),
      key(Icons.fullscreen_rounded, 'Full screen', [RemoteKey.f11]),
      if (_client.os != HostOs.windows) ...[
        key(Icons.brightness_low_rounded, 'Darker', [RemoteKey.brightnessDown]),
        key(Icons.brightness_high_rounded, 'Brighter', [
          RemoteKey.brightnessUp,
        ]),
      ],
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(screenPadding, 4, screenPadding, 20),
      children: [
        if (_client.hasServices) ...[
          Section(
            title: 'Clipboard',
            children: [
              ControlRow(
                title: 'Send to the computer',
                subtitle: 'The text copied on this phone',
                onTap: _send,
              ),
              ControlRow(
                title: 'Bring to this phone',
                subtitle: 'The text copied on the computer',
                onTap: _fetch,
              ),
            ],
          ),
          const SizedBox(height: 24),
          Section(
            title: 'Files',
            children: [
              ControlRow(
                title: 'Send files',
                subtitle:
                    'Photos and documents go to Downloads on the computer',
                onTap: _sendFiles,
              ),
            ],
          ),
          const SizedBox(height: 24),
          const Text('Open a link', style: Txt.sectionHeader),
          const SizedBox(height: 10),
          TextField(
            controller: _address,
            keyboardType: TextInputType.url,
            autocorrect: false,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _open(),
            decoration: InputDecoration(
              hintText: 'example.com',
              prefixIcon: const Icon(Icons.link_rounded, color: textMuted),
              suffixIcon: IconButton(
                tooltip: 'Open on the computer',
                onPressed: _open,
                icon: const Icon(Icons.arrow_forward_rounded),
              ),
            ),
          ),
          for (final link in widget.state.settings.links)
            ControlRow(
              title: link.replaceFirst(RegExp('^https?://(www\\.)?'), ''),
              onTap: () => _open(link),
              control: IconButton(
                tooltip: 'Remove from recent links',
                onPressed: () => _forgetLink(link),
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
            ),
          const SizedBox(height: 24),
        ],
        const Text('Windows', style: Txt.sectionHeader),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, c) => Wrap(
            spacing: 8,
            runSpacing: 12,
            children: [
              for (final w in windows)
                SizedBox(width: (c.maxWidth - 24) / 4 - 0.01, child: w),
            ],
          ),
        ),
        if (_client.hasServices) ...[
          const SizedBox(height: 24),
          ValueListenableBuilder(
            valueListenable: widget.state.info,
            builder: (context, info, _) => Section(
              title: 'This computer',
              children: [
                if (info['battery'] case {
                  'percent': final int percent,
                  'charging': final bool charging,
                })
                  ControlRow(
                    title: 'Battery',
                    subtitle: charging ? 'Charging' : 'On battery',
                    control: Text(
                      '$percent%',
                      style: Txt.rowTitle.copyWith(
                        color: percent <= 15 ? statusCritical : textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                SwitchRow(
                  title: 'Keep awake',
                  subtitle: 'The screen stays on and it does not sleep',
                  value: info['awake'] == true,
                  onChanged: _awake,
                ),
                ControlRow(
                  title: 'Sleep timer',
                  subtitle: _timerText(info) ?? 'Sleep or shut down later',
                  subtitleColor: _timerText(info) == null
                      ? textMuted
                      : accentInk,
                  onTap: _timer,
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Section(
            title: 'Power',
            children: [
              ControlRow(title: 'Lock', onTap: () => _power('lock')),
              ControlRow(
                title: 'Sleep',
                subtitle: _cannotWake
                    ? 'The phone cannot wake it up again'
                    : 'Wake it up again from the list of computers',
                onTap: () => _power('sleep'),
              ),
              ControlRow(
                title: 'Restart',
                onTap: () => _power('restart', title: 'Restart the computer?'),
              ),
              ControlRow(
                title: 'Shut down',
                onTap: () =>
                    _power('shutdown', title: 'Shut down the computer?'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
