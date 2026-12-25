import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../protocol.dart';
import 'device_details.dart';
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

  Widget _deviceRow(BuildContext context, AppState state, Peer peer) {
    final grant = state.trustedDeviceFor(peer.id, peer.pub);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 6),
      leading: const CircleAvatar(child: Icon(Icons.smartphone_rounded)),
      title: Text(state.deviceDisplayName(peer),
          style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(
          '${formatId(peer.id)}\n${grant == null ? 'Asks you every time' : '${grant.caps.length} of ${capNames.length} RDesk permissions'}'),
      isThreeLine: true,
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => DeviceDetailsPage(state: state, peer: peer),
      )),
    );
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
                          'Open a device for its location, actions and permissions.',
                    ),
                    if (state.paired.isEmpty)
                      const RDeskEmptyState(
                        icon: Icons.devices_other_outlined,
                        title: 'No trusted devices yet',
                        message:
                            'Pair a device below to manage its permissions and see its details.',
                      )
                    else ...[
                      RDeskSectionTitle('Trusted devices',
                          trailing: Text('${state.paired.length}')),
                      RDeskPanel(
                        padding: EdgeInsets.zero,
                        child: Material(
                          type: MaterialType.transparency,
                          child: Column(
                            children: [
                              for (final peer in state.paired)
                                _deviceRow(context, state, peer),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    _pairingPanel(state, context),
                  ],
                ),
              ),
            ],
          );
        },
      );
}
