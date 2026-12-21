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
        builder: (context, _) {
          final colors = Theme.of(context).colorScheme;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),
            children: [
              RDeskPageBody(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const RDeskPageHeader(
                      title: 'Recent activity',
                      eyebrow: 'SESSION HISTORY',
                      subtitle:
                          'A local history of remote sessions started from this device.',
                    ),
                    if (state.recents.isEmpty)
                      const RDeskEmptyState(
                        icon: Icons.history_rounded,
                        title: 'No sessions yet',
                        message: 'Completed remote sessions will appear here.',
                      )
                    else
                      RDeskPanel(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            for (var i = 0; i < state.recents.length; i++) ...[
                              if (i > 0)
                                Divider(
                                    height: 1, color: colors.outlineVariant),
                              Builder(
                                builder: (context) {
                                  final recent = state.recents[i];
                                  final outgoing = recent.role == 'viewer';
                                  final when =
                                      DateTime.fromMillisecondsSinceEpoch(
                                              recent.ts)
                                          .toLocal();
                                  return ListTile(
                                    minVerticalPadding: 12,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 7),
                                    leading: Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color: colors.primary
                                            .withValues(alpha: .11),
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Icon(
                                          outgoing
                                              ? Icons.cast_connected_rounded
                                              : Icons.screen_share_outlined,
                                          color: colors.primary),
                                    ),
                                    title: Text(formatId(recent.id),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800)),
                                    subtitle: Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Text(
                                        '${outgoing ? 'Outgoing' : 'Incoming'} · ${MaterialLocalizations.of(context).formatShortDate(when)} · ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(when))}\n${recent.caps.join(' · ')} · ${recent.reason}',
                                        maxLines: 3,
                                      ),
                                    ),
                                    isThreeLine: true,
                                    trailing: outgoing
                                        ? IconButton(
                                            tooltip: 'Connect again',
                                            onPressed: () => state.connectTo(
                                                recent.id, recent.caps),
                                            icon: const Icon(
                                                Icons.refresh_rounded),
                                          )
                                        : Icon(Icons.chevron_right_rounded,
                                            color: colors.onSurfaceVariant),
                                  );
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      );
}

