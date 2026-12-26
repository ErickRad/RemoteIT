import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:remoteit_shared/keyboard_layout.dart';
import 'package:remoteit_shared/protocol.dart';

import 'bluetooth_remote.dart';
import 'outbox.dart';

/// A key combination the user saved as a button.
class Shortcut {
  const Shortcut(this.label, this.keys);
  final String label;
  final List<RemoteKey> keys;

  static Shortcut? fromJson(Object? j) {
    if (j case {'label': final String label, 'keys': final List names}) {
      final keys = [for (final n in names) ?RemoteKey.values.asNameMap()[n]];
      if (keys.isNotEmpty) return Shortcut(label, keys);
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'label': label,
    'keys': [for (final k in keys) k.name],
  };
}

class Settings {
  const Settings({
    this.pointerSpeed = 1.5,
    this.scrollSpeed = 1,
    this.airSpeed = 1,
    this.accelerate = true,
    this.inertia = true,
    this.naturalScroll = true,
    this.tapAndDrag = true,
    this.holdForRightClick = true,
    this.edgeScroll = false,
    this.volumeKeys = true,
    this.haptics = true,
    this.requireUnlock = false,
    this.shortcuts = const [],
    this.bluetoothLayout,
    this.leftHanded = false,
    this.scrollTicks = true,
    this.openLast = true,
    this.snippets = const [],
    this.links = const [],
  });

  factory Settings.fromJson(Map<String, dynamic> j) {
    const d = Settings();
    double speed(String key, double fallback) =>
        ((j[key] as num?)?.toDouble() ?? fallback).clamp(0.25, 4);
    return Settings(
      pointerSpeed: speed('pointerSpeed', d.pointerSpeed),
      scrollSpeed: speed('scrollSpeed', d.scrollSpeed),
      airSpeed: speed('airSpeed', d.airSpeed),
      accelerate: j['accelerate'] as bool? ?? d.accelerate,
      inertia: j['inertia'] as bool? ?? d.inertia,
      naturalScroll: j['naturalScroll'] as bool? ?? d.naturalScroll,
      tapAndDrag: j['tapAndDrag'] as bool? ?? d.tapAndDrag,
      holdForRightClick: j['holdForRightClick'] as bool? ?? d.holdForRightClick,
      edgeScroll: j['edgeScroll'] as bool? ?? d.edgeScroll,
      volumeKeys: j['volumeKeys'] as bool? ?? d.volumeKeys,
      haptics: j['haptics'] as bool? ?? d.haptics,
      requireUnlock: j['requireUnlock'] as bool? ?? d.requireUnlock,
      shortcuts: [
        for (final s in j['shortcuts'] as List? ?? []) ?Shortcut.fromJson(s),
      ],
      bluetoothLayout: KeyboardLayout.values.asNameMap()[j['bluetoothLayout']],
      leftHanded: j['leftHanded'] as bool? ?? d.leftHanded,
      scrollTicks: j['scrollTicks'] as bool? ?? d.scrollTicks,
      openLast: j['openLast'] as bool? ?? d.openLast,
      snippets: [...?(j['snippets'] as List?)?.whereType<String>()],
      links: [...?(j['links'] as List?)?.whereType<String>()],
    );
  }

  final double pointerSpeed, scrollSpeed, airSpeed;

  /// The pointer goes further when the finger is fast.
  final bool accelerate;
  final bool inertia, naturalScroll, tapAndDrag, holdForRightClick, edgeScroll;

  /// The phone's volume buttons change the computer's volume.
  final bool volumeKeys;
  final bool haptics, requireUnlock;
  final List<Shortcut> shortcuts;

  /// Over Bluetooth the phone sends keys, so it must know the layout of the
  /// computer. Null until the user picks one.
  final KeyboardLayout? bluetoothLayout;

  /// The main button is on the right, as for a mouse in the left hand.
  final bool leftHanded;

