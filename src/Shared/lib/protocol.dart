/// Encrypted local-network protocol between the RemoteIT app and receiver.
library;

export 'src/client.dart';
export 'src/host.dart' hide discoverPacket;
export 'src/noise.dart' show KeyPair, bytesEqual;
export 'src/remote.dart';
export 'src/wire.dart'
    show
        HostOs,
        ReplyStatus,
        ByeReason,
        PointerButton,
        RemoteKey,
        PairingLink,
        cleanName,
        defaultPort;
