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

  static const _capsInfo = {
    'view': ('Screen', Icons.screen_share_outlined),
    'control': ('Control', Icons.touch_app_outlined),
    'files': ('Files', Icons.folder_outlined),
    'clipboard': ('Clipboard', Icons.content_paste_rounded),
    'camera': ('Camera', Icons.videocam_outlined),
  };

  @override
  void dispose() {
    _id.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Device ID copied')));
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.state,
        builder: (context, _) {
          final state = widget.state;
          final online = state.status == 'online';
          final connecting = state.status == 'connecting';
          final statusColor = online
              ? RDeskTokens.accent
              : connecting
                  ? RDeskTokens.warning
                  : Theme.of(context).colorScheme.error;

          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),
            children: [
              RDeskPageBody(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    RDeskPageHeader(
                      eyebrow: 'REMOTE ACCESS / OVERVIEW',
                      title: 'Control centre',
                      subtitle: 'Connect to another device, manage trusted devices and monitor your sessions.',
                      trailing: RDeskStatusBadge(
                        label: online ? 'ONLINE' : connecting ? 'CONNECTING' : 'OFFLINE',
                        color: statusColor,
                        icon: online ? Icons.wifi_rounded : connecting ? Icons.sync_rounded : Icons.cloud_off_outlined,
                      ),
                    ),
                    _identity(state, statusColor, online, connecting),
                    _quickStats(state),
                    if (state.host != null || state.viewer != null) _activeCard(state),
                    if (state.host?.caps.contains('camera') == true) _cameraCard(state),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final connect = _connectCard(state, online);
                        final pair = _pairCard(state, online);
                        if (constraints.maxWidth < 780) {
                          return Column(children: [connect, pair]);
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: connect),
                            const SizedBox(width: 14),
                            Expanded(child: pair),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      );

  Widget _identity(AppState state, Color statusColor, bool online, bool connecting) {
    final colors = Theme.of(context).colorScheme;
    return RDeskPanel(
      accent: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(Icons.fingerprint_rounded, color: colors.primary, size: 23),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('This device', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text('Your secure RDesk identity', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Copy device ID',
                onPressed: () => _copy(state.identity.deviceId),
                icon: const Icon(Icons.copy_rounded),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SelectableText(
            formatId(state.identity.deviceId),
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(online ? Icons.check_circle_rounded : connecting ? Icons.sync_rounded : Icons.cloud_off_rounded, size: 17, color: statusColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  online ? 'Ready to receive a connection' : connecting ? 'Establishing secure signaling…' : 'Offline · reconnecting automatically',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: statusColor, fontWeight: FontWeight.w700),
                ),
              ),
              if (connecting) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
          if (state.statusDetail != null && !online) ...[
            const SizedBox(height: 10),
            Text(state.statusDetail!, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.error)),
          ],
        ],
      ),
    );
  }

  Widget _quickStats(AppState state) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stats = [
            _stat('TRUSTED DEVICES', state.paired.length.toString(), Icons.devices_other_rounded),
            _stat('RECENT SESSIONS', state.recents.length.toString(), Icons.history_rounded),
            _stat('CAMERA CONSENTS', state.cameraConsents.length.toString(), Icons.videocam_outlined),
          ];
          return Row(
            children: [
              for (var i = 0; i < stats.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: stats[i]),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _stat(String label, String value, IconData icon) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 98),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(RDeskTokens.radiusMedium),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: colors.primary, size: 18),
          const SizedBox(height: 8),
          Text(value, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()])),
          const SizedBox(height: 2),
          Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant, fontWeight: FontWeight.w700, letterSpacing: .35)),
        ],
      ),
    );
  }

  Widget _activeCard(AppState state) => RDeskPanel(
        accent: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RDeskSectionTitle(
              'Active session',
              trailing: const RDeskStatusBadge(label: 'LIVE', color: RDeskTokens.accent, icon: Icons.fiber_manual_record_rounded),
            ),
            Text(
              state.host != null ? 'This device is sharing with a remote controller.' : 'This device is viewing a remote screen.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 13),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: () => state.navKey.currentState?.pushNamed('/active'),
                icon: const Icon(Icons.open_in_full_rounded),
                label: const Text('Open session dashboard'),
              ),
            ),
          ],
        ),
      );

  Widget _cameraCard(AppState state) {
    final host = state.host;
    if (host == null) return const SizedBox.shrink();
    return RDeskPanel(
      child: ValueListenableBuilder<bool>(
        valueListenable: host.cameraReady,
        builder: (context, ready, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RDeskSectionTitle(
              'Camera',
              trailing: RDeskStatusBadge(
                label: ready ? 'LIVE' : 'STARTING',
                color: ready ? RDeskTokens.danger : RDeskTokens.warning,
                icon: ready ? Icons.videocam_rounded : Icons.hourglass_top_rounded,
              ),
            ),
            Text(
              ready ? 'Camera stream is active. Android privacy indicators remain visible.' : 'Waiting for camera permission and stream startup.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                onPressed: ready ? host.stopCamera : null,
                icon: const Icon(Icons.stop_circle_outlined),
                label: const Text('Stop camera'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _connectCard(AppState state, bool online) => RDeskPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const RDeskSectionTitle('Connect to a device'),
            Text('Enter the device ID and choose what you need access to.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 14),
            TextField(
              controller: _id,
              keyboardType: TextInputType.number,
              maxLength: 9,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
              decoration: const InputDecoration(
                labelText: 'Device ID',
                hintText: '000 000 000',
                prefixIcon: Icon(Icons.devices_outlined),
                counterText: '',
              ),
            ),
            const SizedBox(height: 15),
            Text('REQUESTED ACCESS', style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 1.1, color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final entry in _capsInfo.entries)
                  FilterChip(
                    avatar: Icon(entry.value.$2, size: 16),
                    label: Text(entry.value.$1),
                    selected: _caps.contains(entry.key),
                    onSelected: (selected) => setState(() {
                      if (selected) {
                        _caps.add(entry.key);
                      } else {
                        _caps.remove(entry.key);
                      }
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 15),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: online
                    ? () {
                        FocusScope.of(context).unfocus();
                        state.connectTo(_id.text, _caps.isEmpty ? const ['view'] : _caps.toList());
                      }
                    : null,
                icon: const Icon(Icons.link_rounded),
                label: const Text('Request secure connection'),
              ),
            ),
            const SizedBox(height: 9),
            Text(
              'Pairing is optional. A one-time connection still requires the other device to approve each request.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.45),
            ),
          ],
        ),
      );

  Widget _pairCard(AppState state, bool online) => RDeskPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const RDeskSectionTitle('Pair a trusted device'),
            Text('Pair only devices you recognize. Both devices verify the same authentication code.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            if (state.pairCode != null) ...[
              const SizedBox(height: 13),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: .55),
                  borderRadius: BorderRadius.circular(RDeskTokens.radiusMedium),
                  border: Border.all(color: Theme.of(context).colorScheme.primary.withValues(alpha: .3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('PAIRING CODE', style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 1.2)),
                    const SizedBox(height: 6),
                    SelectableText(state.pairCode!, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 2.5)),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 13),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: online ? state.startPairOffer : null,
                icon: const Icon(Icons.qr_code_2_rounded),
                label: const Text('Generate pairing code'),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Code from the other device',
                prefixIcon: Icon(Icons.password_rounded),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonal(
                onPressed: online
                    ? () {
                        FocusScope.of(context).unfocus();
                        state.claimPair(_id.text, _code.text);
                      }
                    : null,
                child: const Text('Verify and pair'),
              ),
            ),
          ],
        ),
      );
}
