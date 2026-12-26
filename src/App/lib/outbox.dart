import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:remoteit_shared/protocol.dart';

/// A file copied out of another app, waiting to go to the computer.
typedef OutgoingFile = ({String path, String name});

/// Raw bytes in one request; in base64 it stays under one message.
const filePiece = 144 * 1024;

/// Sends [file] in pieces, each waiting for the computer to save the last.
/// Returns the name it was saved under, or throws the computer's message.
Future<String> sendFile(
  Remote remote,
  OutgoingFile file,
  void Function(double done) progress,
) async {
  final source = await File(file.path).open();
  try {
    final size = await source.length();
    var offset = 0;
    while (true) {
      final bytes = await source.read(filePiece);
      final last = offset + bytes.length >= size;
      final answer = await remote.request('file', {
        'name': file.name,
        'offset': offset,
        'data': base64.encode(bytes),
        'last': last,
      });
      if (answer['error'] case final String error) throw error;
      offset += bytes.length;
      progress(size == 0 ? 1 : offset / size);
      if (last) return answer['saved'] as String? ?? file.name;
    }
  } finally {
    await source.close();
  }
}

/// Files waiting for the computer, sent one after the other.
class Outbox extends ChangeNotifier {
  final _waiting = <OutgoingFile>[];

  /// The file going now and how much of it, 0 to 1.
  OutgoingFile? sending;
  double done = 0;

  /// What the last file came to: saved, or why not.
  String? result;

  bool get hasWaiting => _waiting.isNotEmpty;
  int get count => _waiting.length + (sending == null ? 0 : 1);

  void add(List<OutgoingFile> files) {
    final unreadable = [
      for (final f in files)
        if (f.path.isEmpty) f.name,
    ];
    if (unreadable.isNotEmpty) {
      result = unreadable.length == 1
          ? 'Could not read ${unreadable.single}'
          : 'Could not read ${unreadable.length} files';
    }
    _waiting.addAll(files.where((f) => f.path.isNotEmpty));
    notifyListeners();
  }

  void clear() {
    for (final f in _waiting) {
      _delete(f);
    }
    _waiting.clear();
    notifyListeners();
  }

  /// Sends everything waiting while [remote] stays connected.
  Future<void> run(Remote remote) async {
    if (sending != null) return;
    var saved = 0;
    String? lastSaved, failed;
    while (_waiting.isNotEmpty && remote.connected) {
      final file = sending = _waiting.removeAt(0);
      done = 0;
      notifyListeners();
      try {
        await sendFile(remote, file, (d) {
          done = d;
          notifyListeners();
        });
        saved++;
        lastSaved = file.name;
      } on String catch (e) {
        if (!remote.connected) {
          _waiting.insert(0, file); // goes again, from the start, next time
          break;
        }
        failed = '${file.name} was not sent: $e';
      } on FileSystemException {
        failed = 'Could not read ${file.name}';
      }
      _delete(file);
    }
    sending = null;
    if (failed != null || saved > 0) {
      result =
          failed ??
          (saved == 1
              ? 'Saved $lastSaved in Downloads'
              : 'Saved $saved files in Downloads');
    }
    notifyListeners();
  }

  /// The copy in this app's cache; the original stays where it was.
  static void _delete(OutgoingFile f) =>
      File(f.path).delete().then((_) {}, onError: (Object _) {});
}
