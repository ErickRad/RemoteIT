import 'dart:async';

import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:remoteit_shared/ui.dart';

import '../app_state.dart';

/// Asks for the fingerprint, face or screen lock. Null when it cannot ask.
Future<bool?> authenticate(AppState state, String reason) async {
  state.authenticating = true;
  try {
    return await LocalAuthentication().authenticate(localizedReason: reason);
  } on LocalAuthException catch (e) {
    return switch (e.code) {
      LocalAuthExceptionCode.noCredentialsSet ||
      LocalAuthExceptionCode.noBiometricHardware ||
      LocalAuthExceptionCode.noBiometricsEnrolled => null,
      _ => false,
    };
  } finally {
    state.authenticating = false;
  }
}

class LockGate extends StatelessWidget {
  const LockGate({super.key, required this.state, required this.child});
  final AppState state;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) => Stack(
      fit: StackFit.expand,
      children: [
        // Stays mounted, so unlocking returns to the same place.
        ExcludeSemantics(
          excluding: state.locked,
          child: ExcludeFocus(excluding: state.locked, child: child),
        ),
        if (state.locked) _LockScreen(state),
      ],
    ),
  );
}

class _LockScreen extends StatefulWidget {
  const _LockScreen(this.state);
  final AppState state;

  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  bool _unavailable = false;

  // The app locks while it leaves the screen, so ask when it comes back. The
  // system prompt pauses the app too, and must not cause another prompt.
  bool _askOnResume = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onPause: () => _askOnResume = !widget.state.authenticating,
      onResume: () {
        if (_askOnResume) unawaited(_ask());
        _askOnResume = false;
      },
    );
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
      _askOnResume = true;
    } else {
      unawaited(_ask());
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    if (widget.state.authenticating) return;
    final ok = await authenticate(
      widget.state,
      'Unlock to control your computer',
    );
    if (!mounted) return;
    if (ok ?? false) {
      widget.state.unlock();
    } else {
      setState(() => _unavailable = ok == null);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: EmptyState(
        icon: Icons.lock_outline_rounded,
        title: 'RemoteIT is locked',
        message: _unavailable
            ? 'This phone has no screen lock. Set one up in the system settings to unlock RemoteIT.'
            : 'Use your fingerprint, face or screen lock.',
        action: FilledButton(onPressed: _ask, child: const Text('Unlock')),
      ),
    ),
  );
}
