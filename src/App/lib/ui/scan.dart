import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:remoteit_shared/protocol.dart';
import 'package:remoteit_shared/ui.dart';

import 'pair_by_code.dart';

/// Pops with the computer once paired.
class ScanScreen extends StatefulWidget {
  const ScanScreen(this.client, {super.key});
  final RemoteClient client;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _camera = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  String _hint = 'Point at the code in RemoteIT Receiver';
  bool _problem = false;
  bool _busy = false;
  String? _failed;

  @override
  void dispose() {
    unawaited(_camera.dispose());
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy) return;
    for (final code in capture.barcodes) {
      final text = code.rawValue;
      if (text == null || text == _failed) continue;
      final link = PairingLink.tryParse(text);
      if (link == null) {
        setState(() {
          _problem = true;
          _hint = 'That is not a RemoteIT code';
        });
        continue;
      }
      unawaited(HapticFeedback.mediumImpact());
      setState(() {
        _busy = true;
        _problem = false;
        _hint = 'Pairing with ${link.name}…';
      });
      try {
        final host = await widget.client.pairWithLink(link);
        if (mounted) Navigator.pop(context, host);
      } on PairException catch (e) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _problem = true;
          _failed = e.error == PairError.expiredCode ? text : null;
          _hint = pairErrorText(e.error);
        });
      }
      return;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: Stack(
      fit: StackFit.expand,
      children: [
        MobileScanner(
          controller: _camera,
          onDetect: _onDetect,
          errorBuilder: (context, error) => ColoredBox(
            color: background,
            child: Center(
              child: EmptyState(
                icon: Icons.no_photography_outlined,
                title: 'The camera is not available',
                message:
                    error.errorCode == MobileScannerErrorCode.permissionDenied
                    ? 'Allow the camera for RemoteIT in the system settings, or go back and pick the computer under Nearby.'
                    : 'Go back and pick the computer under Nearby: pairing works without the camera.',
              ),
            ),
          ),
          overlayBuilder: (context, _) => const _Frame(),
        ),
        SafeArea(
          child: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black54,
                  foregroundColor: Colors.white,
                ),
                tooltip: 'Back',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
            ),
          ),
        ),
        SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.all(screenPadding),
              child: Semantics(
                liveRegion: true,
                child: AppCard(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_busy)
                        const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        )
                      else
                        Icon(
                          _problem
                              ? Icons.error_outline_rounded
                              : Icons.qr_code_2_rounded,
                          color: _problem ? statusWarning : accent,
                          size: 22,
                        ),
                      const SizedBox(width: 14),
                      Flexible(child: Text(_hint, style: Txt.body)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _Frame extends StatelessWidget {
  const _Frame();

  @override
  Widget build(BuildContext context) => Center(
    child: FractionallySizedBox(
      widthFactor: 0.68,
      child: AspectRatio(
        aspectRatio: 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: Colors.white, width: 3),
            borderRadius: BorderRadius.circular(28),
          ),
        ),
      ),
    ),
  );
}