  /// A light tick while scrolling, like the notches of a wheel.
  final bool scrollTicks;

  /// Opening RemoteIT goes straight to the computer used last, when it is on.
  final bool openLast;

  /// Texts typed with one tap.
  final List<String> snippets;

  /// Links opened on the computer, newest first.
  final List<String> links;

  Map<String, dynamic> toJson() => {
    'pointerSpeed': pointerSpeed,
    'scrollSpeed': scrollSpeed,
    'airSpeed': airSpeed,
    'accelerate': accelerate,
    'inertia': inertia,
    'naturalScroll': naturalScroll,
    'tapAndDrag': tapAndDrag,
    'holdForRightClick': holdForRightClick,
    'edgeScroll': edgeScroll,
    'volumeKeys': volumeKeys,
    'haptics': haptics,
    'requireUnlock': requireUnlock,
    'shortcuts': shortcuts,
    'bluetoothLayout': ?bluetoothLayout?.name,
    'leftHanded': leftHanded,
    'scrollTicks': scrollTicks,
    'openLast': openLast,
    'snippets': snippets,
    'links': links,
  };

  Settings copyWith({
    double? pointerSpeed,
    double? scrollSpeed,
    double? airSpeed,
    bool? accelerate,
    bool? inertia,
    bool? naturalScroll,
    bool? tapAndDrag,
    bool? holdForRightClick,
    bool? edgeScroll,
    bool? volumeKeys,
    bool? haptics,
    bool? requireUnlock,
    List<Shortcut>? shortcuts,
    KeyboardLayout? bluetoothLayout,
    bool? leftHanded,
    bool? scrollTicks,
    bool? openLast,
    List<String>? snippets,
    List<String>? links,
  }) => Settings(
    pointerSpeed: pointerSpeed ?? this.pointerSpeed,
    scrollSpeed: scrollSpeed ?? this.scrollSpeed,
    airSpeed: airSpeed ?? this.airSpeed,
    accelerate: accelerate ?? this.accelerate,
    inertia: inertia ?? this.inertia,
    naturalScroll: naturalScroll ?? this.naturalScroll,
    tapAndDrag: tapAndDrag ?? this.tapAndDrag,
    holdForRightClick: holdForRightClick ?? this.holdForRightClick,
    edgeScroll: edgeScroll ?? this.edgeScroll,
    volumeKeys: volumeKeys ?? this.volumeKeys,
    haptics: haptics ?? this.haptics,
    requireUnlock: requireUnlock ?? this.requireUnlock,
    shortcuts: shortcuts ?? this.shortcuts,
    bluetoothLayout: bluetoothLayout ?? this.bluetoothLayout,
    leftHanded: leftHanded ?? this.leftHanded,
    scrollTicks: scrollTicks ?? this.scrollTicks,
    openLast: openLast ?? this.openLast,
    snippets: snippets ?? this.snippets,
    links: links ?? this.links,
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
  AppState._(
    this._vault,
    this.client,
    this._hosts,
    this._settings,
    this._macs,
    this.lastHost,
  ) : locked = _settings.requireUnlock {
    client
      ..addListener(notifyListeners)
      ..addListener(_askInfo)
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

  /// Text from another app, waiting for the user to pick what to do with it.
  final shared = ValueNotifier<String?>(null);

  /// Set while the air mouse is on: the volume buttons press these mouse
  /// buttons instead.
  final airButtons = ValueNotifier<void Function(PointerButton, bool)?>(null);

  /// Files from other apps or the picker, waiting for a computer.
  final outbox = Outbox();

  /// Battery, timer and the like of the computer connected now.
  final info = ValueNotifier<Map<String, dynamic>>(const {});

  /// Hardware addresses of each computer, to wake it up.
  final Map<String, List<String>> _macs;

  /// The id of the computer controlled last.
  String? lastHost;

  /// Opening the last computer happens once, when the app starts.
  bool autoOpened = false;

  List<String> macsOf(PairedHost host) => _macs[host.id] ?? const [];

  String? _infoFor;

  /// Once per connection: the computer tells its addresses and state.
  void _askInfo() {
    final host = client.host;
    if (!client.connected || host == null) {
      if (_infoFor != null) info.value = const {};
      _infoFor = null;
      return;
    }
    if (_infoFor == host.id || !client.hasServices) return;
    _infoFor = host.id;
    if (lastHost != host.id) {
      lastHost = host.id;
      _save();
    }
    unawaited(refreshInfo());
  }

  Future<void> refreshInfo() async {
    final host = client.host;
    final answer = await client.request('info');
    if (answer['error'] != null || host == null) return;
    info.value = answer;
    final macs = [...?(answer['macs'] as List?)?.whereType<String>()];
    if (macs.isNotEmpty && macs.join() != _macs[host.id]?.join()) {
      _macs[host.id] = macs;
      _save();
    }
  }

  /// How long the slides have been on, across tabs. A buzz every five
  /// minutes tells the time without a look at the phone.
  final talk = Stopwatch();
  Timer? _talkBuzz;

  void startTalk() {
    if (talk.isRunning) return;
    talk.start();
    _talkBuzz = Timer.periodic(const Duration(minutes: 5), (_) {
      if (_settings.haptics) unawaited(HapticFeedback.heavyImpact());
    });
    notifyListeners();
  }

  void resetTalk() {
    talk
      ..stop()
      ..reset();
    _talkBuzz?.cancel();
    notifyListeners();
  }

  BluetoothRemote? _bluetooth;

  /// The phone as a Bluetooth mouse, made when first used.
  BluetoothRemote get bluetooth => _bluetooth ??= BluetoothRemote(
    PhoneBluetooth(),
    layout: () => bluetoothLayout,
  )..addListener(notifyListeners);

  KeyboardLayout get bluetoothLayout =>
      _settings.bluetoothLayout ??
      (WidgetsBinding.instance.platformDispatcher.locale.countryCode == 'BR'
          ? KeyboardLayout.br
          : KeyboardLayout.us);

  /// What the control screen drives.
  Remote get remote {
    final b = _bluetooth;
    return b != null && b.state != LinkState.idle ? b : client;
  }

  List<PairedHost> get hosts => List.unmodifiable(_hosts);
  Settings get settings => _settings;

  static Future<AppState> load(Vault vault, String deviceName) async {
    KeyPair? identity;
    var hosts = <PairedHost>[];
    var settings = const Settings();
    var macs = <String, List<String>>{};
    String? last;
    try {
      final key = await vault.read('identity');
      if (key != null) identity = KeyPair(base64.decode(key));
      final json =
          jsonDecode(await vault.read('state') ?? '{}') as Map<String, dynamic>;
      settings = Settings.fromJson(
        json['settings'] as Map<String, dynamic>? ?? {},
      );
      macs = {
        for (final MapEntry(:key, :value)
            in (json['wake'] as Map<String, dynamic>? ?? {}).entries)
          key: [...(value as List).whereType<String>()],
      };
      last = json['last'] as String?;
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
      macs,
      last,
    );
  }

  void _save() => unawaited(
    _vault
        .write(
          'state',
          jsonEncode({
            'settings': _settings,
            'wake': _macs,
            'last': ?lastHost,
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
    _macs.remove(host.id);
    if (lastHost == host.id) lastHost = null;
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
    unawaited(_bluetooth?.resume());
  }

  @override
  void dispose() {
    client
      ..removeListener(notifyListeners)
      ..dispose();
    _bluetooth
      ?..removeListener(notifyListeners)
      ..dispose();
    shared.dispose();
    airButtons.dispose();
    outbox.dispose();
    _talkBuzz?.cancel();
    info.dispose();
    super.dispose();
  }
}
