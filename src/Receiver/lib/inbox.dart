import 'dart:convert';
import 'dart:io';

/// Receives files from the phone in pieces and saves them in [folder].
class Inbox {
  Inbox(this.folder);
  final Directory Function() folder;

  /// A phone may not fill the disk.
  static const maxBytes = 2 << 30;

  final _open = <String, (File, int)>{};

  /// Takes the piece at [offset]; returns the saved name after the [last].
  /// Throws [FormatException] on a piece that does not fit.
  Future<String?> take(String name, int offset, String data, bool last) async {
    final clean = cleanFileName(name);
    final bytes = base64.decode(data);
    final File part;
    if (offset == 0) {
      final dir = folder()..createSync(recursive: true);
      part = File('${dir.path}${Platform.pathSeparator}.$clean.remoteit');
      await part.writeAsBytes(bytes, flush: true);
    } else {
      final (file, size) =
          _open[clean] ?? (throw const FormatException('Start again'));
      if (offset != size) throw const FormatException('A piece was lost');
      part = file;
      await part.writeAsBytes(bytes, mode: FileMode.append, flush: last);
    }
    final size = offset + bytes.length;
    if (size > maxBytes) {
      _open.remove(clean);
      await part.delete();
      throw const FormatException('The file is too large');
    }
    if (!last) {
      _open[clean] = (part, size);
      return null;
    }
    _open.remove(clean);
    final target = _free(part.parent, clean);
    await part.rename(target.path);
    return target.uri.pathSegments.last;
  }

  /// photo.jpg, then photo (1).jpg: nothing already there is overwritten.
  static File _free(Directory dir, String name) {
    final dot = name.lastIndexOf('.');
    final (stem, ext) = dot > 0
        ? (name.substring(0, dot), name.substring(dot))
        : (name, '');
    for (var i = 0; ; i++) {
      final f = File(
        '${dir.path}${Platform.pathSeparator}'
        '${i == 0 ? stem : '$stem ($i)'}$ext',
      );
      if (!f.existsSync()) return f;
    }
  }
}

/// Only a plain name: no folders, nothing hidden, nothing Windows refuses.
String cleanFileName(String name) {
  var n = name.split(RegExp(r'[/\\]')).last;
  n = n.replaceAll(RegExp(r'[\x00-\x1f<>:"|?*]'), '_').trim();
  n = n.replaceFirst(RegExp(r'^\.+'), '');
  if (n.length > 120) n = n.substring(n.length - 120);
  return n.isEmpty ? 'file' : n;
}
