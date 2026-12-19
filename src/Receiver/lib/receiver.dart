import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:remoteit_shared/protocol.dart';

import 'input/input.dart';
import 'input/keyboard_layout.dart';
import 'store.dart';

typedef DriverOpener = InputDriver Function(KeyboardLayout Function() layout);

/// Glues the network host, the input driver and what is saved on disk.
class Receiver extends ChangeNotifier implements InputSink {
  Receiver(
    this.store, {
    this.openDriver = openInputDriver,
    int port = defaultPort,
  }) : layout =
           store.layout ??
           (Platform.isLinux ? KeyboardLayout.detect() : KeyboardLayout.us) {
    host = RemoteHost(
      identity: store.identity,
      name: cleanName(Platform.localHostname, fallback: 'Computer'),
      os: Platform.isWindows ? HostOs.windows : HostOs.linux,
      sink: this,
      devices: store.devices,
      port: port,
      onDevicesChanged: (devices) {
        store.devices = devices;
        _save();
      },
    )..addListener(notifyListeners);
  }

  final Store store;
  final DriverOpener openDriver;
  late final RemoteHost host;
  InputDriver? _driver;
  InputProblem? inputProblem;
  KeyboardLayout layout;
  bool saveFailed = false;

  Future<void> start() async {
    openInput();
    await host.start();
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

  void _save() {
    try {
      store.save();
      saveFailed = false;
    } on FileSystemException {
      saveFailed = true;
    }
  }

  @override
  void dispose() {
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
  void key(RemoteKey key, bool down) => _driver?.key(key, down);
  @override
  void text(String text) => _driver?.text(text);
}
