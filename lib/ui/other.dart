import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../native.dart';
import '../protocol.dart';
import 'rdesk_ui.dart';

class RecentsPage extends StatelessWidget {
  const RecentsPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: state,
    builder: (context, _) => ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: [
        const RDeskPageHeader(title: 'Recent sessions', subtitle: 'Your latest remote access activity on this device.'),
        if (state.recents.isEmpty)
          const RDeskEmptyState(icon: Icons.history_rounded, title: 'No sessions yet', message: 'Completed remote sessions will appear here.')
        else
          RDeskPanel(padding: EdgeInsets.zero, child: Column(children: [
            for (var i = 0; i < state.recents.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              Builder(builder: (context) {
                final recent = state.recents[i];
                final viewer = recent.role == 'viewer';
                final when = DateTime.fromMillisecondsSinceEpoch(recent.ts).toLocal().toString().substring(0, 16);
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                  leading: Container(
                    width: 42, height: 42,
                    decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary.withValues(alpha: .11), borderRadius: BorderRadius.circular(13)),
                    child: Icon(viewer ? Icons.cast_connected : Icons.screen_share_outlined, color: Theme.of(context).colorScheme.primary),
                  ),
                  title: Text(formatId(recent.id), style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('${viewer ? 'Outgoing' : 'Incoming'} · $when\n${recent.caps.join(' · ')} · ${recent.reason}', maxLines: 3),
                  ),
                  isThreeLine: true,
                  trailing: viewer ? IconButton(tooltip: 'Connect again', onPressed: () => state.connectTo(recent.id, recent.caps), icon: const Icon(Icons.refresh_rounded)) : const Icon(Icons.chevron_right_rounded),
                );
              }),
            ],
          ])),
      ],
    ),
  );
}

