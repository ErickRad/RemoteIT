import 'package:remoteit_shared/protocol.dart';

/// Turns the changes a phone keyboard makes to a text field (typing, fixing,
/// suggestions, swiping) into what must be typed on the computer.
///
/// The field always starts with an invisible mark. When the phone deletes the
/// mark there is nothing left here to delete, so the backspace is meant for
/// the computer.
abstract final class LiveText {
  static const mark = '\u200b';

  static ({int backspaces, String text}) diff(String before, String after) {
    final a = before.replaceAll(mark, '').runes.toList();
    final b = after.replaceAll(mark, '').runes.toList();
    var same = 0;
    while (same < a.length && same < b.length && a[same] == b[same]) {
      same++;
    }
    final extra = after.contains(mark) ? 0 : 1;
    return (
      // With text left, losing the mark means the field was replaced whole.
      backspaces: a.length - same + (a.isEmpty && b.isEmpty ? extra : 0),
      text: String.fromCharCodes(b.sublist(same)),
    );
  }

  static const _digits = [
    RemoteKey.digit0, RemoteKey.digit1, RemoteKey.digit2, RemoteKey.digit3, //
    RemoteKey.digit4, RemoteKey.digit5, RemoteKey.digit6, RemoteKey.digit7,
    RemoteKey.digit8, RemoteKey.digit9,
  ];

  /// The key to combine with Ctrl, Alt... for a typed character.
  static RemoteKey? keyFor(String char) {
    final c = char.toLowerCase();
    if (c == ' ') return RemoteKey.space;
    final digit = c.length == 1 ? int.tryParse(c) : null;
    if (digit != null) return _digits[digit];
    return RegExp(r'^[a-z]$').hasMatch(c) ? RemoteKey.values.byName(c) : null;
  }
}
