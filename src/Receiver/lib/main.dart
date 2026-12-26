import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:remoteit_shared/ui.dart';

import 'receiver.dart';
import 'store.dart';
import 'ui/home.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final store = Store(Store.defaultDirectory());
  final Receiver receiver;
  try {
    store.load();
    receiver = Receiver(store);
  } on FileSystemException catch (e) {
    runApp(
      ReceiverApp(
        home: Scaffold(
          body: Center(
            child: EmptyState(
              title: 'RemoteIT cannot use its settings folder',
              message: '${e.message}\n${e.path ?? store.directory.path}',
            ),
          ),
        ),
      ),
    );
    return;
  }
  receiver.start();
  // Says goodbye to the phone and releases held keys before quitting.
  AppLifecycleListener(
    onExitRequested: () async {
      receiver.host.stop();
      return AppExitResponse.exit;
    },
  );
  // Closing the window only hides it, so a phone asking to pair brings it back.
  const window = MethodChannel('remoteit/window');
  var asking = false;
  receiver.addListener(() {
    final now = receiver.host.pairingRequest != null;
    if (now && !asking) window.invokeMethod<void>('show');
    asking = now;
  });
  runApp(ReceiverApp(home: ReceiverHome(receiver)));
}

class ReceiverApp extends StatelessWidget {
  const ReceiverApp({super.key, required this.home});
  final Widget home;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'RemoteIT Receiver',
    debugShowCheckedModeBanner: false,
    theme: remoteItTheme(),
    home: home,
  );
}
