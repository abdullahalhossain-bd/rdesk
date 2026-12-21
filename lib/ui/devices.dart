import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../protocol.dart';
import 'rdesk_ui.dart';

class DevicesPage extends StatefulWidget {
  const DevicesPage({super.key, required this.state});
  final AppState state;

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  final _peerId = TextEditingController();
  final _pairCode = TextEditingController();

  @override
  void dispose() {
    _peerId.dispose();
    _pairCode.dispose();
    super.dispose();
  }

  Future<void> _remove(BuildContext context, Peer peer) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove trusted device?'),
        content: Text(
            'Remove ${formatId(peer.id)} from this device’s trusted list? Future connections will still need approval.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Remove device')),
        ],
      ),
    );
    if (remove == true) await widget.state.removePaired(peer);
  }

  Future<void> _manageUnattended(
      BuildContext context, AppState state, Peer peer) async {
    final existing = state.trustedDeviceFor(peer.id, peer.pub);
    if (existing != null) {
      final revoke = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Revoke unattended access?'),
          content: Text(
              'Stop future automatic access for ${existing.name}? Any active session with this device will also be ended.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep access')),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Revoke access'),
            ),
          ],
        ),
      );
      if (revoke == true) await state.revokeUnattended(peer);
      return;
    }

    final name = TextEditingController(text: 'Device ${formatId(peer.id)}');
    // Screen capture and remote control always require a fresh session
    // approval on Android; they must never be offered as unattended grants.
    final selected = <String>{};
    const labels = {
      'camera': 'Camera',
      'location': 'Live location',
      'audio': 'Voice communication',
      'files': 'File transfer',
    };
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Enable unattended access'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                    'Grant only the capabilities this trusted device may use without a new approval prompt. Screen sharing and remote control always require a separate approval for each session.'),
                const SizedBox(height: 12),
                TextField(
                  controller: name,
                  maxLength: 32,
                  decoration: const InputDecoration(
                      labelText: 'Device name', counterText: ''),
                ),
                const SizedBox(height: 8),
                for (final entry in labels.entries)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(entry.value),
                    value: selected.contains(entry.key),
                    onChanged: (value) => setDialogState(() {
                      if (value == true) {
                        selected.add(entry.key);
                        if (entry.key == 'control') selected.add('view');
                      } else {
                        selected.remove(entry.key);
                        if (entry.key == 'view') selected.remove('control');
                      }
                    }),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: isValidUnattendedCapabilities(selected.toList())
                  ? () => Navigator.pop(context, {
                        'name': name.text.trim(),
                        'caps': selected.toList(),
                      })
                  : null,
              child: const Text('Confirm and trust'),
            ),
          ],
        ),
      ),
    );
    final deviceName = name.text.trim();
    name.dispose();
    if (result != null) {
      await state.grantUnattended(
        peer,
        List<String>.from(result['caps'] as List),
        name: deviceName,
      );
    }
  }

  Future<void> _showDeviceActions(
      BuildContext context, AppState state, Peer peer) async {
    final grant = state.remoteTrustedDeviceFor(peer.id, peer.pub);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(grant?.name ?? 'Paired device'),
        content: Text('Device ID: ${formatId(peer.id)}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close')),
          if (grant?.caps.contains('location') == true)
            TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  state.connectTo(peer.id, const ['location']);
                },
                child: const Text('Live location')),
          if (grant?.caps.contains('audio') == true)
            TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  state.connectTo(peer.id, const ['audio']);
                },
                child: const Text('Voice communication')),
          if (grant?.caps.contains('camera') == true)
            TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  state.connectTo(peer.id, const ['camera']);
                },
                child: const Text('Camera')),
          FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                state.connectTo(peer.id, const ['view', 'control']);
              },
              child: const Text('Remote screen')),
        ],
      ),
    );
  }

  String _lastConnectedLabel(int timestamp) {
    if (timestamp <= 0) return 'Never connected';
    final date = DateTime.fromMillisecondsSinceEpoch(timestamp).toLocal();
    return 'Last connected: ${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  Widget _pairingPanel(AppState state, BuildContext context) {
    final online = state.status == 'online';
    final colors = Theme.of(context).colorScheme;
    return RDeskPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const RDeskSectionTitle('Pair a trusted device'),
          Text(
            'One-time connections do not require pairing. Pair a device to save its identity for future sessions.',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.onSurfaceVariant, height: 1.45),
          ),
          if (state.pairCode != null) ...[
            const SizedBox(height: 13),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: colors.primaryContainer.withValues(alpha: .55),
                borderRadius: BorderRadius.circular(RDeskTokens.radiusMedium),
                border: Border.all(color: colors.primary.withValues(alpha: .3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('YOUR PAIRING CODE',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w800, letterSpacing: 1.1)),
                  const SizedBox(height: 6),
                  SelectableText(
                    state.pairCode!,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800, letterSpacing: 2.5),
                  ),
                  const SizedBox(height: 5),
                  Text('Share this code with the other device owner.',
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: colors.onSurfaceVariant)),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: online ? state.startPairOffer : null,
              icon: const Icon(Icons.qr_code_2_rounded),
              label: const Text('Generate a pairing code'),
            ),
          ),
          const SizedBox(height: 18),
          Divider(height: 1, color: colors.outlineVariant),
          const SizedBox(height: 16),
          Text('HAVE A CODE FROM ANOTHER DEVICE?',
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 1)),
          const SizedBox(height: 10),
          TextField(
            controller: _peerId,
            keyboardType: TextInputType.number,
            maxLength: 9,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(9)
            ],
            decoration: const InputDecoration(
              labelText: 'Other device ID',
              hintText: '000 000 000',
              prefixIcon: Icon(Icons.devices_outlined),
              counterText: '',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _pairCode,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Pairing code',
              prefixIcon: Icon(Icons.password_rounded),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonal(
              onPressed: online
                  ? () {
                      FocusScope.of(context).unfocus();
                      state.claimPair(_peerId.text, _pairCode.text);
                    }
                  : null,
              child: const Text('Verify and pair'),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Both device owners must compare and confirm the same authentication number. Pairing does not silently grant remote access.',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.onSurfaceVariant, height: 1.45),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.state,
        builder: (context, _) {
          final state = widget.state;
          final colors = Theme.of(context).colorScheme;
          final canConnect = state.status == 'online' &&
              state.host == null &&
              state.viewer == null;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),
            children: [
              RDeskPageBody(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const RDeskPageHeader(
                      eyebrow: 'DEVICE MANAGEMENT',
                      title: 'Your devices',
                      subtitle:
                          'Pair devices you recognize, manage trust and start a remote session.',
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
                            child: Icon(Icons.verified_user_outlined,
                                color: colors.primary, size: 24),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                    '${state.paired.length} trusted ${state.paired.length == 1 ? 'device' : 'devices'}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge
                                        ?.copyWith(
                                            fontWeight: FontWeight.w800)),
                                const SizedBox(height: 3),
                                Text(
                                    'Trusted identity is saved locally. Session access still requires approval.',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                            color: colors.onSurfaceVariant)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    _pairingPanel(state, context),
                    const SizedBox(height: 4),
                    if (state.paired.isEmpty)
                      const RDeskEmptyState(
                        icon: Icons.devices_other_outlined,
                        title: 'No trusted devices yet',
                        message:
                            'Your paired devices will appear here. You can still request a one-time connection from Home without pairing.',
                      )
                    else ...[
                      RDeskSectionTitle('Trusted devices',
                          trailing: Text('${state.paired.length}',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelLarge
                                  ?.copyWith(
                                      color: colors.primary,
                                      fontWeight: FontWeight.w800))),
                      RDeskPanel(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            for (var i = 0; i < state.paired.length; i++) ...[
                              if (i > 0)
                                Divider(
                                    height: 1, color: colors.outlineVariant),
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
                                            color: colors.primary
                                                .withValues(alpha: .12),
                                            borderRadius:
                                                BorderRadius.circular(14),
                                          ),
                                          child: Icon(Icons.smartphone_rounded,
                                              color: colors.primary),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: InkWell(
                                            onTap: () => _showDeviceActions(
                                                context,
                                                state,
                                                state.paired[i]),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  state
                                                          .trustedDeviceFor(
                                                              state
                                                                  .paired[i].id,
                                                              state.paired[i]
                                                                  .pub)
                                                          ?.name ??
                                                      'Paired device',
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleMedium
                                                      ?.copyWith(
                                                          fontWeight:
                                                              FontWeight.w800),
                                                ),
                                                const SizedBox(height: 3),
                                                Text(
                                                    formatId(
                                                        state.paired[i].id),
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .bodySmall
                                                        ?.copyWith(
                                                            color: colors
                                                                .onSurfaceVariant)),
                                                if (state.trustedDeviceFor(
                                                        state.paired[i].id,
                                                        state.paired[i].pub)
                                                    case final grant?) ...[
                                                  const SizedBox(height: 4),
                                                  Text(
                                                      'Unattended · ${grant.caps.join(', ')}',
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .bodySmall
                                                          ?.copyWith(
                                                              color: colors
                                                                  .primary)),
                                                  Text(
                                                      _lastConnectedLabel(grant
                                                          .lastConnectedAt),
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .bodySmall
                                                          ?.copyWith(
                                                              color: colors
                                                                  .onSurfaceVariant)),
                                                ] else
                                                  Text(
                                                    state.remoteTrustedDeviceFor(
                                                                state.paired[i].id,
                                                                state.paired[i].pub) !=
                                                            null
                                                        ? 'Owner granted: ${state.remoteTrustedDeviceFor(state.paired[i].id, state.paired[i].pub)!.caps.join(', ')}'
                                                        : state.hasCameraConsent(
                                                                state.paired[i].id,
                                                                state.paired[i].pub)
                                                            ? 'Paired · remembered camera consent only'
                                                            : 'Paired · session approval required',
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .bodySmall
                                                        ?.copyWith(
                                                            color: colors
                                                                .onSurfaceVariant),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        PopupMenuButton<String>(
                                          tooltip: 'Device options',
                                          onSelected: (value) async {
                                            final peer = state.paired[i];
                                            if (value == 'copy') {
                                              await Clipboard.setData(
                                                  ClipboardData(text: peer.id));
                                              if (context.mounted)
                                                ScaffoldMessenger.of(context)
                                                    .showSnackBar(const SnackBar(
                                                        content: Text(
                                                            'Device ID copied')));
                                            } else if (value == 'revoke') {
                                              await state
                                                  .revokeCameraConsent(peer);
                                            } else if (value == 'remove') {
                                              await _remove(context, peer);
                                            }
                                          },
                                          itemBuilder: (_) => [
                                            const PopupMenuItem(
                                                value: 'copy',
                                                child: Text('Copy device ID')),
                                            if (state.hasCameraConsent(
                                                state.paired[i].id,
                                                state.paired[i].pub))
                                              const PopupMenuItem(
                                                  value: 'revoke',
                                                  child: Text(
                                                      'Revoke remembered camera consent')),
                                            const PopupMenuItem(
                                                value: 'remove',
                                                child: Text(
                                                    'Remove trusted device')),
                                          ],
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    Builder(builder: (context) {
                                      final grant =
                                          state.remoteTrustedDeviceFor(
                                              state.paired[i].id,
                                              state.paired[i].pub);
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          if (grant == null)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                  bottom: 8),
                                              child: Text(
                                                'Camera and live location stay locked until the other device owner grants those capabilities.',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodySmall
                                                    ?.copyWith(
                                                        color: colors
                                                            .onSurfaceVariant),
                                              ),
                                            ),
                                          Row(
                                            children: [
                                              Expanded(
                                                child: OutlinedButton.icon(
                                                  onPressed: canConnect &&
                                                          grant?.caps.contains(
                                                                  'camera') ==
                                                              true
                                                      ? () => state.connectTo(
                                                          state.paired[i].id,
                                                          const ['camera'])
                                                      : null,
                                                  icon: const Icon(
                                                      Icons.videocam_outlined),
                                                  label: const Text('Camera'),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: OutlinedButton.icon(
                                                  onPressed: canConnect &&
                                                          grant?.caps.contains(
                                                                  'location') ==
                                                              true
                                                      ? () => state.connectTo(
                                                          state.paired[i].id,
                                                          const ['location'])
                                                      : null,
                                                  icon: const Icon(
                                                      Icons.location_on_outlined),
                                                  label: const Text(
                                                      'Live location'),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 8),
                                          Row(
                                            children: [
                                              Expanded(
                                                child: OutlinedButton.icon(
                                                  onPressed: canConnect &&
                                                          grant?.caps.contains(
                                                                  'audio') ==
                                                              true
                                                      ? () => state.connectTo(
                                                          state.paired[i].id,
                                                          const ['audio'])
                                                      : null,
                                                  icon: const Icon(
                                                      Icons.mic_outlined,
                                                      size: 18),
                                                  label: const Text('Voice'),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: OutlinedButton.icon(
                                                  onPressed: canConnect &&
                                                          grant?.caps.contains(
                                                                  'files') ==
                                                              true
                                                      ? () => state.connectTo(
                                                          state.paired[i].id,
                                                          const ['files'])
                                                      : null,
                                                  icon: const Icon(
                                                      Icons.folder_outlined,
                                                      size: 18),
                                                  label: const Text('Files'),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      );
                                    }),
                                    const SizedBox(height: 8),
                                    SizedBox(
                                      width: double.infinity,
                                      child: FilledButton.icon(
                                        onPressed: canConnect
                                            ? () => state.connectTo(
                                                state.paired[i].id,
                                                const ['view', 'control'])
                                            : null,
                                        icon: const Icon(
                                            Icons.cast_connected_rounded),
                                        label: const Text(
                                            'Request screen & control'),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    SizedBox(
                                      width: double.infinity,
                                      child: OutlinedButton.icon(
                                        onPressed: state.status == 'online' &&
                                                !state.isTrustGrantPending(
                                                    state.paired[i].id,
                                                    state.paired[i].pub)
                                            ? () => _manageUnattended(
                                                context, state, state.paired[i])
                                            : null,
                                        icon: Icon(
                                          state.isTrustGrantPending(
                                                  state.paired[i].id,
                                                  state.paired[i].pub)
                                              ? Icons.hourglass_top
                                              : state.trustedDeviceFor(
                                                          state.paired[i].id,
                                                          state.paired[i].pub) ==
                                                      null
                                                  ? Icons.verified_user_outlined
                                                  : Icons.shield_outlined,
                                        ),
                                        label: Text(
                                          state.isTrustGrantPending(
                                                  state.paired[i].id,
                                                  state.paired[i].pub)
                                              ? 'Waiting for server confirmation…'
                                              : state.trustedDeviceFor(
                                                          state.paired[i].id,
                                                          state.paired[i].pub) ==
                                                      null
                                                  ? 'Enable unattended access'
                                                  : 'Revoke unattended access',
                                        ),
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
                          'Pairing saves device identity. Unattended access is a separate, explicit permission grant and can be revoked at any time.',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: colors.onSurfaceVariant),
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