class SecurityPage extends StatelessWidget {
  const SecurityPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final colors = Theme.of(context).colorScheme;
          final enabled = state.accessibilityOn;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),
            children: [
              RDeskPageBody(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RDeskPageHeader(
                      title: 'Security & privacy',
                      eyebrow: 'DEVICE / TRUST',
                      subtitle:
                          'Review permissions, verify device identity and inspect local security events.',
                      trailing: IconButton.filledTonal(
                        tooltip: 'Settings',
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => Scaffold(
                              appBar: AppBar(title: const Text('Settings')),
                              body: SafeArea(child: SettingsPage(state: state)),
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.settings_outlined),
                      ),
                    ),
                    RDeskPanel(
                      padding: EdgeInsets.zero,
                      child: ListTile(
                        leading: const Icon(Icons.history_rounded),
                        title: const Text('Recent activity', style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: const Text('Review previous remote sessions'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => Scaffold(
                              appBar: AppBar(title: const Text('Recent activity')),
                              body: SafeArea(child: RecentsPage(state: state)),
                            ),
                          ),
                        ),
                      ),
                    ),
                    RDeskPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const RDeskSectionTitle('Device permissions'),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            minVerticalPadding: 10,
                            leading: Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: (enabled
                                        ? colors.primary
                                        : RDeskTokens.warning)
                                    .withValues(alpha: .12),
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: Icon(
                                  enabled
                                      ? Icons.verified_user_outlined
                                      : Icons.shield_outlined,
                                  color: enabled
                                      ? colors.primary
                                      : RDeskTokens.warning),
                            ),
                            title: const Text('Accessibility service',
                                style: TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text(enabled
                                ? 'Enabled · remote control is available'
                                : 'Disabled · remote control is unavailable'),
                            trailing: TextButton(
                                onPressed: Native.openAccessibilitySettings,
                                child: const Text('Manage')),
                          ),
                          Divider(height: 18, color: colors.outlineVariant),
                          const ListTile(
                            contentPadding: EdgeInsets.zero,
                            minVerticalPadding: 8,
                            leading: Icon(Icons.screen_share_outlined),
                            title: Text('Screen capture',
                                style: TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text(
                                'Android asks for screen-capture approval when a session starts. Secure screens remain protected.'),
                          ),
                          Divider(height: 18, color: colors.outlineVariant),
                          const ListTile(
                            contentPadding: EdgeInsets.zero,
                            minVerticalPadding: 8,
                            leading: Icon(Icons.privacy_tip_outlined),
                            title: Text('Camera, microphone & location',
                                style: TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text(
                                'Each feature requires its own permission and explicit session action. Android privacy indicators remain visible while sharing.'),
                          ),
                        ],
                      ),
                    ),
                    RDeskPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const RDeskSectionTitle('Device identity'),
                          Text('Public-key fingerprint',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: colors.onSurfaceVariant)),
                          const SizedBox(height: 9),
                          SelectableText(
                            fingerprintOfPub(state.identity.pub),
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                    fontFamily: 'monospace',
                                    height: 1.7,
                                    letterSpacing: .25),
                          ),
                          const SizedBox(height: 9),
                          Text(
                            'Compare this fingerprint with the other device when verifying identity.',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                    color: colors.onSurfaceVariant,
                                    height: 1.45),
                          ),
                        ],
                      ),
                    ),
                    if (state.host != null || state.viewer != null)
                      RDeskPanel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const RDeskSectionTitle('Active session'),
                            Text(
                                'A remote session is currently active on this device.',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: colors.onSurfaceVariant)),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                    backgroundColor: colors.error,
                                    foregroundColor: colors.onError),
                                onPressed: state.endActive,
                                icon: const Icon(Icons.call_end_rounded),
                                label: const Text('End active session'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    RDeskPanel(
                      padding: EdgeInsets.zero,
                      child: ExpansionTile(
                        leading: Icon(
                            state.auditIntegrityValid
                                ? Icons.verified_user_outlined
                                : Icons.gpp_bad_outlined,
                            color: state.auditIntegrityValid
                                ? colors.primary
                                : colors.error),
                        title: const Text('Security audit log',
                            style: TextStyle(fontWeight: FontWeight.w800)),
                        subtitle: Text(
                            '${state.audit.length} local events · newest first'),
                        childrenPadding:
                            const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        children: [
                          Row(
                            children: [
                              Icon(
                                  state.auditIntegrityValid
                                      ? Icons.check_circle_outline_rounded
                                      : Icons.warning_amber_rounded,
                                  color: state.auditIntegrityValid
                                      ? colors.primary
                                      : colors.error,
                                  size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  state.auditIntegrityValid
                                      ? 'Local hash-chain integrity verified'
                                      : 'Integrity check failed — log may have been modified',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: state.auditIntegrityValid
                                            ? colors.primary
                                            : colors.error,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Copy audit log as JSON',
                                onPressed: state.audit.isEmpty
                                    ? null
                                    : () {
                                        final json = state.audit
                                            .map((event) => event.toJson())
                                            .toList();
                                        Clipboard.setData(ClipboardData(
                                            text: jsonEncode(json)));
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(const SnackBar(
                                                content: Text(
                                                    'Audit log copied as JSON')));
                                      },
                                icon: const Icon(Icons.copy_all_rounded),
                              ),
                            ],
                          ),
                          Divider(height: 18, color: colors.outlineVariant),
                          if (state.audit.isEmpty)
                            const Text('No security events recorded yet.')
                          else
                            for (final event in state.audit.take(100))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 13),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      event.outcome == 'warning'
                                          ? Icons.warning_amber_rounded
                                          : event.outcome == 'success'
                                              ? Icons
                                                  .check_circle_outline_rounded
                                              : Icons.info_outline_rounded,
                                      size: 18,
                                      color: event.outcome == 'warning'
                                          ? RDeskTokens.warning
                                          : colors.primary,
                                    ),
                                    const SizedBox(width: 9),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(event.detail,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w700)),
                                          const SizedBox(height: 4),
                                          Text(
                                            '${DateTime.fromMillisecondsSinceEpoch(event.timestamp).toLocal().toString().substring(0, 19)} · ${event.type.toUpperCase()} · ${event.outcome.toUpperCase()}'
                                            '${event.deviceId == null ? '' : ' · Device ${event.deviceId}'}',
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall
                                                ?.copyWith(
                                                    fontFamily: 'monospace',
                                                    color: colors
                                                        .onSurfaceVariant),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'Hash: ${event.hash.substring(0, event.hash.length > 16 ? 16 : event.hash.length)}…',
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall
                                                ?.copyWith(
                                                    fontFamily: 'monospace',
                                                    color: colors
                                                        .onSurfaceVariant),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          const SizedBox(height: 4),
                          Text(
                            'Logs are stored locally (up to 200 events). Hash chaining detects accidental or unsophisticated edits; it is not server-backed or tamper-proof against a compromised device.',
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(
                                    color: colors.onSurfaceVariant,
                                    height: 1.4),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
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
          final colors = Theme.of(context).colorScheme;
          final online = state.status == 'online';
          final connecting = state.status == 'connecting';
          final color = online
              ? colors.primary
              : connecting
                  ? RDeskTokens.warning
                  : colors.error;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),
            children: [
              RDeskPageBody(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const RDeskPageHeader(
                      title: 'Settings',
                      eyebrow: 'PREFERENCES / SYSTEM',
                      subtitle: 'Connection health and service information.',
                    ),
                    RDeskPanel(
                      accent: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          RDeskSectionTitle(
                            'Signaling connection',
                            trailing: TextButton.icon(
                              onPressed: connecting ? null : state.connect,
                              icon: const Icon(Icons.refresh_rounded, size: 17),
                              label: const Text('Reconnect'),
                            ),
                          ),
                          RDeskStatusBadge(
                            label: online
                                ? 'CONNECTED'
                                : connecting
                                    ? 'CONNECTING'
                                    : 'OFFLINE',
                            color: color,
                            icon: online
                                ? Icons.check_circle_rounded
                                : connecting
                                    ? Icons.sync_rounded
                                    : Icons.cloud_off_outlined,
                          ),
                          const SizedBox(height: 13),
                          Text(
                            'RDesk connects automatically and retries when the connection is interrupted.',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                    color: colors.onSurfaceVariant,
                                    height: 1.45),
                          ),
                          const SizedBox(height: 15),
                          Text('SIGNALING ENDPOINT',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.1,
                                      color: colors.onSurfaceVariant)),
                          const SizedBox(height: 7),
                          SelectableText(state.serverUrl,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(fontFamily: 'monospace')),
                          if (state.statusDetail != null && !online) ...[
                            const SizedBox(height: 12),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: colors.error.withValues(alpha: .09),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: colors.error.withValues(alpha: .25)),
                              ),
                              child: SelectableText(state.statusDetail!,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(color: colors.error)),
                            ),
                          ],
                        ],
                      ),
                    ),
                    RDeskPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const RDeskSectionTitle('About RDesk'),
                          const ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.devices_rounded),
                            title: Text('RDesk'),
                            subtitle: Text('Remote device access'),
                          ),
                          Divider(height: 16, color: colors.outlineVariant),
                          const ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.lock_outline_rounded),
                            title: Text('Privacy by approval'),
                            subtitle: Text(
                                'Incoming access requests require approval from the device owner.'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      );
}
