import 'package:flutter/material.dart';
import 'package:remoteit_shared/ui.dart';

import 'app_state.dart';
import 'platform.dart';
import 'ui/computers.dart';
import 'ui/lock.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    runApp(RemoteItApp(await AppState.load(SecureVault(), await deviceName())));
  } on Exception catch (e) {
    runApp(
      MaterialApp(
        theme: remoteItTheme(),
        home: Scaffold(
          body: Center(
            child: EmptyState(
              icon: Icons.lock_reset_rounded,
              title: 'RemoteIT cannot store its key',
              message: 'Restart the phone and try again.\n\n$e',
            ),
          ),
        ),
      ),
    );
  }
}

class RemoteItApp extends StatefulWidget {
  const RemoteItApp(this.state, {super.key});
  final AppState state;

  @override
  State<RemoteItApp> createState() => _RemoteItAppState();
}

class _RemoteItAppState extends State<RemoteItApp> {
  late final _lifecycle = AppLifecycleListener(
    onPause: widget.state.onPaused,
    onResume: widget.state.onResumed,
  );

  @override
  void initState() {
    super.initState();
    _lifecycle; // starts listening
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    widget.state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'RemoteIT',
    debugShowCheckedModeBanner: false,
    theme: remoteItTheme(),
    builder: (context, child) => LockGate(state: widget.state, child: child!),
    home: ComputersScreen(widget.state),
  );
}
