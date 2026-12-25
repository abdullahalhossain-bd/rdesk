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
  SessionMode _mode = SessionMode.watch;
  bool _files = false;
  bool _connectInFlight = false;

  void _onState() {
    final state = widget.state;
    if (_connectInFlight &&
        state.outgoingTarget == null &&
        state.host == null &&
        state.viewer == null &&
        mounted) {
      setState(() => _connectInFlight = false);
    }
  }

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onState);
  }

  Color get _modeColor => switch (_mode) {
        SessionMode.watch => RDeskTokens.watch,
        SessionMode.control => RDeskTokens.control,
        _ => RDeskTokens.accent,
      };

  @override
  void dispose() {
    widget.state.removeListener(_onState);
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
                      trailing: RDeskStatusBadge(
                        label: online
                            ? 'ONLINE'
                            : connecting
                                ? 'CONNECTING'
                                : 'OFFLINE',
                        color: statusColor,
                        icon: online
                            ? Icons.wifi_rounded
                            : connecting
                                ? Icons.sync_rounded
                                : Icons.cloud_off_outlined,
                      ),
                    ),
                    _identity(state, statusColor, online, connecting),
                    _quickStats(state),
                    if (state.host != null || state.viewer != null)
                      _activeCard(state),
                    if (state.host?.caps.contains('camera') == true)
                      _cameraCard(state),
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

  Widget _quickStats(AppState state) {
    final stats = [
      _stat('TRUSTED DEVICES', state.paired.length.toString(),
          Icons.devices_other_rounded),
      _stat('RECENT SESSIONS', state.recents.length.toString(),
          Icons.history_rounded),
      _stat('CAMERA CONSENTS', state.cameraConsents.length.toString(),
          Icons.videocam_outlined),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 480) {
            final itemWidth = (constraints.maxWidth - 10) / 2;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(width: itemWidth, child: stats[0]),
                SizedBox(width: itemWidth, child: stats[1]),
                SizedBox(width: constraints.maxWidth, child: stats[2]),
              ],
            );
          }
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
          Text(value,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()])),
          const SizedBox(height: 2),
          Text(label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                  letterSpacing: .35)),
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
                icon: ready
                    ? Icons.videocam_rounded
                    : Icons.hourglass_top_rounded,
              ),
            ),
            Text(
              ready
                  ? 'Camera stream is active. Android privacy indicators remain visible.'
                  : 'Waiting for camera permission and stream startup.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error),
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
            Text('Enter the device ID and choose what you want to do.',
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
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<SessionMode>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  selectedBackgroundColor: _modeColor.withValues(alpha: .2),
                  selectedForegroundColor: _modeColor,
                ),
                segments: const [
                  ButtonSegment(
                      value: SessionMode.watch,
                      icon: Icon(Icons.visibility_outlined),
                      label: Text('Watch')),
                  ButtonSegment(
                      value: SessionMode.control,
                      icon: Icon(Icons.touch_app_outlined),
                      label: Text('Control')),
                  ButtonSegment(
                      value: SessionMode.camera,
                      icon: Icon(Icons.videocam_outlined),
                      label: Text('Camera')),
                ],
                selected: {_mode},
                onSelectionChanged: (value) =>
                    setState(() => _mode = value.first),
              ),
            ),
            const SizedBox(height: 4),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Also allow file transfer'),
              value: _files,
              onChanged: (value) => setState(() => _files = value),
            ),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: online &&
                        !_connectInFlight &&
                        state.outgoingTarget == null &&
                        state.host == null &&
                        state.viewer == null
                    ? () {
                        FocusScope.of(context).unfocus();
                        setState(() => _connectInFlight = true);
                        final target = _id.text.replaceAll(RegExp(r'\D'), '');
                        final peer = state.paired
                            .where((p) => p.id == target)
                            .firstOrNull;
                        state.connectTo(
                          target,
                          sessionCapsFor(
                            _mode,
                            remoteGrant: peer == null
                                ? null
                                : state.remoteGrantFor(peer.id, peer.pub),
                            files: _files,
                          ),
                        );
                        if (state.outgoingTarget == null && mounted) {
                          setState(() => _connectInFlight = false);
                        }
                      }
                    : null,
                icon: state.outgoingTarget != null
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.link_rounded),
                label: Text(state.outgoingTarget != null
                    ? 'Connecting…'
                    : switch (_mode) {
                        SessionMode.control => 'Request Screen Control',
                        SessionMode.camera => 'Request camera',
                        _ => 'Request Screen Watch',
                      }),
              ),
            ),
            if (!online) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: state.status == 'connecting'
                      ? null
                      : () => state.connect(),
                  icon: state.status == 'connecting'
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                  label: Text(state.status == 'connecting'
                      ? 'Connecting to signaling…'
                      : 'Retry server connection'),
                ),
              ),
              if (state.statusDetail != null) ...[
                const SizedBox(height: 8),
                SelectableText(
                  state.statusDetail!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                ),
              ],
            ],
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
