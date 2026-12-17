
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../protocol.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.state,
  });

  final AppState state;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _id = TextEditingController();
  final _code = TextEditingController();

  final _caps = <String>{'view', 'control'};

  static const _capLabels = {
    'view': 'View',
    'control': 'Control',
    'files': 'Files',
    'camera': 'Camera',
  };

  @override
  void dispose() {
    _id.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _copyDeviceId(String id) async {
    await Clipboard.setData(
      ClipboardData(text: id),
    );

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Device ID copied'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;

    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final online = state.status == 'online';
        final connecting = state.status == 'connecting';

        final statusText = switch (state.status) {
          'online' => 'Ready for connections',
          'connecting' => 'Connecting to RDesk...',
          _ => 'Offline - reconnecting automatically',
        };

        final statusColor = online
            ? Colors.green
            : connecting
                ? Colors.orange
                : Colors.red;

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Device ID and connection status
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Your device ID',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: SelectableText(
                            formatId(state.identity.deviceId),
                            style: const TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 2,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Copy device ID',
                          icon: const Icon(Icons.copy),
                          onPressed: () => _copyDeviceId(
                            state.identity.deviceId,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          Icons.circle,
                          size: 12,
                          color: statusColor,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            statusText,
                            style: TextStyle(
                              color: statusColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (connecting)
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                            ),
                          ),
                      ],
                    ),
                    if (state.statusDetail != null &&
                        state.statusDetail!.trim().isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.errorContainer,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Theme.of(context).colorScheme.error
                                .withValues(alpha: 0.35),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.warning_amber_rounded,
                                  size: 18,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onErrorContainer,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Connection issue',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onErrorContainer,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            SelectableText(
                              state.statusDetail!,
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onErrorContainer,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'RDesk will retry automatically. You can copy this error and share it for troubleshooting.',
                              style: TextStyle(
                                fontSize: 11,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onErrorContainer,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    const Text(
                      'RDesk connects to its signaling server automatically.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 12),

            // Visible camera-session status and immediate stop control.
            if (state.host != null && state.host!.caps.contains('camera')) ...[
              const SizedBox(height: 12),
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.videocam, color: Theme.of(context).colorScheme.onErrorContainer),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Camera is active',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).colorScheme.onErrorContainer,
                              ),
                            ),
                          ),
                          const Icon(Icons.circle, size: 10, color: Colors.red),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Your camera is being streamed to the connected device. Android may also show its camera privacy indicator.',
                        style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: Theme.of(context).colorScheme.error,
                            foregroundColor: Theme.of(context).colorScheme.onError,
                          ),
                          icon: const Icon(Icons.stop_circle_outlined),
                          label: const Text('Stop camera session'),
                          onPressed: () => state.host?.end('stopped_by_device_user'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],

            const SizedBox(height: 12),

            // Connect to another device
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Connect to a device',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _id,
                      keyboardType: TextInputType.number,
                      maxLength: 9,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(9),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Remote device ID',
                        hintText: 'Enter 9-digit ID',
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text('Permissions'),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final entry in _capLabels.entries)
                          FilterChip(
                            label: Text(entry.value),
                            selected: _caps.contains(entry.key),
                            onSelected: (selected) {
                              setState(() {
                                if (selected) {
                                  _caps.add(entry.key);
                                  if (entry.key == 'camera') _caps.remove('view');
                                  if (entry.key == 'view') _caps.remove('camera');
                                } else {
                                  _caps.remove(entry.key);
                                }
                              });
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        icon: const Icon(Icons.link),
                        label: const Text('Connect'),
                        onPressed: online
                            ? () {
                                FocusScope.of(context).unfocus();

                                state.connectTo(
                                  _id.text,
                                  _caps.isEmpty
                                      ? ['view']
                                      : _caps.toList(),
                                );
                              }
                            : null,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'The other device must approve every connection.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 12),

            // Pair trusted device
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pair a trusted device',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Pairing lets you recognize a device you have '
                      'previously trusted.',
                    ),
                    const SizedBox(height: 12),
                    if (state.pairCode != null) ...[
                      const Text('Your pairing code'),
                      const SizedBox(height: 4),
                      SelectableText(
                        state.pairCode!,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Text(
                        'This code is valid for 2 minutes.',
                        style: TextStyle(fontSize: 12),
                      ),
                      const SizedBox(height: 8),
                    ],
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.qr_code),
                        label: const Text('Show my pairing code'),
                        onPressed:
                            online ? state.startPairOffer : null,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _code,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Code from other device',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: online
                            ? () {
                                FocusScope.of(context).unfocus();
                                state.claimPair(
                                  _id.text,
                                  _code.text,
                                );
                              }
                            : null,
                        child: const Text('Pair device'),
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Pairing uses the remote device ID entered above.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
