import 'dart:io';
import 'dart:typed_data';

/// The Wake-on-LAN magic packet: six 0xFF, then the address sixteen times.
/// Null when [mac] is not a hardware address.
Uint8List? magicPacket(String mac) {
  final hex = mac.replaceAll(RegExp('[:-]'), '');
  if (!RegExp(r'^[0-9a-fA-F]{12}$').hasMatch(hex)) return null;
  final address = [
    for (var i = 0; i < 12; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ];
  return Uint8List.fromList([
    for (var i = 0; i < 6; i++) 0xFF,
    for (var i = 0; i < 16; i++) ...address,
  ]);
}

/// Broadcasts to the whole network and to the computer's own /24, where
/// routers let it through more often.
Future<void> wake(List<String> macs, String lastAddress) async {
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  try {
    socket.broadcastEnabled = true;
    final targets = [InternetAddress('255.255.255.255')];
    final parts = lastAddress.split('.');
    if (parts.length == 4 && InternetAddress.tryParse(lastAddress) != null) {
      targets.add(InternetAddress('${parts.take(3).join('.')}.255'));
    }
    for (final mac in macs) {
      final packet = magicPacket(mac);
      if (packet == null) continue;
      for (final to in targets) {
        for (final port in const [9, 7]) {
          socket.send(packet, to, port);
        }
      }
    }
  } finally {
    socket.close();
  }
}
