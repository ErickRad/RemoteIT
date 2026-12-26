import 'dart:io';

/// Opens the receiver when the user logs in.
abstract class Autostart {
  static Autostart open() => Platform.isWindows
      ? _Registry()
      : DesktopFile(() {
          final base = Platform.environment['XDG_CONFIG_HOME'];
          return Directory(
            '${base == null || base.isEmpty ? '${Platform.environment['HOME']}/.config' : base}/autostart',
          );
        }());

  Future<bool> get enabled;
  Future<void> set(bool on);
}

class DesktopFile implements Autostart {
  DesktopFile(this.directory, {String? program})
    : program = program ?? Platform.resolvedExecutable;
  final Directory directory;
  final String program;

  File get _file =>
      File('${directory.path}/io.github.erickrad.remoteit.receiver.desktop');

  @override
  Future<bool> get enabled => _file.exists();

  @override
  Future<void> set(bool on) async {
    if (!on) {
      if (await _file.exists()) await _file.delete();
      return;
    }
    // Quoting rules of the Desktop Entry specification.
    final quoted = program
        .replaceAllMapped(RegExp(r'["`$\\]'), (m) => '\\${m[0]}')
        .replaceAll(r'\', r'\\')
        .replaceAll('%', '%%');
    await directory.create(recursive: true);
    await _file.writeAsString('''
[Desktop Entry]
Type=Application
Name=RemoteIT Receiver
Exec="$quoted"
Icon=remoteit-receiver
Terminal=false
''');
  }
}

class _Registry implements Autostart {
  static const _run = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
  static const _name = 'RemoteIT Receiver';

  @override
  Future<bool> get enabled async =>
      (await Process.run('reg', ['query', _run, '/v', _name])).exitCode == 0;

  @override
  Future<void> set(bool on) async {
    final r = await Process.run('reg', [
      if (on) ...[
        'add', _run, '/v', _name, '/t', 'REG_SZ', //
        '/d', '"${Platform.resolvedExecutable}"', '/f',
      ] else ...[
        'delete',
        _run,
        '/v',
        _name,
        '/f',
      ],
    ]);
    if (r.exitCode != 0) throw FileSystemException('${r.stderr}');
  }
}
