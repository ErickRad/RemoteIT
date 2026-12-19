import 'dart:io';

/// One physical key press: evdev code plus modifiers.
typedef Stroke = ({int code, bool shift, bool altGr});

/// The kernel only takes keys, not characters, so typing text on Linux needs
/// to know which key the desktop will turn into which character.
enum KeyboardLayout {
  us('US'),
  usIntl('US Intl'),
  br('ABNT2');

  const KeyboardLayout(this.label);
  final String label;

  static const _letters = {
    'a': 30, 'b': 48, 'c': 46, 'd': 32, 'e': 18, 'f': 33, 'g': 34, 'h': 35, //
    'i': 23, 'j': 36, 'k': 37, 'l': 38, 'm': 50, 'n': 49, 'o': 24, 'p': 25,
    'q': 16, 'r': 19, 's': 31, 't': 20, 'u': 22, 'v': 47, 'w': 17, 'x': 45,
    'y': 21, 'z': 44,
  };

  /// code: plain character, shifted character.
  static const _digits = {
    2: '1!', 3: '2@', 4: '3#', 5: r'4$', 6: '5%', 7: '6', 8: '7&', 9: '8*', //
    10: '9(', 11: '0)', 12: '-_', 13: '=+', 51: ',<', 52: '.>',
  };
  static const _usKeys = {
    7: '6^',
    26: '[{',
    27: ']}',
    39: ';:',
    40: '\'"',
    41: '`~',
    43: r'\|',
    53: '/?', //
  };
  static const _usIntlKeys = {
    26: '[{', 27: ']}', 39: ';:', 43: r'\|', 53: '/?', //
  };
  static const _brKeys = {
    27: '[{', 39: 'çÇ', 41: '\'"', 43: ']}', 53: ';:', 86: r'\|', 89: '/?', //
  };

  static const _accents = {
    '´': 'áéíóúýÁÉÍÓÚÝ', '`': 'àèìòùÀÈÌÒÙ', '^': 'âêîôûÂÊÎÔÛ', //
    '~': 'ãõñÃÕÑ', '¨': 'äëïöüÄËÏÖÜ',
  };
  static const _bases = {
    '´': 'aeiouyAEIOUY', '`': 'aeiouAEIOU', '^': 'aeiouAEIOU', //
    '~': 'aonAON', '¨': 'aeiouAEIOU',
  };

  static Stroke _key(int code, {bool shift = false, bool altGr = false}) =>
      (code: code, shift: shift, altGr: altGr);

  Map<String, Stroke> get _dead => switch (this) {
    us => const {},
    usIntl => {
      '´': _key(40),
      '¨': _key(40, shift: true),
      '`': _key(41),
      '~': _key(41, shift: true),
      '^': _key(7, shift: true),
    },
    br => {
      '´': _key(26),
      '`': _key(26, shift: true),
      '~': _key(40),
      '^': _key(40, shift: true),
      '¨': _key(7, shift: true),
    },
  };

  static final _tables = <KeyboardLayout, Map<String, List<Stroke>>>{};

  Map<String, List<Stroke>> get _table => _tables[this] ??= _build();

  Map<String, List<Stroke>> _build() {
    final t = <String, List<Stroke>>{
      ' ': [_key(57)],
      '\n': [_key(28)],
      '\t': [_key(15)],
      for (final MapEntry(key: c, value: code) in _letters.entries) ...{
        c: [_key(code)],
        c.toUpperCase(): [_key(code, shift: true)],
      },
    };
    final keys = {
      ..._digits,
      ...switch (this) {
        us => _usKeys,
        usIntl => _usIntlKeys,
        br => _brKeys,
      },
    };
    keys.forEach((code, chars) {
      for (var i = 0; i < chars.length; i++) {
        t[chars[i]] = [_key(code, shift: i == 1)];
      }
    });
    final dead = _dead;
    _accents.forEach((accent, letters) {
      final prefix = dead[accent];
      for (var i = 0; i < letters.length; i++) {
        t[letters[i]] = [
          // Without that dead key, the plain letter beats losing it.
          ?prefix,
          ...t[_bases[accent]![i]]!,
        ];
      }
      // A dead key followed by space types the accent itself.
      if (prefix != null && accent != '´' && accent != '¨') {
        t[accent] = [prefix, _key(57)];
      }
    });
    if (this == usIntl) {
      t["'"] = [dead['´']!, _key(57)];
      t['"'] = [dead['¨']!, _key(57)];
      t['ç'] = [_key(51, altGr: true)];
      t['Ç'] = [_key(51, shift: true, altGr: true)];
    }
    if (this == us) {
      t['ç'] = t['c']!;
      t['Ç'] = t['C']!;
    }
    return t;
  }

  /// Null when this layout cannot type [char] (an emoji, for example).
  List<Stroke>? strokesFor(String char) => _table[char];

  Iterable<String> get characters => _table.keys;

  static KeyboardLayout parse(String layout, String variant) {
    if (layout.split(',').first.trim() == 'br') return br;
    return variant.contains('intl') ? usIntl : us;
  }

  /// Best guess from the desktop settings; the user can change it.
  static KeyboardLayout detect() {
    String find(String text, String pattern) =>
        RegExp(pattern, multiLine: true).firstMatch(text)?.group(1) ?? '';
    for (final (path, layout, variant) in [
      (
        '${Platform.environment['HOME']}/.config/kxkbrc',
        r'^LayoutList=(.+)$',
        r'^VariantList=(.+)$',
      ),
      (
        '/etc/default/keyboard',
        r'^XKBLAYOUT="?([^"\n]+)',
        r'^XKBVARIANT="?([^"\n]+)',
      ),
      (
        '/etc/X11/xorg.conf.d/00-keyboard.conf',
        r'"XkbLayout"\s+"([^"]+)"',
        r'"XkbVariant"\s+"([^"]+)"',
      ),
    ]) {
      try {
        final text = File(path).readAsStringSync();
        final found = find(text, layout);
        if (found.isNotEmpty) return parse(found, find(text, variant));
      } on FileSystemException {
        continue;
      }
    }
    return us;
  }
}
