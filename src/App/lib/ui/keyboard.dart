import 'package:flutter/material.dart';
import 'package:remoteit_shared/protocol.dart';
import 'package:remoteit_shared/ui.dart';

import '../app_state.dart';
import '../live_text.dart';
import 'key_button.dart';

class KeyboardTab extends StatefulWidget {
  const KeyboardTab(this.state, {super.key});
  final AppState state;

  @override
  State<KeyboardTab> createState() => _KeyboardTabState();
}

class _KeyboardTabState extends State<KeyboardTab> {
  static const _empty = TextEditingValue(
    text: LiveText.mark,
    selection: TextSelection.collapsed(offset: 1),
  );
  final _text = TextEditingController.fromValue(_empty);
  final _focus = FocusNode();
  String _before = LiveText.mark;

  /// Held until the next key, like sticky keys.
  final _modifiers = <RemoteKey>{};

  RemoteClient get _client => widget.state.client;
  bool get _haptics => widget.state.settings.haptics;

  static const _modifierKeys = [
    (RemoteKey.control, 'Ctrl'),
    (RemoteKey.alt, 'Alt'),
    (RemoteKey.shift, 'Shift'),
    (RemoteKey.meta, 'Super'),
  ];

  static const _shortcuts = [
    ('Copy', [RemoteKey.control, RemoteKey.c]),
    ('Paste', [RemoteKey.control, RemoteKey.v]),
    ('Cut', [RemoteKey.control, RemoteKey.x]),
    ('Undo', [RemoteKey.control, RemoteKey.z]),
    ('Select all', [RemoteKey.control, RemoteKey.a]),
    ('Save', [RemoteKey.control, RemoteKey.s]),
    ('Find', [RemoteKey.control, RemoteKey.f]),
    ('Switch window', [RemoteKey.alt, RemoteKey.tab]),
    ('Close window', [RemoteKey.alt, RemoteKey.f4]),
    ('Lock', [RemoteKey.meta, RemoteKey.l]),
    ('Screenshot', [RemoteKey.printScreen]),
  ];

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String after) {
    final d = LiveText.diff(_before, after);
    for (var i = 0; i < d.backspaces; i++) {
      _client.press([RemoteKey.backspace]);
    }
    final combined = _modifiers.isEmpty || d.text.isEmpty
        ? null
        : LiveText.keyFor(String.fromCharCode(d.text.runes.first));
    if (combined != null) {
      _press(combined);
      _reset(); // a shortcut is not text
      return;
    }
    if (d.text.isNotEmpty) _client.type(d.text);
    if (after.contains(LiveText.mark)) {
      _before = after;
    } else if (after.isEmpty) {
      _reset();
    } else {
      _before = after;
    }
  }

  void _reset() {
    _text.value = _empty;
    _before = LiveText.mark;
  }

  void _enter() {
    _press(RemoteKey.enter);
    _reset();
  }

  void _press(RemoteKey key) {
    _client.press([..._modifiers, key]);
    if (_modifiers.isNotEmpty) setState(_modifiers.clear);
  }

  Widget _key(
    RemoteKey key,
    String semantics, {
    String? label,
    IconData? icon,
  }) => KeyButton(
    label: label,
    icon: icon,
    semantics: semantics,
    haptics: _haptics,
    repeats: true,
    onPress: () => _press(key),
  );

  Widget _row(List<Widget> keys) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: SizedBox(
      height: 48,
      child: Row(
        children: [
          for (final (i, k) in keys.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: k),
          ],
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(screenPadding, 4, screenPadding, 12),
    children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(4, 4, 4, 10),
        child: ExcludeSemantics(
          child: Text('Type on the computer', style: Txt.sectionHeader),
        ),
      ),
      TextField(
        controller: _text,
        focusNode: _focus,
        onChanged: _onChanged,
        textInputAction: TextInputAction.send,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.keyboard_alt_outlined, color: textMuted),
          suffixIcon: IconButton(
            tooltip: 'Enter',
            onPressed: _enter,
            icon: const Icon(Icons.keyboard_return_rounded),
          ),
        ),
        onEditingComplete: () {}, // keeps the keyboard open
        onSubmitted: (_) => _enter(),
      ),
      const SizedBox(height: 16),
      _row([
        for (final (key, label) in _modifierKeys)
          KeyButton(
            label: label,
            semantics: '$label, applies to the next key',
            haptics: _haptics,
            selected: _modifiers.contains(key),
            onPress: () => setState(
              () => _modifiers.contains(key)
                  ? _modifiers.remove(key)
                  : _modifiers.add(key),
            ),
          ),
      ]),
      _row([
        _key(RemoteKey.escape, 'Escape', label: 'Esc'),
        _key(RemoteKey.tab, 'Tab', label: 'Tab'),
        _key(RemoteKey.backspace, 'Backspace', icon: Icons.backspace_outlined),
        _key(RemoteKey.enter, 'Enter', icon: Icons.keyboard_return_rounded),
      ]),
      _row([
        _key(RemoteKey.home, 'Home', label: 'Home'),
        _key(RemoteKey.up, 'Up', icon: Icons.keyboard_arrow_up_rounded),
        _key(RemoteKey.end, 'End', label: 'End'),
        _key(RemoteKey.pageUp, 'Page up', label: 'PgUp'),
      ]),
      _row([
        _key(RemoteKey.left, 'Left', icon: Icons.keyboard_arrow_left_rounded),
        _key(RemoteKey.down, 'Down', icon: Icons.keyboard_arrow_down_rounded),
        _key(
          RemoteKey.right,
          'Right',
          icon: Icons.keyboard_arrow_right_rounded,
        ),
        _key(RemoteKey.pageDown, 'Page down', label: 'PgDn'),
      ]),
      SizedBox(
        height: 48,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: 13,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (_, i) => SizedBox(
            width: 56,
            child: i == 12
                ? _key(RemoteKey.delete, 'Delete', label: 'Del')
                : _key(
                    RemoteKey.values[RemoteKey.f1.index + i],
                    'F${i + 1}',
                    label: 'F${i + 1}',
                  ),
          ),
        ),
      ),
      const SizedBox(height: 22),
      const Text('Shortcuts', style: Txt.sectionHeader),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (label, keys) in _shortcuts)
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
              onPressed: () => _client.press(keys),
              child: Text(label),
            ),
        ],
      ),
    ],
  );
}
