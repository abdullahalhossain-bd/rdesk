import 'package:flutter/material.dart';

import '../app_state.dart';
import '../protocol.dart';
import 'rdesk_ui.dart';
import 'viewer.dart';

class ActiveSessionPage extends StatelessWidget {
  const ActiveSessionPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final host = state.host;
          final viewer = state.viewer;
          final session = host ?? viewer;
          final colors = Theme.of(context).colorScheme;

          if (session == null) {
            final recents = state.recents;
            return ListView(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),
              children: [
                RDeskPageBody(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const RDeskPageHeader(
                        eyebrow: 'LIVE WORKSPACE',
                        title: 'Active session',
                        subtitle:
                            'Connection health, sharing controls and transfer status.',
                      ),
                      const RDeskEmptyState(
                        icon: Icons.link_off_rounded,
                        title: 'No active session',
                        message:
                            'When a remote session starts, its connection, camera, location, voice and file controls will appear here.',
                      ),
                      if (recents.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        RDeskPanel(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              RDeskSectionTitle(
                                  'Recent sessions (${recents.length})'),
                              for (var i = 0; i < recents.length; i++) ...[
                                if (i > 0) const Divider(height: 16),
                                Builder(
                                  builder: (context) {
                                    final r = recents[i];
                                    final when = TimeOfDay.fromDateTime(
                                      DateTime.fromMillisecondsSinceEpoch(r.ts),
                                    ).format(context);
                                    final capsText = r.caps.isEmpty
                                        ? 'No permissions'
                                        : r.caps.map(capLabel).join(', ');
                                    return ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: CircleAvatar(
                                        child: Icon(
                                          r.role == 'host'
                                              ? Icons.screen_share_outlined
                                              : Icons.cast_connected_rounded,
                                        ),
                                      ),
                                      title: Text(
                                        state.deviceDisplayNameById(r.id),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700),
                                      ),
                                      subtitle: Text(
                                        '${formatId(r.id)} · ${r.role} · $when\n'
                                        '$capsText · ${r.reason}',
                                        style: TextStyle(
                                          color: colors.onSurfaceVariant,
                                          fontSize: 12,
                                        ),
                                      ),
                                      isThreeLine: true,
                                    );
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),
            children: [
              RDeskPageBody(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    RDeskPageHeader(
                      eyebrow: 'LIVE WORKSPACE / CONTROL',
                      title: 'Active session',
                      subtitle: host != null
                          ? 'This device is sharing with a remote controller.'
                          : 'You are viewing a remote device.',
                      trailing: const RDeskStatusBadge(
                        label: 'SESSION OPEN',
                        color: RDeskTokens.accent,
                        icon: Icons.fiber_manual_record_rounded,
                      ),
                    ),
                    RDeskPanel(
                      accent: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const RDeskSectionTitle('Connection health'),
                          ValueListenableBuilder<bool>(
                            valueListenable: session.connected,
                            builder: (context, connected, _) => Row(
                              children: [
                                Icon(
                                  connected
                                      ? Icons.check_circle_rounded
                                      : Icons.sync_rounded,
                                  color: connected
                                      ? colors.primary
                                      : RDeskTokens.warning,
                                  size: 21,
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    connected
                                        ? 'Secure connection established'
                                        : 'Connecting to the remote device…',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          ValueListenableBuilder<String>(
                            valueListenable: session.quality,
                            builder: (context, quality, _) => Text(
                              quality,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: colors.onSurfaceVariant),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text('APPROVED CAPABILITIES',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(
                                      color: colors.onSurfaceVariant,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1)),
                          const SizedBox(height: 9),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final cap in session.caps)
                                RDeskStatusBadge(
                                  label: capLabel(cap),
                                  color: switch (cap) {
                                    'view' => RDeskTokens.watch,
                                    'control' => RDeskTokens.control,
                                    _ => colors.primary,
                                  },
                                  icon: _capIcon(cap),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (host?.caps.contains('camera') == true)
                      RDeskPanel(
                        child: ValueListenableBuilder<bool>(
                          valueListenable: host!.cameraReady,
                          builder: (context, ready, _) => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              RDeskSectionTitle(
                                'Camera',
                                trailing: RDeskStatusBadge(
                                  label: ready ? 'LIVE' : 'STOPPED',
                                  color: ready
                                      ? RDeskTokens.danger
                                      : RDeskTokens.warning,
                                  icon: Icons.videocam_rounded,
                                ),
                              ),
                              Text(
                                ready
                                    ? 'Camera stream is active. The Android privacy indicator remains visible.'
                                    : 'Camera is stopped or unavailable. Screen sharing can continue independently.',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: colors.onSurfaceVariant),
                              ),
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                      foregroundColor: colors.error),
                                  onPressed: ready ? host.stopCamera : null,
                                  icon: const Icon(Icons.stop_circle_outlined),
                                  label: const Text('Stop camera only'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (host?.caps.contains('location') == true)
                      RDeskPanel(
                        child: ValueListenableBuilder<bool>(
                          valueListenable: host!.locationSharing,
                          builder: (context, sharing, _) => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              RDeskSectionTitle(
                                'Live location',
                                trailing: RDeskStatusBadge(
                                  label: sharing ? 'SHARING' : 'OFF',
                                  color: sharing
                                      ? colors.primary
                                      : RDeskTokens.warning,
                                  icon: Icons.location_on_outlined,
                                ),
                              ),
                              Text(
                                sharing
                                    ? 'Your live GPS location is visible to the controller. You can stop sharing at any time.'
                                    : 'Share your live GPS location with the controller during this approved session.',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: colors.onSurfaceVariant),
                              ),
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.tonalIcon(
                                  onPressed: () async {
                                    try {
                                      if (sharing) {
                                        await host.stopLocationSharing();
                                      } else {
                                        await host.startLocationSharing();
                                      }
                                    } catch (error) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(SnackBar(
                                                content: Text(
                                                    'Location sharing failed: $error')));
                                      }
                                    }
                                  },
                                  icon: Icon(sharing
                                      ? Icons.location_off_outlined
                                      : Icons.my_location_rounded),
                                  label: Text(sharing
                                      ? 'Stop location sharing'
                                      : 'Share live location'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (session.caps.contains('audio'))
                      RDeskPanel(
                        child: ValueListenableBuilder<bool>(
                          valueListenable: session.voiceEnabled,
                          builder: (context, enabled, _) => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              RDeskSectionTitle(
                                'Voice communication',
                                trailing: RDeskStatusBadge(
                                  label: enabled ? 'MIC ON' : 'MIC OFF',
                                  color: enabled
                                      ? RDeskTokens.danger
                                      : RDeskTokens.warning,
                                  icon: enabled
                                      ? Icons.mic_rounded
                                      : Icons.mic_off_rounded,
                                ),
                              ),
                              Text(
                                'Your microphone stays off until you enable it. You can mute at any time.',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: colors.onSurfaceVariant),
                              ),
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.tonalIcon(
                                  onPressed: () async {
                                    try {
                                      await session.setVoiceEnabled(!enabled);
                                    } catch (error) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(SnackBar(
                                                content: Text(
                                                    'Microphone unavailable: $error')));
                                      }
                                    }
                                  },
                                  icon: Icon(enabled
                                      ? Icons.mic_off_rounded
                                      : Icons.mic_rounded),
                                  label: Text(enabled
                                      ? 'Turn microphone off'
                                      : 'Enable microphone'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    RDeskPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const RDeskSectionTitle('File transfer'),
                          if (session.files == null)
                            Text('The file channel is not ready yet.',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: colors.onSurfaceVariant))
                          else
                            ValueListenableBuilder<String>(
                              valueListenable: session.files!.status,
                              builder: (context, status, _) => Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(status.isEmpty
                                      ? 'Waiting for a transfer…'
                                      : status),
                                  const SizedBox(height: 10),
                                  ValueListenableBuilder<double?>(
                                    valueListenable: session.files!.progress,
                                    builder: (context, progress, _) =>
                                        progress == null
                                            ? const SizedBox.shrink()
                                            : ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                child: LinearProgressIndicator(
                                                    value: progress,
                                                    minHeight: 7),
                                              ),
                                  ),
                                ],
                              ),
                            ),
                          const SizedBox(height: 8),
                          Text(
                              'Received files are saved locally on this device.',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: colors.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    RDeskPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const RDeskSectionTitle('Session safety'),
                          if (state.activeUnattendedPeer != null) ...[
                            Text(
                              'Unattended access is active for ${formatId(state.activeUnattendedPeer!.id)}. Stop Access revokes this device grant and ends the current session.',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: colors.error, height: 1.5),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: colors.error,
                                  foregroundColor: colors.onError,
                                ),
                                onPressed: state.stopUnattendedAccess,
                                icon: const Icon(Icons.gpp_bad_outlined),
                                label: const Text('Stop access & revoke trust'),
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                          Text(
                            'The device owner can end this session at any time. Access is limited to the capabilities approved for this session.',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                    color: colors.onSurfaceVariant,
                                    height: 1.5),
                          ),
                          if (viewer != null) ...[
                            const SizedBox(height: 13),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => ViewerScreen(
                                      session: viewer,
                                      peerId: state.viewerPeerId ?? '',
                                    ),
                                  ),
                                ),
                                icon: const Icon(Icons.open_in_full_rounded),
                                label: const Text('Return to live stream'),
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                  backgroundColor: colors.error,
                                  foregroundColor: colors.onError),
                              onPressed: state.endActive,
                              icon: const Icon(Icons.call_end_rounded),
                              label: const Text('End remote session'),
                            ),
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

  IconData _capIcon(String capability) => switch (capability) {
        'view' => Icons.screen_share_outlined,
        'control' => Icons.touch_app_outlined,
        'files' => Icons.folder_outlined,
        'clipboard' => Icons.content_paste_outlined,
        'camera' => Icons.videocam_outlined,
        _ => Icons.check_circle_outline_rounded,
      };
}
