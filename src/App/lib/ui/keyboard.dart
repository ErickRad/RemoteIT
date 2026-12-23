import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, HapticFeedback;
import 'package:remoteit_shared/protocol.dart';
import 'package:remoteit_shared/ui.dart';

import '../app_state.dart';
import '../live_text.dart';
import 'key_button.dart';
import 'shortcut_editor.dart';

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

  Remote get _client => widget.state.remote;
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

  /// Types what is copied on the phone: works over Bluetooth, and in fields
  /// of the computer that refuse a paste.
  Future<void> _typeCopied() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('There is no text copied on this phone')),
      );
      return;
    }
    _client.type(text);
  }

  Future<void> _addSnippet() async {
    final field = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('New saved text'),
        content: TextField(
          controller: field,
          autofocus: true,
          minLines: 1,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText: 'An address, an email, a reply',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, field.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    field.dispose();
    if (text == null || text.trim().isEmpty || !mounted) return;
    final state = widget.state;
    state.settings = state.settings.copyWith(
      snippets: [...state.settings.snippets, text],
    );
  }

  Future<void> _removeSnippet(String text) async {
    final sure = await confirm(
      context,
      title: 'Delete this saved text?',
      message: text,
      action: 'Delete',
    );
    if (!sure || !mounted) return;
    final state = widget.state;
    state.settings = state.settings.copyWith(
      snippets: [...state.settings.snippets]..remove(text),
    );
  }

  Future<void> _add() async {
    final made = await showShortcutEditor(context);
    if (made == null || !mounted) return;
    final state = widget.state;
    state.settings = state.settings.copyWith(
      shortcuts: [...state.settings.shortcuts, made],
    );
  }

  Future<void> _remove(Shortcut s) async {
    final sure = await confirm(
      context,
      title: 'Delete "${s.label}"?',
      action: 'Delete',
    );
    if (!sure || !mounted) return;
    final state = widget.state;
    state.settings = state.settings.copyWith(
      shortcuts: [...state.settings.shortcuts]..remove(s),
    );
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

  /// Keys in equal columns; a short last row keeps the same widths.
  Widget _grid(int columns, List<Widget> keys) => Column(
    children: [
      for (var r = 0; r < keys.length; r += columns)
        Padding(
          padding: EdgeInsets.only(top: r == 0 ? 0 : _gap),
          child: SizedBox(
            height: 50,
            child: Row(
              children: [
                for (var c = 0; c < columns; c++) ...[
                  if (c > 0) const SizedBox(width: _gap),
                  Expanded(
                    child: r + c < keys.length ? keys[r + c] : const SizedBox(),
                  ),
                ],
              ],
            ),
          ),
        ),
    ],
  );

  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) {
    final mine = widget.state.settings.shortcuts;
    final snippets = widget.state.settings.snippets;
    return ListView(
      padding: const EdgeInsets.fromLTRB(screenPadding, 8, screenPadding, 16),
      children: [
        const ExcludeSemantics(
          child: Text('Type on the computer', style: Txt.sectionHeader),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _text,
          focusNode: _focus,
          onChanged: _onChanged,
          textInputAction: TextInputAction.send,
          decoration: InputDecoration(
            hintText: 'Text goes out as you type',
            suffixIcon: IconButton(
              tooltip: 'Enter',
              onPressed: _enter,
              icon: const Icon(Icons.keyboard_return_rounded),
            ),
          ),
          onEditingComplete: () {}, // keeps the keyboard open
          onSubmitted: (_) => _enter(),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _typeCopied,
            icon: const Icon(Icons.content_paste_rounded, size: 18),
            label: const Text('Type what is copied on this phone'),
          ),
        ),
        const SizedBox(height: 12),
        _grid(4, [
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
        const SizedBox(height: 8),
        const Text('These stay down for the next key.', style: Txt.label),
        const SizedBox(height: 22),
        _grid(5, [
          _key(RemoteKey.escape, 'Escape', label: 'Esc'),
          _key(RemoteKey.tab, 'Tab', label: 'Tab'),
          _key(RemoteKey.delete, 'Delete', label: 'Del'),
          _key(
            RemoteKey.backspace,
            'Backspace',
            icon: Icons.backspace_outlined,
          ),
          _key(RemoteKey.enter, 'Enter', icon: Icons.keyboard_return_rounded),
        ]),
        const SizedBox(height: _gap),
        _grid(4, [
          _key(RemoteKey.home, 'Home', label: 'Home'),
          _key(RemoteKey.up, 'Up', icon: Icons.keyboard_arrow_up_rounded),
          _key(RemoteKey.end, 'End', label: 'End'),
          _key(RemoteKey.pageUp, 'Page up', label: 'PgUp'),
          _key(RemoteKey.left, 'Left', icon: Icons.keyboard_arrow_left_rounded),
          _key(RemoteKey.down, 'Down', icon: Icons.keyboard_arrow_down_rounded),
          _key(
            RemoteKey.right,
            'Right',
            icon: Icons.keyboard_arrow_right_rounded,
          ),
          _key(RemoteKey.pageDown, 'Page down', label: 'PgDn'),
        ]),
        const SizedBox(height: 22),
        _grid(6, [
          for (var i = 0; i < 12; i++)
            _key(
              RemoteKey.values[RemoteKey.f1.index + i],
              'F${i + 1}',
              label: 'F${i + 1}',
            ),
        ]),
        const SizedBox(height: 32),
        const Text('Numbers', style: Txt.sectionHeader),
        const SizedBox(height: 10),
        _grid(4, [
          for (final (typed, shown) in const [
            ('7', '7'),
            ('8', '8'),
            ('9', '9'),
            ('/', '÷'),
            ('4', '4'),
            ('5', '5'),
            ('6', '6'),
            ('*', '×'),
            ('1', '1'),
            ('2', '2'),
            ('3', '3'),
            ('-', '−'),
            ('0', '0'),
            ('.', '.'),
            (',', ','),
            ('+', '+'),
          ])
            KeyButton(
              label: shown,
              semantics: typed,
              haptics: _haptics,
              onPress: () => _client.type(typed),
            ),
        ]),
        const SizedBox(height: 32),
        const Text('Shortcuts', style: Txt.sectionHeader),
        const SizedBox(height: 10),
        _grid(3, [
          for (final (label, keys) in _shortcuts)
            _ShortcutKey(label, onPressed: () => _client.press(keys)),
          for (final s in mine)
            _ShortcutKey(
              s.label,
              mine: true,
              onPressed: () => _client.press(s.keys),
              onLongPress: () => _remove(s),
            ),
          _ShortcutKey('New', adds: true, onPressed: _add),
        ]),
        const SizedBox(height: 10),
        Text(
          mine.isEmpty
              ? 'New makes a key for any combination.'
              : 'Hold one of yours to delete it.',
          style: Txt.label,
        ),
        const SizedBox(height: 32),
        const Text('Saved texts', style: Txt.sectionHeader),
        const SizedBox(height: 10),
        _grid(2, [
          for (final text in snippets)
            _ShortcutKey(
              _short(text),
              mine: true,
              onPressed: () => _client.type(text),
              onLongPress: () => _removeSnippet(text),
            ),
          _ShortcutKey('New', adds: true, onPressed: _addSnippet),
        ]),
        const SizedBox(height: 10),
        Text(
          snippets.isEmpty
              ? 'Type a text you use often with one tap.'
              : 'Hold one to delete it.',
          style: Txt.label,
        ),
      ],
    );
  }
}

/// Long texts would shrink to nothing on a key.
String _short(String text) {
  final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return flat.characters.length > 22 ? '${flat.characters.take(21)}…' : flat;
}

/// A key that types a whole shortcut.
class _ShortcutKey extends StatefulWidget {
  const _ShortcutKey(
    this.label, {
    required this.onPressed,
    this.onLongPress,
    this.mine = false,
    this.adds = false,
  });
  final String label;
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;

  /// Yours are drawn in outline; [adds] is the key that makes a new one.
  final bool mine, adds;

  @override
  State<_ShortcutKey> createState() => _ShortcutKeyState();
}

class _ShortcutKeyState extends State<_ShortcutKey> {
  bool _down = false;

  void _set(bool down) => setState(() => _down = down);

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.label,
    hint: widget.mine ? 'Hold to delete' : null,
    excludeSemantics: true,
    onTap: widget.onPressed,
    onLongPress: widget.onLongPress,
    child: GestureDetector(
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: () {
        unawaited(HapticFeedback.lightImpact());
        widget.onPressed();
      },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              _set(false);
              widget.onLongPress!();
            },
      child: Keycap(
        down: _down,
        color: widget.mine || widget.adds ? background : surfaceRaised,
        child: Container(
          decoration: widget.mine || widget.adds
              ? BoxDecoration(
                  border: Border.all(color: hairlineStrong),
                  borderRadius: BorderRadius.circular(controlRadius),
                )
              : null,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.adds) ...[
                  const Icon(Icons.add_rounded, size: 18, color: textMuted),
                  const SizedBox(width: 4),
                ],
                Text(
                  widget.label,
                  maxLines: 1,
                  style: Txt.legend.copyWith(
                    fontSize: 15,
                    color: widget.adds ? textSecondary : textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
