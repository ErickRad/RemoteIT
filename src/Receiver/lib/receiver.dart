import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:remoteit_shared/protocol.dart';

import 'autostart.dart';
import 'desktop.dart';
import 'inbox.dart';
import 'input/input.dart';
import 'package:remoteit_shared/keyboard_layout.dart';
import 'store.dart';

typedef DriverOpener = InputDriver Function(KeyboardLayout Function() layout);

/// Glues the network host, the input driver and what is saved on disk.
class Receiver extends ChangeNotifier implements InputSink {
  Receiver(
    this.store, {
    this.openDriver = openInputDriver,
    Desktop? desktop,
    Autostart? autostart,
    int port = defaultPort,
  }) : desktop = desktop ?? Desktop.open(),
       autostart = autostart ?? Autostart.open(),
       layout =
           store.layout ??
           (Platform.isLinux ? KeyboardLayout.detect() : KeyboardLayout.us) {
    host = RemoteHost(
      identity: store.identity,
      name: cleanName(Platform.localHostname, fallback: 'Computer'),
      os: Platform.isWindows ? HostOs.windows : HostOs.linux,
      sink: this,
      devices: store.devices,
      port: port,
      onRequest: answer,
      onDevicesChanged: (devices) {
        store.devices = devices;
        _save();
      },
    )..addListener(notifyListeners);
  }

  final Store store;
  final DriverOpener openDriver;
  final Desktop desktop;
  final Autostart autostart;
  bool startsAtLogin = false;
  late final RemoteHost host;
  InputDriver? _driver;
  InputProblem? inputProblem;
  KeyboardLayout layout;
  bool saveFailed = false;
  late final inbox = Inbox(() => desktop.downloads);

  /// The phone asked to keep this computer awake.
  bool awake = false;

  /// A sleep or shutdown the phone asked for later.
  Timer? _timer;
  PowerAction? _timerAction;
  final _timerClock = Stopwatch();
  Duration _timerAfter = Duration.zero;

  Map<String, Object?> get _timerState => _timer == null
      ? {}
      : {
          'action': _timerAction!.name,
          'seconds': (_timerAfter - _timerClock.elapsed).inSeconds,
        };

  Future<void> start() async {
    openInput();
    await host.start();
    startsAtLogin = await autostart.enabled;
    notifyListeners();
  }

  void openInput() {
    if (_driver != null) return;
    try {
      _driver = openDriver(() => layout);
      inputProblem = null;
    } on InputException catch (e) {
      inputProblem = e.problem;
    }
    notifyListeners();
  }

  void setLayout(KeyboardLayout value) {
    layout = store.layout = value;
    _save();
    notifyListeners();
  }

  Future<void> setStartsAtLogin(bool on) async {
    try {
      await autostart.set(on);
      startsAtLogin = on;
      saveFailed = false;
    } on IOException {
      saveFailed = true;
    }
    notifyListeners();
  }

  /// What a paired phone asks for. Anything malformed throws, and the phone
  /// is told that it did not work.
  Future<Map<String, Object?>> answer(Map<String, dynamic> request) async {
    try {
      switch (request['do']) {
        case 'clipboard.read':
          return {'text': await desktop.readClipboard()};
        case 'clipboard.write':
          await desktop.writeClipboard(request['text'] as String);
        case 'open':
          final address = Uri.tryParse(request['address'] as String);
          // Nothing that opens a file or starts a program.
          if (address == null ||
              !const {'http', 'https'}.contains(address.scheme) ||
              address.host.isEmpty) {
            return {'error': 'Only web addresses can be opened'};
          }
          await desktop.openLink(address);
        case 'power':
          await desktop.power(
            PowerAction.values.byName(request['action'] as String),
          );
        case 'media':
          return await desktop.media();
        case 'volume':
          await desktop.setVolume((request['percent'] as int).clamp(0, 100));
        case 'seek':
          await desktop.seek((request['by'] as int).clamp(-36000000, 36000000));
        case 'info':
          return {
            'battery': await desktop.battery(),
            'macs': await desktop.macAddresses(),
            'awake': awake,
            'timer': _timerState,
          };
        case 'awake':
          await setAwake(request['on'] as bool);
          return {'awake': awake};
        case 'timer':
          final minutes = request['minutes'] as int;
          _timer?.cancel();
          _timer = null;
          if (minutes > 0) {
            final action = PowerAction.values.byName(
              request['action'] as String,
            );
            if (action != PowerAction.sleep && action != PowerAction.shutdown) {
              return {'error': 'Only sleep and shut down can wait'};
            }
            _timerAction = action;
            _timerAfter = Duration(minutes: minutes.clamp(1, 24 * 60));
            _timerClock
              ..reset()
              ..start();
            _timer = Timer(_timerAfter, () {
              _timer = null;
              notifyListeners();
              desktop.power(action).catchError((Object e) {
                debugPrint('Timer: $e');
              });
            });
          }
          notifyListeners();
          return {'timer': _timerState};
        case 'file':
          try {
            final saved = await inbox.take(
              request['name'] as String,
              request['offset'] as int,
              request['data'] as String,
              request['last'] as bool,
            );
            return {'saved': ?saved};
          } on FormatException catch (e) {
            return {'error': e.message};
          } on FileSystemException {
            return {'error': 'Could not save in ${desktop.downloads.path}'};
          }
        default:
          return {'error': 'Update RemoteIT Receiver on the computer'};
      }
      return {};
    } on DesktopException catch (e) {
      return {'error': e.message};
    }
  }

  void _save() {
    try {
      store.save();
      saveFailed = false;
    } on FileSystemException {
      saveFailed = true;
    }
  }

  /// When the phone set a timer, the computer says so, with a way out.
  Duration? get timerLeft =>
      _timer == null ? null : _timerAfter - _timerClock.elapsed;
  PowerAction? get timerAction => _timer == null ? null : _timerAction;

  Future<void> setAwake(bool on) async {
    await desktop.stayAwake(on);
    awake = on;
    notifyListeners();
  }

  void cancelTimer() {
    _timer?.cancel();
    _timer = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (awake) desktop.stayAwake(false).ignore();
    host
      ..removeListener(notifyListeners)
      ..dispose(); // releases what the phone was holding, so before the driver
    _driver?.close();
    super.dispose();
  }

  @override
  void move(int dx, int dy) => _driver?.move(dx, dy);
  @override
  void scroll(int dx, int dy) => _driver?.scroll(dx, dy);
  @override
  void button(PointerButton button, bool down) => _driver?.button(button, down);
  @override
  void key(RemoteKey key, bool down) {
    final chord = desktop.chord(key);
    if (chord == null) {
      _driver?.key(key, down);
    } else if (down) {
      for (final k in chord) {
        _driver?.key(k, true);
      }
      for (final k in chord.reversed) {
        _driver?.key(k, false);
      }
    }
  }

  @override
  void text(String text) => _driver?.text(text);
}
