import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'wire.dart';

/// Delivers whole JSON messages, each exactly once, over packets that may be
/// lost. Pointer input does not use this: there only the latest state matters.
class Courier {
  Courier({required this.send, required this.onMessage});

  /// Sends one part, or the acknowledgement of one.
  final void Function(bool ack, Uint8List body) send;
  final void Function(Map<String, dynamic> message) onMessage;

  static const _partSize = 1000;
  static const maxBytes = _partSize * 255;

  /// Parts on the air at once, so a long text does not choke the pointer.
  static const _window = 16;

  final _outgoing = <int, Map<int, Uint8List>>{};
  final _incoming = <int, Map<int, Uint8List>>{};
  final _finished = <int>[];
  int _nextId = 1;
  Timer? _repeat;

  /// Throws [ArgumentError] when the message is larger than [maxBytes].
  void post(Map<String, Object?> message) {
    final bytes = utf8.encode(jsonEncode(message));
    if (bytes.length > maxBytes) {
      throw ArgumentError('message too large: ${bytes.length} bytes');
    }
    final id = _nextId++;
    final count = (bytes.length / _partSize).ceil();
    _outgoing[id] = {
      for (var i = 0; i < count; i++)
        i:
            (ByteWriter()
                  ..u32(id)
                  ..u8(i)
                  ..u8(count)
                  ..bytes(
                    bytes.sublist(i * _partSize).take(_partSize).toList(),
                  ))
                .done(),
    };
    for (final part in _outgoing[id]!.values.take(_window)) {
      send(false, part);
    }
    _repeat ??= Timer.periodic(const Duration(milliseconds: 80), (_) {
      for (final part
          in _outgoing.values.expand((m) => m.values).take(_window)) {
        send(false, part);
      }
    });
  }

  void onAck(ByteReader r) {
    final id = r.u32(), index = r.u8();
    final parts = _outgoing[id];
    if (parts?.remove(index) == null) return;
    if (parts!.length >= _window) {
      send(false, parts.values.elementAt(_window - 1));
    } else if (parts.isEmpty) {
      _outgoing.remove(id);
      if (_outgoing.isEmpty) close();
    }
  }

  void onPart(ByteReader r) {
    final id = r.u32(), index = r.u8(), count = r.u8();
    if (index >= count) throw const FormatException('bad part');
    if (!_finished.contains(id)) {
      // The other side is paired, but it still may not eat all the memory.
      if (!_incoming.containsKey(id) && _incoming.length >= 8) return;
      final parts = _incoming[id] ??= {};
      parts[index] = r.rest();
      if (parts.length == count) {
        _incoming.remove(id);
        _finished.add(id);
        if (_finished.length > 64) _finished.removeAt(0);
        _ack(id, index);
        final text = utf8.decode([
          for (var i = 0; i < count; i++) ...?parts[i],
        ]);
        if (jsonDecode(text) case final Map<String, dynamic> message) {
          onMessage(message);
        }
        return;
      }
    }
    _ack(id, index);
  }

  void _ack(int id, int index) => send(
    true,
    (ByteWriter()
          ..u32(id)
          ..u8(index))
        .done(),
  );

  void close() {
    _repeat?.cancel();
    _repeat = null;
    _outgoing.clear();
  }
}
