import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:remoteit_shared/protocol.dart';

class Settings {
  const Settings({
    this.pointerSpeed = 1.5,
    this.scrollSpeed = 1,
    this.airSpeed = 1,
    this.naturalScroll = true,
    this.haptics = true,
    this.requireUnlock = false,
  });

  factory Settings.fromJson(Map<String, dynamic> j) {
    const d = Settings();
    double speed(String key, double fallback) =>
        ((j[key] as num?)?.toDouble() ?? fallback).clamp(0.25, 4);
    return Settings(
      pointerSpeed: speed('pointerSpeed', d.pointerSpeed),
      scrollSpeed: speed('scrollSpeed', d.scrollSpeed),
      airSpeed: speed('airSpeed', d.airSpeed),
      naturalScroll: j['naturalScroll'] as bool? ?? d.naturalScroll,
      haptics: j['haptics'] as bool? ?? d.haptics,
      requireUnlock: j['requireUnlock'] as bool? ?? d.requireUnlock,
    );
  }

  final double pointerSpeed, scrollSpeed, airSpeed;
  final bool naturalScroll, haptics, requireUnlock;

  Map<String, dynamic> toJson() => {
    'pointerSpeed': pointerSpeed,
    'scrollSpeed': scrollSpeed,
    'airSpeed': airSpeed,
    'naturalScroll': naturalScroll,
    'haptics': haptics,
    'requireUnlock': requireUnlock,
  };

  Settings copyWith({
    double? pointerSpeed,
    double? scrollSpeed,
    double? airSpeed,
    bool? naturalScroll,
    bool? haptics,
    bool? requireUnlock,
  }) => Settings(
    pointerSpeed: pointerSpeed ?? this.pointerSpeed,
    scrollSpeed: scrollSpeed ?? this.scrollSpeed,
    airSpeed: airSpeed ?? this.airSpeed,
    naturalScroll: naturalScroll ?? this.naturalScroll,
    haptics: haptics ?? this.haptics,
    requireUnlock: requireUnlock ?? this.requireUnlock,
  );
}

/// Key/value storage, encrypted by the system keystore.
abstract interface class Vault {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> clear();
}

class SecureVault implements Vault {
  static const _storage = FlutterSecureStorage();
  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
  @override
  Future<void> clear() => _storage.deleteAll();
}

class AppState extends ChangeNotifier {
  AppState._(this._vault, this.client, this._hosts, this._settings)
    : locked = _settings.requireUnlock {
    client
      ..addListener(notifyListeners)
      ..onHostChanged = _remember;
  }

  final Vault _vault;
  final RemoteClient client;
  final List<PairedHost> _hosts;
  Settings _settings;

  /// Nothing is shown or controlled until the owner unlocks.
  bool locked;

  /// True while the system asks for the fingerprint, which also pauses the app.
  bool authenticating = false;
  PairedHost? _resumeWith;

  List<PairedHost> get hosts => List.unmodifiable(_hosts);
  Settings get settings => _settings;

  static Future<AppState> load(Vault vault, String deviceName) async {
    KeyPair? identity;
    var hosts = <PairedHost>[];
    var settings = const Settings();
    try {
      final key = await vault.read('identity');
      if (key != null) identity = KeyPair(base64.decode(key));
      final json =
          jsonDecode(await vault.read('state') ?? '{}') as Map<String, dynamic>;
      settings = Settings.fromJson(
        json['settings'] as Map<String, dynamic>? ?? {},
      );
      hosts = [
        for (final h in json['hosts'] as List? ?? [])
          PairedHost(
            publicKey: base64.decode(h['key'] as String),
            name: h['name'] as String,
            os: HostOs.values.asNameMap()[h['os']] ?? HostOs.other,
            address: h['address'] as String,
            port: h['port'] as int,
          ),
      ];
    } on Object {
      // The keystore was reset or the data is damaged. Pairing again is safe;
      // refusing to open is not.
      identity = null;
      hosts = [];
      try {
        await vault.clear();
      } on Object {
        // Writing below tells whether storage works at all.
      }
    }
    if (identity == null) {
      identity = KeyPair.generate();
      await vault.write('identity', base64.encode(identity.private));
    }
    return AppState._(
      vault,
      RemoteClient(identity: identity, deviceName: deviceName),
      hosts,
      settings,
    );
  }

  void _save() => unawaited(
    _vault
        .write(
          'state',
          jsonEncode({
            'settings': _settings,
            'hosts': [
              for (final h in _hosts)
                {
                  'key': base64.encode(h.publicKey),
                  'name': h.name,
                  'os': h.os.name,
                  'address': h.address,
                  'port': h.port,
                },
            ],
          }),
        )
        .onError((Object e, _) => debugPrint('Could not save: $e')),
  );

  set settings(Settings value) {
    _settings = value;
    _save();
    notifyListeners();
  }

  void _remember(PairedHost host) {
    final i = _hosts.indexWhere((h) => h.id == host.id);
    i < 0 ? _hosts.add(host) : _hosts[i] = host;
    _save();
    notifyListeners();
  }

  void addAndConnect(PairedHost host) {
    _remember(host);
    client.connect(host);
  }

  void forget(PairedHost host) {
    _hosts.removeWhere((h) => h.id == host.id);
    if (client.host?.id == host.id) client.disconnect();
    _save();
    notifyListeners();
  }

  void unlock() {
    locked = false;
    _reconnect();
    notifyListeners();
  }

  /// In the background the phone lets go of the computer right away.
  void onPaused() {
    if (authenticating) return;
    _resumeWith ??= client.state == LinkState.idle ? null : client.host;
    if (_resumeWith != null) client.suspend();
    if (_settings.requireUnlock) locked = true;
    notifyListeners();
  }

  void onResumed() {
    if (!locked) _reconnect();
  }

  void _reconnect() {
    final host = _resumeWith;
    _resumeWith = null;
    if (host != null) client.connect(host);
  }

  @override
  void dispose() {
    client
      ..removeListener(notifyListeners)
      ..dispose();
    super.dispose();
  }
}
