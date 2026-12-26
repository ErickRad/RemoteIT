import 'package:flutter/services.dart';

import 'outbox.dart';

/// Small things only the native side knows, see MainActivity.kt.
abstract final class Device {
  static const _channel = MethodChannel('remoteit/device');

  static Future<T?> _call<T>(String method, [Object? argument]) async {
    try {
      return await _channel.invokeMethod<T>(method, argument);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<String> name() async => await _call<String>('name') ?? 'Phone';

  /// Screen on, and the Wi-Fi radio in low latency mode.
  static Future<void> controlling(bool on) => _call('controlling', on);

  /// The volume buttons go to [listen] instead of changing this phone.
  static Future<void> captureVolume(bool on) => _call('captureVolume', on);

  /// Text another app shared with this one. Returned only once.
  static Future<String?> takeShared() => _call('takeShared');

  /// Files another app shared, copied into the cache. Returned only once.
  static Future<List<OutgoingFile>> takeSharedFiles() =>
      _files(_call<List<Object?>>('takeSharedFiles'));

  /// The system file picker; empty when the user backs out.
  static Future<List<OutgoingFile>> pickFiles() =>
      _files(_call<List<Object?>>('pickFiles'));

  /// A file the phone could not read comes without a path.
  static Future<List<OutgoingFile>> _files(Future<List<Object?>?> list) async =>
      [
        for (final f in await list ?? const [])
          if (f case {'name': final String name})
            (path: f['path'] as String? ?? '', name: name),
      ];

  static Future<T?> bluetooth<T>(String method, [Object? argument]) =>
      _call('bluetooth.$method', argument);
  static void Function(String state, String? name, String? address)?
  onBluetooth;

  /// [up] is which key; [down] whether pressed; [repeat] while held down.
  static void Function(bool up, bool down, bool repeat)? onVolumeKey;
  static void Function()? onShared;

  static void listen() => _channel.setMethodCallHandler((call) async {
    switch (call.method) {
      case 'volumeKey':
        final a = call.arguments as Map;
        onVolumeKey?.call(
          a['up'] as bool,
          a['down'] as bool,
          a['repeat'] as bool,
        );
      case 'bluetooth':
        final a = call.arguments as Map;
        onBluetooth?.call(
          a['state'] as String,
          a['name'] as String?,
          a['address'] as String?,
        );
      case 'shared':
        onShared?.call();
    }
  });
}