class SecurityPage extends StatelessWidget {
  const SecurityPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: state,
    builder: (context, _) {
      final enabled = state.accessibilityOn;
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        children: [
          const RDeskPageHeader(title: 'Security & privacy', eyebrow: 'DEVICE / TRUST', subtitle: 'Manage permissions, trusted devices and local activity.'),
          RDeskPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const RDeskSectionTitle('Device permissions'),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(enabled ? Icons.verified_user_outlined : Icons.shield_outlined, color: enabled ? const Color(0xFF55D6A5) : Theme.of(context).colorScheme.onSurfaceVariant),
              title: const Text('Accessibility service', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(enabled ? 'Enabled · remote control is available' : 'Disabled · remote control is unavailable'),
              trailing: TextButton(onPressed: Native.openAccessibilitySettings, child: const Text('Manage')),
            ),
            const Divider(height: 20),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.screen_share_outlined),
              title: Text('Screen capture', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('Android asks for screen-capture permission when a session starts. Secure screens remain protected.'),
            ),
          ])),
          RDeskPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const RDeskSectionTitle('Device identity'),
            const Text('Public-key fingerprint'),
            const SizedBox(height: 8),
            SelectableText(fingerprintOfPub(state.identity.pub), style: Theme.of(context).textTheme.bodySmall?.copyWith(fontFamily: 'monospace', height: 1.6)),
            const SizedBox(height: 9),
            Text('Compare this fingerprint with the other device when verifying identity.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ])),
          RDeskPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            RDeskSectionTitle('Trusted devices', trailing: Text('${state.paired.length}', style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w800))),
            if (state.paired.isEmpty)
              const Text('No paired devices yet.')
            else
              for (final peer in state.paired)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Container(width: 40, height: 40, decoration: BoxDecoration(color: const Color(0xFF55D6A5).withValues(alpha: .10), borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.devices_other_rounded, color: Color(0xFF55D6A5))),
                  title: Text(formatId(peer.id), style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(state.hasCameraConsent(peer.id, peer.pub) ? 'Remembered camera permission enabled' : 'Camera permission not remembered'),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Device options',
                    onSelected: (value) {
                      if (value == 'revoke') state.revokeCameraConsent(peer);
                      if (value == 'remove') state.removePaired(peer);
                    },
                    itemBuilder: (_) => [
                      if (state.hasCameraConsent(peer.id, peer.pub))
                        const PopupMenuItem(value: 'revoke', child: Text('Revoke camera permission')),
                      const PopupMenuItem(value: 'remove', child: Text('Remove trusted device')),
                    ],
                  ),
                ),
          ])),
          if (state.host != null || state.viewer != null)
            RDeskPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const RDeskSectionTitle('Active session'),
              const Text('A remote session is currently active on this device.'),
              const SizedBox(height: 12),
              SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: state.endActive, icon: const Icon(Icons.link_off_rounded), label: const Text('End active session'))),
            ])),
          RDeskPanel(padding: EdgeInsets.zero, child: ExpansionTile(
            leading: const Icon(Icons.receipt_long_outlined),
            title: const Text('Security audit log', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('${state.audit.length} local events · newest first'),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Row(children: [
                Icon(state.auditIntegrityValid ? Icons.verified_user_outlined : Icons.gpp_bad_outlined,
                    color: state.auditIntegrityValid ? const Color(0xFF55D6A5) : Theme.of(context).colorScheme.error, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(
                  state.auditIntegrityValid ? 'Local hash-chain integrity verified' : 'Integrity check failed — log may have been modified',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: state.auditIntegrityValid ? const Color(0xFF55D6A5) : Theme.of(context).colorScheme.error,
                    fontWeight: FontWeight.w700,
                  ),
                )),
                IconButton(
                  tooltip: 'Copy audit log as JSON',
                  onPressed: state.audit.isEmpty ? null : () {
                    final json = state.audit.map((event) => event.toJson()).toList();
                    Clipboard.setData(ClipboardData(text: jsonEncode(json)));
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Audit log copied as JSON')));
                  },
                  icon: const Icon(Icons.copy_all_rounded),
                ),
              ]),
              const Divider(height: 18),
              if (state.audit.isEmpty)
                const Text('No security events recorded yet.')
              else
                for (final event in state.audit.take(100))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(
                        event.outcome == 'warning' ? Icons.warning_amber_rounded
                            : event.outcome == 'success' ? Icons.check_circle_outline_rounded
                            : Icons.info_outline_rounded,
                        size: 18,
                        color: event.outcome == 'warning' ? Colors.orange : Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 9),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(event.detail, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 3),
                        Text(
                          '${DateTime.fromMillisecondsSinceEpoch(event.timestamp).toLocal().toString().substring(0, 19)} · ${event.type.toUpperCase()} · ${event.outcome.toUpperCase()}'
                          '${event.deviceId == null ? '' : ' · Device ${event.deviceId}'}',
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(fontFamily: 'monospace', color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                        Text('Hash: ${event.hash.substring(0, event.hash.length > 16 ? 16 : event.hash.length)}…',
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(fontFamily: 'monospace', color: Theme.of(context).colorScheme.onSurfaceVariant)),
                      ])),
                    ]),
                  ),
              const SizedBox(height: 4),
              Text('Logs are stored locally (up to 200 events). Hash chaining detects accidental or unsophisticated edits; it is not server-backed or tamper-proof against a compromised device.',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ],
          )),
        ],
      );
    },
  );
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: state,
    builder: (context, _) {
      final online = state.status == 'online';
      final connecting = state.status == 'connecting';
      final color = online ? const Color(0xFF55D6A5) : connecting ? const Color(0xFFE6B65C) : Theme.of(context).colorScheme.error;
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        children: [
          const RDeskPageHeader(title: 'Settings', eyebrow: 'PREFERENCES / SYSTEM', subtitle: 'Connection health, service information and privacy defaults.'),
          RDeskPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            RDeskSectionTitle('Signaling connection', trailing: TextButton.icon(onPressed: state.connect, icon: const Icon(Icons.refresh_rounded, size: 16), label: const Text('Reconnect'))),
            RDeskStatusBadge(label: online ? 'CONNECTED' : connecting ? 'CONNECTING' : 'OFFLINE', color: color, icon: online ? Icons.check_circle : connecting ? Icons.sync : Icons.cloud_off_outlined),
            const SizedBox(height: 13),
            const Text('RDesk connects automatically and retries when the connection is interrupted.'),
            const SizedBox(height: 12),
            const Text('SIGNALING ENDPOINT', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: Color(0xFF9BAEA7))),
            const SizedBox(height: 5),
            SelectableText(state.serverUrl, style: const TextStyle(fontSize: 11, fontFamily: 'monospace')),
            if (state.statusDetail != null && !online) ...[
              const SizedBox(height: 12),
              SelectableText(state.statusDetail!, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
            ],
          ])),
          RDeskPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const RDeskSectionTitle('About RDesk'),
            const ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.devices_rounded), title: Text('RDesk'), subtitle: Text('Remote device access')),
            const Divider(height: 16),
            const ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.lock_outline_rounded), title: Text('Privacy by approval'), subtitle: Text('Incoming access requests require permission from the device owner.')),
          ])),
        ],
      );
    },
  );
}
