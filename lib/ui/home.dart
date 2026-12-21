import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../protocol.dart';
import 'rdesk_ui.dart';
import 'other.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.state});
  final AppState state;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _id = TextEditingController();
  final _caps = <String>{'view', 'control'};

  static const _capsInfo = {
    'view': ('Screen', Icons.screen_share_outlined),
    'control': ('Control', Icons.touch_app_outlined),
    'files': ('Files', Icons.folder_outlined),
    'camera': ('Camera', Icons.videocam_outlined),
    'location': ('Live location', Icons.location_on_outlined),
    'audio': ('Voice', Icons.mic_none_rounded),
  };

  @override
  void dispose() {
    _id.dispose();
    super.dispose();
  }

  Future<void> _copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Device ID copied')));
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
                      subtitle:
                          'Connect to another device, manage trusted devices and monitor your sessions.',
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
                    _identity(state, statusColor, online, connecting),
                    if (state.host != null || state.viewer != null)
                      _activeCard(state),
                    _connectCard(state, online),
                  ],
                ),
              ),
            ],
          );
        },
      );

  Widget _identity(
      AppState state, Color statusColor, bool online, bool connecting) {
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
                child: Icon(Icons.fingerprint_rounded,
                    color: colors.primary, size: 23),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('This device',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text('Your secure RDesk identity',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: colors.onSurfaceVariant)),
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
              Icon(
                  online
                      ? Icons.check_circle_rounded
                      : connecting
                          ? Icons.sync_rounded
                          : Icons.cloud_off_rounded,
                  size: 17,
                  color: statusColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  online
                      ? 'Ready to receive a connection'
                      : connecting
                          ? 'Establishing secure signaling…'
                          : 'Offline · reconnecting automatically',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: statusColor, fontWeight: FontWeight.w700),
                ),
              ),
              if (connecting)
                const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
          if (state.statusDetail != null && !online) ...[
            const SizedBox(height: 10),
            Text(state.statusDetail!,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: colors.error)),
          ],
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
              trailing: const RDeskStatusBadge(
                  label: 'LIVE',
                  color: RDeskTokens.accent,
                  icon: Icons.fiber_manual_record_rounded),
            ),
            Text(
              state.host != null
                  ? 'This device is sharing with a remote controller.'
                  : 'This device is viewing a remote screen.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 13),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: () =>
                    state.navKey.currentState?.pushNamed('/active'),
                icon: const Icon(Icons.open_in_full_rounded),
                label: const Text('Open session dashboard'),
              ),
            ),
          ],
        ),
      );

  Widget _connectCard(AppState state, bool online) => RDeskPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const RDeskSectionTitle('Connect to a device'),
            Text('Enter the device ID and choose what you need access to.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 14),
            TextField(
              controller: _id,
              keyboardType: TextInputType.number,
              maxLength: 9,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(9)
              ],
              decoration: const InputDecoration(
                labelText: 'Device ID',
                hintText: '000 000 000',
                prefixIcon: Icon(Icons.devices_outlined),
                counterText: '',
              ),
            ),
            const SizedBox(height: 15),
            Text('REQUESTED ACCESS',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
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
                        if (entry.key == 'control') _caps.add('view');
                      } else {
                        _caps.remove(entry.key);
                        if (entry.key == 'view') _caps.remove('control');
                      }
                    }),
                  ),
              ],
            ),
            if (_caps.isEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Select at least one permission to continue.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
              ),
            ],
            const SizedBox(height: 15),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: online && _caps.isNotEmpty
                    ? () {
                        FocusScope.of(context).unfocus();
                        state.connectTo(_id.text, _caps.toList());
                      }
                    : null,
                icon: const Icon(Icons.link_rounded),
                label: const Text('Request secure connection'),
              ),
            ),
            const SizedBox(height: 9),
            Text(
              'A one-time connection does not require pairing. Pair from Devices to save a trusted device for future sessions; the device owner still approves access.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.45),
            ),
          ],
        ),
      );
}
