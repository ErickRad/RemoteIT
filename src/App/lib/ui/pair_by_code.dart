import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:remoteit_shared/protocol.dart';
import 'package:remoteit_shared/ui.dart';

String pairErrorText(PairError e) => switch (e) {
  PairError.unreachable =>
    'The computer did not answer. Check that RemoteIT Receiver is open and both are on the same network.',
  PairError.expiredCode => 'This code expired. Scan the one on the screen now.',
  PairError.denied => 'The computer refused the pairing.',
  PairError.busy =>
    'The computer is busy with another pairing. Try again in a few seconds.',
  PairError.cancelled => 'Pairing cancelled.',
  PairError.network => 'The phone is not connected to a network.',
};

Future<PairedHost?> showPairByCode(
  BuildContext context,
  RemoteClient client,
  FoundHost host,
) => showModalBottomSheet<PairedHost>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _PairSheet(client, host),
);

class _PairSheet extends StatefulWidget {
  const _PairSheet(this.client, this.host);
  final RemoteClient client;
  final FoundHost host;

  @override
  State<_PairSheet> createState() => _PairSheetState();
}

class _PairSheetState extends State<_PairSheet> {
  CodePairing? _pairing;
  bool _confirmed = false;
  PairError? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    setState(() {
      _error = null;
      _pairing = null;
      _confirmed = false;
    });
    try {
      final pairing = await widget.client.pairWithCode(widget.host);
      if (!mounted) return pairing.cancel();
      setState(() => _pairing = pairing);
    } on PairException catch (e) {
      if (mounted) setState(() => _error = e.error);
    }
  }

  Future<void> _confirm() async {
    setState(() => _confirmed = true);
    try {
      final host = await _pairing!.confirm();
      if (mounted) Navigator.pop(context, host);
    } on PairException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.error;
          _pairing = null;
        });
      }
    }
  }

  @override
  void dispose() {
    _pairing?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pairing = _pairing;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Pair with ${widget.host.name}', style: Txt.cardTitle),
            const SizedBox(height: 6),
            if (_error case final error?) ...[
              Text(pairErrorText(error), style: Txt.body),
              const SizedBox(height: 20),
              FilledButton(onPressed: _start, child: const Text('Try again')),
            ] else if (pairing == null) ...[
              const Text('Contacting the computer…', style: Txt.body),
              const SizedBox(height: 28),
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 20),
            ] else ...[
              const Text(
                'Does the computer show these same digits?',
                style: Txt.body,
              ),
              const SizedBox(height: 18),
              PairingDigits(pairing.code),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: _confirmed ? null : _confirm,
                child: Text(
                  _confirmed ? 'Now confirm on the computer…' : 'Digits match',
                ),
              ),
              const SizedBox(height: 4),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Finds a receiver by IP address; closes with it once it answers.
class AddressDialog extends StatefulWidget {
  const AddressDialog({super.key});

  @override
  State<AddressDialog> createState() => _AddressDialogState();
}

class _AddressDialogState extends State<AddressDialog> {
  final _text = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    final ip = InternetAddress.tryParse(
      // Some numeric keyboards only offer the comma.
      _text.text.trim().replaceAll(',', '.'),
    );
    if (ip == null || ip.type != InternetAddressType.IPv4) {
      setState(() => _error = 'Type an address like 192.168.0.10');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    await for (final h in discoverHosts(alsoAsk: [ip.address])) {
      if (!mounted) return;
      if (h.address != ip.address) continue;
      return Navigator.pop(context, h);
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _error = 'Nothing answered there';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add by address'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'RemoteIT Receiver shows it under "This computer".',
          style: Txt.body,
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _text,
          autofocus: true,
          enabled: !_busy,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'IP address',
            hintText: '192.168.0.10',
            errorText: _error,
          ),
          onSubmitted: (_) => _find(),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _busy ? null : _find,
        child: Text(_busy ? 'Looking…' : 'Find'),
      ),
    ],
  );
}
