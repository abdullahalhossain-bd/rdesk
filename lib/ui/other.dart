
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../native.dart';
import '../protocol.dart';

class RecentsPage extends StatelessWidget {
  const RecentsPage({
    super.key,
    required this.state,
  });

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        if (state.recents.isEmpty) {
          return const Center(
            child: Text('No sessions yet'),
          );
        }

        return ListView(
          children: [
            for (final recent in state.recents)
              ListTile(
                leading: Icon(
                  recent.role == 'viewer'
                      ? Icons.cast_connected
                      : Icons.screen_share,
                ),
                title: Text(formatId(recent.id)),
                subtitle: Text(
                  '${recent.role == 'viewer' ? 'You connected' : 'Connected to you'} - '
                  '${DateTime.fromMillisecondsSinceEpoch(recent.ts).toString().substring(0, 16)} - '
                  '${recent.reason}',
                ),
                trailing: Text(
                  recent.caps.join(', '),
                  style: const TextStyle(fontSize: 11),
                ),
                onTap: recent.role == 'viewer'
                    ? () => state.connectTo(
                          recent.id,
                          recent.caps,
                        )
                    : null,
              ),
          ],
        );
      },
    );
  }
}

class SecurityPage extends StatelessWidget {
  const SecurityPage({
    super.key,
    required this.state,
  });

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Permissions',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            ListTile(
              leading: Icon(
                state.accessibilityOn
                    ? Icons.check_circle
                    : Icons.cancel,
                color: state.accessibilityOn
                    ? Colors.green
                    : Colors.red,
              ),
              title: const Text(
                'Accessibility service (remote control)',
              ),
              subtitle: const Text(
                'Needed only if you want others to control this device. '
                'You enable it yourself in Android settings; RDesk never '
                'turns it on silently. It acts only while a session you '
                'approved with "control" is running.',
              ),
              trailing: TextButton(
                onPressed: Native.openAccessibilitySettings,
                child: const Text('Open'),
              ),
            ),
            const ListTile(
              leading: Icon(Icons.screen_share),
              title: Text('Screen capture'),
              subtitle: Text(
                'Android asks you each time a session starts. '
                'Secure screens (banking, passwords) appear black by design.',
              ),
            ),
            const Divider(),
            Text(
              'Your key fingerprint',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SelectableText(
              fingerprintOfPub(state.identity.pub),
              style: const TextStyle(
                fontFamily: 'monospace',
              ),
            ),
            const Divider(),
            Text(
              'Paired devices',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (state.paired.isEmpty)
              const Text('None'),
            for (final peer in state.paired)
              ListTile(
                title: Text(formatId(peer.id)),
                subtitle: state.hasCameraConsent(peer.id, peer.pub)
                    ? const Text('Remembered camera permission is enabled')
                    : const Text('Camera permission is not remembered'),
                trailing: Wrap(
                  spacing: 4,
                  children: [
                    if (state.hasCameraConsent(peer.id, peer.pub))
                      IconButton(
                        icon: const Icon(Icons.videocam_off),
                        tooltip: 'Revoke remembered camera permission',
                        onPressed: () => state.revokeCameraConsent(peer),
                      ),
                    IconButton(
                      icon: const Icon(Icons.link_off),
                      tooltip: 'Remove paired device',
                      onPressed: () => state.removePaired(peer),
                    ),
                  ],
                ),
              ),
            const Divider(),
            if (state.host != null || state.viewer != null)
              FilledButton.tonal(
                onPressed: state.endActive,
                child: const Text('Disconnect active session'),
              ),
            Text(
              'Activity log (this device)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final entry in state.audit.take(50))
              Text(
                entry,
                style: const TextStyle(
                  fontSize: 12,
                  fontFamily: 'monospace',
                ),
              ),
          ],
        );
      },
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.state,
  });

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final online = state.status == 'online';
        final connecting = state.status == 'connecting';

        final statusText = online
            ? 'Connected'
            : connecting
                ? 'Connecting...'
                : 'Offline - reconnecting automatically';

        final statusColor = online
            ? Colors.green
            : connecting
                ? Colors.orange
                : Colors.red;

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Settings',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Connection',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(
                          Icons.circle,
                          size: 12,
                          color: statusColor,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          statusText,
                          style: TextStyle(
                            color: statusColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'RDesk manages the connection automatically. '
                      'It connects when the app starts and retries '
                      'automatically if the connection is interrupted.',
                    ),
                    if (state.statusDetail != null && !online) ...[
                      const SizedBox(height: 8),
                      Text(
                        state.statusDetail!,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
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
