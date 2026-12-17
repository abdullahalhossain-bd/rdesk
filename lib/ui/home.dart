import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../protocol.dart';
import 'rdesk_ui.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.state});
  final AppState state;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _id = TextEditingController();
  final _code = TextEditingController();
  final _caps = <String>{'view', 'control'};
  static const _capLabels = {
    'view': ('Screen view', Icons.screen_share_outlined),
    'control': ('Remote control', Icons.touch_app_outlined),
    'files': ('File transfer', Icons.folder_outlined),
    'clipboard': ('Clipboard', Icons.content_paste_rounded),
    'camera': ('Camera', Icons.videocam_outlined),
  };

  @override
  void dispose() {
    _id.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _copyDeviceId(String id) async {
    await Clipboard.setData(ClipboardData(text: id));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Device ID copied')));
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final online = state.status == 'online';
        final connecting = state.status == 'connecting';
        final statusColor = online ? const Color(0xFF55D6A5) : connecting ? const Color(0xFFE6B65C) : Theme.of(context).colorScheme.error;
        final statusText = online ? 'Online · ready for a connection' : connecting ? 'Connecting to signaling server' : 'Offline · retrying automatically';
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          children: [
            RDeskPageHeader(
              title: 'Device console',
              subtitle: 'Your device identity and remote access controls.',
              trailing: RDeskStatusBadge(
                label: online ? 'ONLINE' : connecting ? 'CONNECTING' : 'OFFLINE',
                color: statusColor,
                icon: online ? Icons.check_circle : connecting ? Icons.sync : Icons.cloud_off_outlined,
              ),
            ),
            RDeskPanel(
              accent: true,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Icon(Icons.fingerprint, size: 19),
                  const SizedBox(width: 8),
                  Text('YOUR DEVICE ID', style: Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 1.3)),
                  const Spacer(),
                  IconButton(tooltip: 'Copy device ID', visualDensity: VisualDensity.compact, onPressed: () => _copyDeviceId(state.identity.deviceId), icon: const Icon(Icons.copy_rounded, size: 19)),
                ]),
                const SizedBox(height: 4),
                SelectableText(formatId(state.identity.deviceId), style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 1.8)),
                const SizedBox(height: 13),
                Row(children: [
                  Icon(Icons.circle, size: 9, color: statusColor),
                  const SizedBox(width: 8),
                  Expanded(child: Text(statusText, style: TextStyle(color: statusColor, fontSize: 12, fontWeight: FontWeight.w700))),
                  if (connecting) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                ]),
                if (state.statusDetail != null && state.statusDetail!.trim().isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(color: Theme.of(context).colorScheme.errorContainer, borderRadius: BorderRadius.circular(14)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Icon(Icons.warning_amber_rounded, size: 17, color: Theme.of(context).colorScheme.onErrorContainer),
                        const SizedBox(width: 7),
                        Text('Connection issue', style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer, fontWeight: FontWeight.w800)),
                      ]),
                      const SizedBox(height: 6),
                      SelectableText(state.statusDetail!, style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer, fontSize: 12)),
                      const SizedBox(height: 5),
                      Text('RDesk will retry automatically.', style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer, fontSize: 11)),
                    ]),
                  ),
                ],
              ]),
            ),
            if (state.host != null && state.host!.caps.contains('camera'))
              RDeskPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Icon(Icons.videocam, color: Color(0xFFE16B72)),
                  const SizedBox(width: 9),
                  const Expanded(child: Text('Camera is active', style: TextStyle(fontWeight: FontWeight.w800))),
                  const RDeskStatusBadge(label: 'LIVE', color: Color(0xFFE16B72)),
                ]),
                const SizedBox(height: 9),
                const Text('Your camera is being streamed to the connected device. Android may also show its camera privacy indicator.'),
                const SizedBox(height: 14),
                SizedBox(width: double.infinity, child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error, foregroundColor: Theme.of(context).colorScheme.onError),
                  onPressed: () => state.host?.end('stopped_by_device_user'),
                  icon: const Icon(Icons.stop_circle_outlined), label: const Text('Stop camera session'),
                )),
              ])),
            RDeskPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const RDeskSectionTitle('Connect to a device'),
              TextField(
                controller: _id, keyboardType: TextInputType.number, maxLength: 9,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
                decoration: const InputDecoration(labelText: 'Remote device ID', hintText: 'Enter 9-digit ID', prefixIcon: Icon(Icons.devices_outlined), counterText: ''),
              ),
              const SizedBox(height: 15),
              Text('REQUEST PERMISSIONS', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant, fontWeight: FontWeight.w800, letterSpacing: 1.1)),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final entry in _capLabels.entries)
                  FilterChip(
                    avatar: Icon(entry.value.$2, size: 17),
                    label: Text(entry.value.$1),
                    selected: _caps.contains(entry.key),
                    onSelected: (selected) => setState(() {
                      if (selected) {
                        _caps.add(entry.key);
                        if (entry.key == 'camera') _caps.remove('view');
                        if (entry.key == 'view') _caps.remove('camera');
                      } else {
                        _caps.remove(entry.key);
                      }
                    }),
                  ),
              ]),
              const SizedBox(height: 17),
              SizedBox(width: double.infinity, child: FilledButton.icon(
                onPressed: online ? () {
                  FocusScope.of(context).unfocus();
                  state.connectTo(_id.text, _caps.isEmpty ? ['view'] : _caps.toList());
                } : null,
                icon: const Icon(Icons.arrow_outward_rounded), label: const Text('Request connection'),
              )),
              const SizedBox(height: 9),
              Text('The other device must approve each connection request.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ])),
            RDeskPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const RDeskSectionTitle('Pair a trusted device'),
              const Text('Pairing helps you recognize devices you have previously verified.'),
              if (state.pairCode != null) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity, padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(15)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('YOUR PAIRING CODE', style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 1.1)),
                    const SizedBox(height: 5),
                    SelectableText(state.pairCode!, style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 2)),
                    const Text('This code expires after 2 minutes.'),
                  ]),
                ),
              ],
              const SizedBox(height: 13),
              SizedBox(width: double.infinity, child: OutlinedButton.icon(
                onPressed: online ? state.startPairOffer : null,
                icon: const Icon(Icons.qr_code_2_rounded), label: const Text('Generate pairing code'),
              )),
              const SizedBox(height: 14),
              TextField(controller: _code, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Code from the other device', prefixIcon: Icon(Icons.password_rounded))),
              const SizedBox(height: 11),
              SizedBox(width: double.infinity, child: FilledButton.tonal(
                onPressed: online ? () {
                  FocusScope.of(context).unfocus();
                  state.claimPair(_id.text, _code.text);
                } : null,
                child: const Text('Verify and pair device'),
              )),
              const SizedBox(height: 7),
              Text('Use the remote device ID entered above.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ])),
          ],
        );
      },
    );
  }
}
