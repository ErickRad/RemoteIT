import 'dart:convert';
import 'dart:io';

import 'package:remoteit_shared/protocol.dart';

import 'package:remoteit_shared/keyboard_layout.dart';

/// Identity, paired phones and settings, in one private JSON file.
class Store {
  Store(this.directory);

  static Directory defaultDirectory() {
    final env = Platform.environment;
    if (Platform.isWindows) return Directory('${env['APPDATA']}\\RemoteIT');
    final base = env['XDG_CONFIG_HOME'];
    return Directory(
      '${base == null || base.isEmpty ? '${env['HOME']}/.config' : base}/remoteit',
    );
  }

  final Directory directory;
  late KeyPair identity;
  List<PairedDevice> devices = [];
  KeyboardLayout? layout;

  File get _file =>
      File('${directory.path}${Platform.pathSeparator}receiver.json');

  void load() {
    if (!_file.existsSync()) {
      identity = KeyPair.generate();
      save();
      return;
    }
    try {
      final json = jsonDecode(_file.readAsStringSync()) as Map<String, dynamic>;
      identity = KeyPair(base64.decode(json['key'] as String));
      devices = [
        for (final d in json['devices'] as List)
          PairedDevice(
            publicKey: base64.decode(d['key'] as String),
            name: d['name'] as String,
            pairedAt: DateTime.parse(d['pairedAt'] as String),
            lastSeen: DateTime.tryParse(d['lastSeen'] as String? ?? ''),
          ),
      ];
      layout = KeyboardLayout.values.asNameMap()[json['layout']];
    } on Object catch (e) {
      if (e is FileSystemException) rethrow;
      // Damaged: keep it for inspection and start over, phones pair again.
      _file.renameSync('${_file.path}.damaged');
      identity = KeyPair.generate();
      devices = [];
      save();
    }
  }

  void save() {
    directory.createSync(recursive: true);
    if (!Platform.isWindows) {
      // The file holds the private key. On Windows APPDATA is already private.
      Process.runSync('chmod', ['700', directory.path]);
    }
    final temporary = File('${_file.path}.tmp')
      ..writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'key': base64.encode(identity.private),
          'layout': ?layout?.name,
          'devices': [
            for (final d in devices)
              {
                'key': base64.encode(d.publicKey),
                'name': d.name,
                'pairedAt': d.pairedAt.toIso8601String(),
                'lastSeen': ?d.lastSeen?.toIso8601String(),
              },
          ],
        }),
        flush: true,
      );
    temporary.renameSync(_file.path); // never leaves a half-written file
  }
}
