import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:remoteit_shared/protocol.dart';

/// Something the phone asked for that this computer cannot do. The message is
/// shown on the phone.
class DesktopException implements Exception {
  const DesktopException(this.message);
  final String message;
}

enum PowerAction { lock, sleep, restart, shutdown }

/// What the phone can ask for besides input: clipboard, media, volume, power.
abstract class Desktop {
  static Desktop open() => Platform.isWindows ? _Windows() : _Linux();

  Future<String> readClipboard() async =>
      (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
  Future<void> writeClipboard(String text) =>
      Clipboard.setData(ClipboardData(text: text));

  /// [address] was already checked to be http or https.
  Future<void> openLink(Uri address);
  Future<void> power(PowerAction action);

  /// What is playing and the volume; only the keys that are known.
  Future<Map<String, Object?>> media() async => {};
  Future<void> setVolume(int percent) async =>
      throw const DesktopException('Use the volume buttons on this computer');

  /// Moves the current track forward, or back when negative.
  Future<void> seek(int byMs) async =>
      throw const DesktopException('Use the player on this computer');

  /// percent and charging, when the computer has a battery.
  Future<Map<String, Object?>> battery() async => {};

  /// Hardware addresses of the network cards, to wake the computer up.
  Future<List<String>> macAddresses() async => [];

  /// Keeps the screen on and the computer from sleeping.
  Future<void> stayAwake(bool on) async =>
      throw const DesktopException('This computer cannot be kept awake');

  /// Where files sent from the phone are saved.
  Directory get downloads;

  /// The shortcut of this desktop for [RemoteKey.overview] and the like.
  List<RemoteKey>? chord(RemoteKey key);

  /// Arguments go straight to the program: no shell ever reads them.
  static Future<String> run(String program, List<String> arguments) async {
    final ProcessResult r;
    try {
      r = await Process.run(
        program,
        arguments,
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
    } on ProcessException {
      throw DesktopException('$program is not installed on this computer');
    }
    if (r.exitCode != 0) {
      stderr.writeln('$program: ${r.stderr}');
      throw DesktopException('$program did not work on this computer');
    }
    return r.stdout as String;
  }
}

class _Linux extends Desktop {
  late final _bus = DBusClient.session();
  final _desktop = (Platform.environment['XDG_CURRENT_DESKTOP'] ?? '')
      .toUpperCase();

  Future<DBusMethodSuccessResponse> _call(
    String name,
    String path,
    String interface,
    String method, [
    List<DBusValue> values = const [],
    String? reply,
  ]) => _bus.callMethod(
    destination: name,
    path: DBusObjectPath(path),
    interface: interface,
    name: method,
    values: values,
    replySignature: reply == null ? null : DBusSignature(reply),
  );

  // Wayland only lets the focused window use the clipboard, so KDE's own
  // service comes first, then wl-clipboard or xclip, then the toolkit.
  @override
  Future<String> readClipboard() async {
    try {
      final r = await _call(
        'org.kde.klipper',
        '/klipper',
        'org.kde.klipper.klipper',
        'getClipboardContents',
        const [],
        's',
      );
      return r.returnValues.single.asString();
    } on Exception {
      // Not KDE.
    }
    for (final (program, arguments) in const [
      ('wl-paste', ['--no-newline', '--type', 'text']),
      ('xclip', ['-selection', 'clipboard', '-o']),
    ]) {
      try {
        return await Desktop.run(program, arguments);
      } on DesktopException {
        continue;
      }
    }
    return super.readClipboard();
  }

  @override
  Future<void> writeClipboard(String text) async {
    try {
      await _call(
        'org.kde.klipper',
        '/klipper',
        'org.kde.klipper.klipper',
        'setClipboardContents',
        [DBusString(text)],
      );
      return;
    } on Exception {
      // Not KDE.
    }
    for (final (program, arguments) in const [
      ('wl-copy', <String>[]),
      ('xclip', ['-selection', 'clipboard']),
    ]) {
      try {
        final p = await Process.start(program, arguments);
        p.stdout.drain<void>().ignore();
        p.stderr.drain<void>().ignore();
        p.stdin.write(text);
        await p.stdin.close();
        if (await p.exitCode == 0) return;
      } on IOException {
        continue;
      }
    }
    await super.writeClipboard(text);
  }

  @override
  Future<void> openLink(Uri address) async {
    try {
      // Detached: some versions of xdg-open live as long as the browser.
      await Process.start('xdg-open', [
        '$address',
      ], mode: ProcessStartMode.detached);
    } on ProcessException {
      throw const DesktopException('xdg-open is missing on this computer');
    }
  }

  @override
  Future<void> power(PowerAction action) async {
    switch (action) {
      case PowerAction.lock:
        for (final (name, path) in const [
          ('org.freedesktop.ScreenSaver', '/ScreenSaver'),
          ('org.gnome.ScreenSaver', '/org/gnome/ScreenSaver'),
        ]) {
          try {
            await _call(name, path, name, 'Lock');
            return;
          } on Exception {
            continue;
          }
        }
        await Desktop.run('loginctl', ['lock-session']);
      case PowerAction.sleep:
        await Desktop.run('systemctl', ['suspend']);
      case PowerAction.restart:
        await Desktop.run('systemctl', ['reboot']);
      case PowerAction.shutdown:
        await Desktop.run('systemctl', ['poweroff']);
    }
  }

  static const _mpris = 'org.mpris.MediaPlayer2';

  /// The bus name of the player [media] described last.
  String? _player;

  @override
  Future<void> seek(int byMs) async {
    await _playing(); // the player that was playing may be gone
    final player = _player;
    if (player == null) throw const DesktopException('Nothing is playing');
    try {
      await _call(player, '/org/mpris/MediaPlayer2', '$_mpris.Player', 'Seek', [
        DBusInt64(byMs * 1000),
      ]);
    } on Exception {
      throw const DesktopException('This player cannot seek');
    }
  }

  @override
  Future<Map<String, Object?>> battery() async {
    try {
      for (final d in Directory('/sys/class/power_supply').listSync()) {
        String? read(String name) {
          try {
            return File('${d.path}/$name').readAsStringSync().trim();
          } on IOException {
            return null;
          }
        }

        // Device scope is a mouse or a headset, not this computer.
        if (read('type') != 'Battery' || read('scope') == 'Device') continue;
        final percent = int.tryParse(read('capacity') ?? '');
        if (percent == null) continue;
        return {'percent': percent, 'charging': read('status') == 'Charging'};
      }
    } on IOException {
      // No power supply class.
    }
    return {};
  }

  @override
  Future<List<String>> macAddresses() async {
    final found = <String>[];
    try {
      for (final d in Directory('/sys/class/net').listSync()) {
        // Only real cards have a device; bridges and tunnels cannot wake.
        if (!Directory('${d.path}/device').existsSync()) continue;
        final mac = File('${d.path}/address').readAsStringSync().trim();
        if (mac != '00:00:00:00:00:00') found.add(mac);
      }
    } on IOException {
      // Not Linux sysfs.
    }
    return found;
  }

  /// Inhibition cookies, released when the phone lets the computer sleep.
  final _awake = <(String, String, int)>[];

  @override
  Future<void> stayAwake(bool on) async {
    if (!on) {
      for (final (name, path, cookie) in _awake) {
        try {
          await _call(name, path, name, 'UnInhibit', [DBusUint32(cookie)]);
        } on Exception {
          continue;
        }
      }
      _awake.clear();
      return;
    }
    if (_awake.isNotEmpty) return;
    for (final (name, path) in const [
      ('org.freedesktop.ScreenSaver', '/org/freedesktop/ScreenSaver'),
      (
        'org.freedesktop.PowerManagement.Inhibit',
        '/org/freedesktop/PowerManagement/Inhibit',
      ),
    ]) {
      try {
        final r = await _call(name, path, name, 'Inhibit', const [
          DBusString('RemoteIT'),
          DBusString('Kept awake from the phone'),
        ], 'u');
        _awake.add((name, path, r.returnValues.single.asUint32()));
      } on Exception {
        continue;
      }
    }
    if (_awake.isEmpty) await super.stayAwake(on);
  }

  @override
  Directory get downloads {
    try {
      final r = Process.runSync('xdg-user-dir', ['DOWNLOAD']);
      final path = (r.stdout as String).trim();
      if (r.exitCode == 0 && path.isNotEmpty && Directory(path).existsSync()) {
        return Directory(path);
      }
    } on ProcessException {
      // Not installed.
    }
    return Directory('${Platform.environment['HOME']}/Downloads');
  }

  @override
  Future<Map<String, Object?>> media() async => {
    ...await _playing(),
    'volume': ?await _volume(),
  };

  Future<Map<String, Object?>> _playing() async {
    try {
      Map<String, Object?>? paused;
      String? pausedName;
      for (final name in await _bus.listNames()) {
        if (!name.startsWith('$_mpris.')) continue;
        final Map<String, DBusValue> p;
        try {
          final r = await _call(
            name,
            '/org/mpris/MediaPlayer2',
            'org.freedesktop.DBus.Properties',
            'GetAll',
            const [DBusString('$_mpris.Player')],
            'a{sv}',
          ).timeout(const Duration(seconds: 1));
          p = r.returnValues.single.asStringVariantDict();
        } on Exception {
          continue; // a player that hangs must not hide the others
        }
        final found = describePlayer(p);
        if (found == null) continue;
        // org.mpris.MediaPlayer2.spotify, ...firefox.instance_1_23
        found['player'] = name.substring(_mpris.length + 1).split('.').first;
        if (found['playing'] == true) {
          _player = name;
          return found;
        }
        paused ??= found;
        pausedName ??= name;
      }
      _player = pausedName;
      return paused ?? const {};
    } on Exception {
      return const {}; // no session bus
    }
  }

  Future<int?> _volume() async {
    try {
      final text = await Desktop.run('wpctl', [
        'get-volume',
        '@DEFAULT_AUDIO_SINK@',
      ]);
      return parseVolume(text);
    } on DesktopException {
      try {
        return parseVolume(
          await Desktop.run('pactl', ['get-sink-volume', '@DEFAULT_SINK@']),
        );
      } on DesktopException {
        return null;
      }
    }
  }

  @override
  Future<void> setVolume(int percent) async {
    try {
      await Desktop.run('wpctl', [
        'set-volume',
        '@DEFAULT_AUDIO_SINK@',
        '$percent%',
      ]);
    } on DesktopException {
      await Desktop.run('pactl', [
        'set-sink-volume',
        '@DEFAULT_SINK@',
        '$percent%',
      ]);
    }
  }

  @override
  List<RemoteKey>? chord(RemoteKey key) => switch (key) {
    RemoteKey.overview when _desktop.contains('KDE') => const [
      RemoteKey.meta,
      RemoteKey.w,
    ],
    RemoteKey.overview => const [RemoteKey.meta],
    RemoteKey.showDesktop => const [RemoteKey.meta, RemoteKey.d],
    _ => null,
  };
}

class _Windows extends Desktop {
  static final _lock = DynamicLibrary.open(
    'user32.dll',
  ).lookupFunction<Int32 Function(), int Function()>('LockWorkStation');

  static final _kernel = DynamicLibrary.open('kernel32.dll');
  static final _executionState = _kernel
      .lookupFunction<Uint32 Function(Uint32), int Function(int)>(
        'SetThreadExecutionState',
      );
  static final _powerStatus = _kernel
      .lookupFunction<
        Int32 Function(Pointer<_PowerStatus>),
        int Function(Pointer<_PowerStatus>)
      >('GetSystemPowerStatus');

  @override
  Future<void> openLink(Uri address) =>
      Desktop.run('rundll32', ['url.dll,FileProtocolHandler', '$address']);

  @override
  Future<Map<String, Object?>> battery() async {
    final s = calloc<_PowerStatus>();
    try {
      if (_powerStatus(s) == 0) return {};
      final r = s.ref;
      // 128: no battery. 255: unknown.
      if (r.flag & 128 != 0 || r.percent > 100) return {};
      return {'percent': r.percent, 'charging': r.flag & 8 != 0};
    } finally {
      calloc.free(s);
    }
  }

  @override
  Future<List<String>> macAddresses() async {
    final text = await Desktop.run('getmac', ['/fo', 'csv', '/nh']);
    return [
      for (final m in RegExp(r'[0-9A-F]{2}(-[0-9A-F]{2}){5}').allMatches(text))
        m[0]!.replaceAll('-', ':').toLowerCase(),
    ];
  }

  @override
  Future<void> stayAwake(bool on) async {
    const continuous = 0x80000000, system = 0x1, display = 0x2;
    if (_executionState(on ? continuous | system | display : continuous) == 0) {
      await super.stayAwake(on);
    }
  }

  @override
  Directory get downloads =>
      Directory('${Platform.environment['USERPROFILE']}\\Downloads');

  @override
  Future<void> power(PowerAction action) async {
    switch (action) {
      case PowerAction.lock:
        // Windows ignores a simulated Win+L.
        if (_lock() == 0) throw const DesktopException('Could not lock');
      case PowerAction.sleep:
        // Returns only when the computer wakes up, so the phone is not kept
        // waiting. Windows hibernates instead when hibernation is on.
        Desktop.run('rundll32', [
          'powrprof.dll,SetSuspendState',
          '0,1,0',
        ]).ignore();
      case PowerAction.restart:
        await Desktop.run('shutdown', ['/r', '/t', '0']);
      case PowerAction.shutdown:
        await Desktop.run('shutdown', ['/s', '/t', '0']);
    }
  }

  @override
  List<RemoteKey>? chord(RemoteKey key) => switch (key) {
    RemoteKey.overview => const [RemoteKey.meta, RemoteKey.tab],
    RemoteKey.showDesktop => const [RemoteKey.meta, RemoteKey.d],
    _ => null,
  };
}

/// Null when the player has nothing loaded. Players send all sorts of types.
Map<String, Object?>? describePlayer(Map<String, DBusValue> p) {
  DBusValue? plain(DBusValue? v) => v is DBusVariant ? plain(v.value) : v;
  final metadata = plain(p['Metadata']);
  if (metadata is! DBusDict) return null;
  DBusValue? field(String name) =>
      plain(metadata.children[DBusString('xesam:$name')]);
  String? text(DBusValue? v) => switch (v) {
    DBusString(:final value) when value.isNotEmpty => value,
    DBusArray(:final children) when children.isNotEmpty =>
      children.map((c) => text(plain(c))).nonNulls.join(', '),
    _ => null,
  };
  int? ms(DBusValue? v) => switch (v) {
    DBusInt64(:final value) when value > 0 => value ~/ 1000,
    DBusUint64(:final value) when value > 0 => value ~/ 1000,
    DBusInt32(:final value) when value > 0 => value ~/ 1000,
    _ => null,
  };
  final title = text(field('title'));
  if (title == null) return null;
  final length = ms(plain(metadata.children[const DBusString('mpris:length')]));
  return {
    'title': title,
    'artist': ?text(field('artist')),
    'album': ?text(field('album')),
    'playing': text(plain(p['PlaybackStatus'])) == 'Playing',
    // In milliseconds. Some players never move Position; then it is absent.
    'length': ?length,
    if (length != null) 'position': ?ms(plain(p['Position'])),
  };
}

/// `Volume: 0.40 [MUTED]` from wpctl, `... / 40% / ...` from pactl.
int? parseVolume(String text) {
  if (RegExp(r'(\d+)%').firstMatch(text) case final m?) {
    return int.parse(m[1]!);
  }
  final m = RegExp(r'Volume: (\d+\.\d+)').firstMatch(text);
  return m == null ? null : (double.parse(m[1]!) * 100).round();
}

/// SYSTEM_POWER_STATUS.
final class _PowerStatus extends Struct {
  @Uint8()
  external int acLine;
  @Uint8()
  external int flag;
  @Uint8()
  external int percent;
  @Uint8()
  external int saver;
  @Uint32()
  external int lifeTime;
  @Uint32()
  external int fullLifeTime;
}
