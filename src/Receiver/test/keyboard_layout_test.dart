import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_receiver/input/keyboard_layout.dart';

/// Types through libxkbcommon, the library every Wayland and X11 desktop uses
/// to turn keys into characters, so the tables are checked against the truth.
class Xkb {
  Xkb(this.lib, String layout, String variant) {
    final ctx = lib
        .lookupFunction<
          Pointer<Void> Function(Int),
          Pointer<Void> Function(int)
        >('xkb_context_new')(0);
    final names = calloc<Pointer<Utf8>>(5);
    names[0] = 'evdev'.toNativeUtf8();
    names[1] = (layout == 'br' ? 'abnt2' : 'pc105').toNativeUtf8();
    names[2] = layout.toNativeUtf8();
    names[3] = variant.toNativeUtf8();
    names[4] = ''.toNativeUtf8();
    final keymap = lib
        .lookupFunction<
          Pointer<Void> Function(Pointer<Void>, Pointer<Pointer<Utf8>>, Int),
          Pointer<Void> Function(Pointer<Void>, Pointer<Pointer<Utf8>>, int)
        >('xkb_keymap_new_from_names')(ctx, names, 0);
    expect(keymap, isNot(nullptr));
    state = lib
        .lookupFunction<
          Pointer<Void> Function(Pointer<Void>),
          Pointer<Void> Function(Pointer<Void>)
        >('xkb_state_new')(keymap);
    final table = lib
        .lookupFunction<
          Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, Int),
          Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, int)
        >(
          'xkb_compose_table_new_from_locale',
        )(ctx, 'en_US.UTF-8'.toNativeUtf8(), 0);
    expect(table, isNot(nullptr));
    compose = lib
        .lookupFunction<
          Pointer<Void> Function(Pointer<Void>, Int),
          Pointer<Void> Function(Pointer<Void>, int)
        >('xkb_compose_state_new')(table, 0);
  }

  final DynamicLibrary lib;
  late final Pointer<Void> state, compose;

  late final _update = lib
      .lookupFunction<
        Int Function(Pointer<Void>, Uint32, Int),
        int Function(Pointer<Void>, int, int)
      >('xkb_state_update_key');
  late final _sym = lib
      .lookupFunction<
        Uint32 Function(Pointer<Void>, Uint32),
        int Function(Pointer<Void>, int)
      >('xkb_state_key_get_one_sym');
  late final _utf8 = lib
      .lookupFunction<
        Int Function(Pointer<Void>, Uint32, Pointer<Utf8>, Size),
        int Function(Pointer<Void>, int, Pointer<Utf8>, int)
      >('xkb_state_key_get_utf8');
  late final _feed = lib
      .lookupFunction<
        Int Function(Pointer<Void>, Uint32),
        int Function(Pointer<Void>, int)
      >('xkb_compose_state_feed');
  late final _status = lib
      .lookupFunction<Int Function(Pointer<Void>), int Function(Pointer<Void>)>(
        'xkb_compose_state_get_status',
      );
  late final _composed = lib
      .lookupFunction<
        Int Function(Pointer<Void>, Pointer<Utf8>, Size),
        int Function(Pointer<Void>, Pointer<Utf8>, int)
      >('xkb_compose_state_get_utf8');

  String type(List<Stroke> strokes) => using((a) {
    final buffer = a<Uint8>(32).cast<Utf8>();
    final out = StringBuffer();
    for (final s in strokes) {
      if (s.shift) _update(state, 42 + 8, 1);
      if (s.altGr) _update(state, 100 + 8, 1);
      _feed(compose, _sym(state, s.code + 8));
      switch (_status(compose)) {
        case 0: // nothing
          _utf8(state, s.code + 8, buffer, 32);
          out.write(buffer.toDartString());
        case 2: // composed
          _composed(compose, buffer, 32);
          out.write(buffer.toDartString());
        case 3: // cancelled
          out.write('<cancelled>');
      }
      _update(state, s.code + 8, 1);
      _update(state, s.code + 8, 0);
      if (s.altGr) _update(state, 100 + 8, 0);
      if (s.shift) _update(state, 42 + 8, 0);
    }
    return out.toString();
  });
}

void main() {
  DynamicLibrary? lib;
  try {
    lib = DynamicLibrary.open('libxkbcommon.so.0');
  } on ArgumentError {
    lib = null;
  }
  final skip = !Platform.isLinux || lib == null ? 'needs libxkbcommon' : null;

  for (final (layout, name, variant) in [
    (KeyboardLayout.us, 'us', ''),
    (KeyboardLayout.usIntl, 'us', 'intl'),
    (KeyboardLayout.br, 'br', ''),
  ]) {
    test('${layout.label} types what it promises', () {
      final xkb = Xkb(lib!, name, variant);
      final wrong = <String>[];
      for (final c in layout.characters) {
        final got = xkb.type(layout.strokesFor(c)!);
        final plain = switch (c) {
          '\n' => '\r',
          _ => c,
        };
        // US has no accents: the plain letter stands in.
        final approximated =
            layout == KeyboardLayout.us && c.codeUnitAt(0) > 127;
        if (got != plain && !approximated) wrong.add('$c -> $got');
      }
      expect(wrong, isEmpty);
      for (var i = 32; i < 127; i++) {
        expect(
          layout.strokesFor(String.fromCharCode(i)),
          isNotNull,
          reason: 'ASCII ${String.fromCharCode(i)}',
        );
      }
      for (final c in 'áàâãéêíóôõúüçÁÃÇ'.split('')) {
        expect(layout.strokesFor(c), isNotNull, reason: c);
      }
    }, skip: skip);
  }

  test('layout names', () {
    expect(KeyboardLayout.parse('br', ''), KeyboardLayout.br);
    expect(KeyboardLayout.parse('br,us', ','), KeyboardLayout.br);
    expect(KeyboardLayout.parse('us', 'intl'), KeyboardLayout.usIntl);
    expect(KeyboardLayout.parse('de', ''), KeyboardLayout.us);
    expect(KeyboardLayout.us.strokesFor('👋'), isNull);
  });
}
