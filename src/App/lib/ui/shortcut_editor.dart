import 'package:flutter/material.dart';
import 'package:remoteit_shared/protocol.dart';
import 'package:remoteit_shared/ui.dart';

import '../app_state.dart';

Future<bool> confirm(
  BuildContext context, {
  required String title,
  String? message,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: message == null ? null : Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: statusCritical,
              foregroundColor: background,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

Future<Shortcut?> showShortcutEditor(BuildContext context) =>
    showDialog<Shortcut>(context: context, builder: (_) => const _Editor());

const _modifiers = [
  (RemoteKey.control, 'Ctrl'),
  (RemoteKey.alt, 'Alt'),
  (RemoteKey.shift, 'Shift'),
  (RemoteKey.meta, 'Super'),
];

String keyName(RemoteKey k) => switch (k) {
  RemoteKey.pageUp => 'Page up',
  RemoteKey.pageDown => 'Page down',
  RemoteKey.printScreen => 'Print screen',
  _ when k.name.startsWith('digit') => k.name.substring(5),
  _ => k.name[0].toUpperCase() + k.name.substring(1),
};

class _Editor extends StatefulWidget {
  const _Editor();
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final _name = TextEditingController();
  final _held = <RemoteKey>{RemoteKey.control};
  RemoteKey _key = RemoteKey.t;

  static final _keys = [
    for (final k in RemoteKey.values)
      if (k.index <= RemoteKey.pageDown.index ||
          (k.index >= RemoteKey.f1.index &&
              k.index <= RemoteKey.digit9.index) ||
          k == RemoteKey.printScreen)
        k,
  ];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  List<RemoteKey> get _combination => [
    for (final (k, _) in _modifiers)
      if (_held.contains(k)) k,
    _key,
  ];

  String get _description => [
    for (final (k, label) in _modifiers)
      if (_held.contains(k)) label,
    keyName(_key),
  ].join(' + ');

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New shortcut'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (k, label) in _modifiers)
              FilterChip(
                label: Text(label),
                selected: _held.contains(k),
                onSelected: (on) =>
                    setState(() => on ? _held.add(k) : _held.remove(k)),
              ),
          ],
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<RemoteKey>(
          initialValue: _key,
          isExpanded: true,
          menuMaxHeight: 320,
          decoration: const InputDecoration(labelText: 'Key'),
          items: [
            for (final k in _keys)
              DropdownMenuItem(value: k, child: Text(keyName(k))),
          ],
          onChanged: (k) => setState(() => _key = k!),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _name,
          maxLength: 24,
          decoration: InputDecoration(
            labelText: 'Name',
            hintText: _description,
            counterText: '',
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final name = _name.text.trim();
          Navigator.pop(
            context,
            Shortcut(name.isEmpty ? _description : name, _combination),
          );
        },
        child: const Text('Save'),
      ),
    ],
  );
}
