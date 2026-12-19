import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../protocol.dart';
import 'rdesk_ui.dart';

class DevicesPage extends StatelessWidget {
  const DevicesPage({
    super.key,
    required this.state,
    required this.onPairDevice,
  });

  final AppState state;
  final VoidCallback onPairDevice;

  Future<void> _remove(BuildContext context, Peer peer) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove trusted device?'),
        content: Text('Remove ${formatId(peer.id)} from this device’s trusted list? Future connections will still need approval.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove device')),
        ],
      ),
    );
    if (remove == true) await state.removePaired(peer);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final colors = Theme.of(context).colorScheme;
          final canConnect = state.status == 'online' && state.host == null && state.viewer == null;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),
            children: [
              RDeskPageBody(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RDeskPageHeader(
                      eyebrow: 'DEVICE MANAGEMENT',
                      title: 'Your devices',
                      subtitle: 'Manage trusted devices and choose when to start a remote session.',
                      trailing: FilledButton.tonalIcon(
                        onPressed: onPairDevice,
                        icon: const Icon(Icons.add_link_rounded),
                        label: const Text('Pair device'),
                      ),
                    ),
                    RDeskPanel(
                      accent: true,
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: colors.primary.withValues(alpha: .14),
                              borderRadius: BorderRadius.circular(15),
                            ),
                            child: Icon(Icons.verified_user_outlined, color: colors.primary, size: 24),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${state.paired.length} trusted ${state.paired.length == 1 ? 'device' : 'devices'}',
                                    style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                                const SizedBox(height: 3),
                                Text('Pairing saves device identity. It does not bypass session approval.',
                                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (state.paired.isEmpty)
                      RDeskEmptyState(
                        icon: Icons.devices_other_outlined,
                        title: 'No trusted devices yet',
                        message: 'Pair a device you recognize to save its identity. You can still request a one-time connection from Home without pairing.',
                        action: OutlinedButton.icon(
                          onPressed: onPairDevice,
                          icon: const Icon(Icons.add_link_rounded),
                          label: const Text('Pair your first device'),
                        ),
                      )
                    else ...[
                      RDeskSectionTitle('Trusted devices', trailing: Text('${state.paired.length}', style: Theme.of(context).textTheme.labelLarge?.copyWith(color: colors.primary, fontWeight: FontWeight.w800))),
                      RDeskPanel(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            for (var i = 0; i < state.paired.length; i++) ...[
                              if (i > 0) Divider(height: 1, color: colors.outlineVariant),
                              Padding(
                                padding: const EdgeInsets.all(15),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 44,
                                          height: 44,
                                          decoration: BoxDecoration(
                                            color: colors.primary.withValues(alpha: .12),
                                            borderRadius: BorderRadius.circular(14),
                                          ),
                                          child: Icon(Icons.smartphone_rounded, color: colors.primary),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(formatId(state.paired[i].id), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                                              const SizedBox(height: 3),
                                              Text(
                                                state.hasCameraConsent(state.paired[i].id, state.paired[i].pub)
                                                    ? 'Trusted · remembered camera consent'
                                                    : 'Trusted · session approval required',
                                                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                                              ),
                                            ],
                                          ),
                                        ),
                                        PopupMenuButton<String>(
                                          tooltip: 'Device options',
                                          onSelected: (value) async {
                                            final peer = state.paired[i];
                                            if (value == 'copy') {
                                              await Clipboard.setData(ClipboardData(text: peer.id));
                                              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Device ID copied')));
                                            } else if (value == 'revoke') {
                                              await state.revokeCameraConsent(peer);
                                            } else if (value == 'remove') {
                                              await _remove(context, peer);
                                            }
                                          },
                                          itemBuilder: (_) => [
                                            const PopupMenuItem(value: 'copy', child: Text('Copy device ID')),
                                            if (state.hasCameraConsent(state.paired[i].id, state.paired[i].pub))
                                              const PopupMenuItem(value: 'revoke', child: Text('Revoke remembered camera consent')),
                                            const PopupMenuItem(value: 'remove', child: Text('Remove trusted device')),
                                          ],
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    SizedBox(
                                      width: double.infinity,
                                      child: FilledButton.icon(
                                        onPressed: canConnect ? () => state.connectTo(state.paired[i].id, const ['view', 'control']) : null,
                                        icon: const Icon(Icons.cast_connected_rounded),
                                        label: const Text('Request screen & control access'),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          'A trusted device can still be asked to approve each session and each requested capability.',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      );
}
