import 'package:flutter/services.dart';

/// Small things only the native side knows, see MainActivity.kt.
const _channel = MethodChannel('remoteit/device');

Future<String> deviceName() async {
  try {
    return await _channel.invokeMethod<String>('name') ?? 'Phone';
  } on PlatformException {
    return 'Phone';
  } on MissingPluginException {
    return 'Phone';
  }
}

Future<void> keepAwake(bool on) async {
  try {
    await _channel.invokeMethod<void>('keepAwake', on);
  } on MissingPluginException {
    // The screen just turns off as usual.
  }
}
